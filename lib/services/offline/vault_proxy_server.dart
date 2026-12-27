import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Descriptor for an encrypted track file inside the app-private offline vault.
class VaultTrackDescriptor {
  const VaultTrackDescriptor({
    required this.trackId,
    required this.filePath,
    required this.nonce,
    required this.totalBytes,
    required this.mimeType,
  });

  final String trackId;
  final String filePath;
  final List<int> nonce; // 16-byte AES-256-CTR initial counter block
  final int totalBytes;
  final String mimeType;
}

/// Computes `(baseCounter + blockOffset) mod 2^128` in big-endian byte order
/// to seek instantaneously inside an AES-256-CTR ciphertext file.
Uint8List computeCtrCounterAtBlock(List<int> baseNonce, int blockIndex) {
  final out = Uint8List(16);
  for (var i = 0; i < 16 && i < baseNonce.length; i++) {
    out[i] = baseNonce[i];
  }
  var carry = blockIndex;
  for (var i = 15; i >= 0 && carry > 0; i--) {
    final sum = out[i] + (carry & 0xFF);
    out[i] = sum & 0xFF;
    carry = (carry >> 8) + (sum >> 8);
  }
  return out;
}

/// Decrypts an arbitrary `[start, endInclusive]` byte range from an
/// AES-256-CTR encrypted file without ever dumping plaintext to disk
/// or loading the entire encrypted audio file into RAM.
Future<Uint8List> decryptAesCtrRange({
  required File encryptedFile,
  required SecretKey masterKey,
  required List<int> baseNonce,
  required int start,
  required int endInclusive,
}) async {
  final length = endInclusive - start + 1;
  if (length <= 0) return Uint8List(0);

  final blockIndex = start ~/ 16;
  final blockOffset = start % 16;
  final readStart = blockIndex * 16;
  final readEndExclusive = endInclusive + 1;

  final raf = await encryptedFile.open(mode: FileMode.read);
  try {
    await raf.setPosition(readStart);
    final cipherSlice = await raf.read(readEndExclusive - readStart);
    final cipher = AesCtr.with256bits(macAlgorithm: MacAlgorithm.empty);
    final counter = computeCtrCounterAtBlock(baseNonce, blockIndex);
    final plainSlice = await cipher.decrypt(
      SecretBox(cipherSlice, nonce: counter, mac: Mac.empty),
      secretKey: masterKey,
    );
    return Uint8List.fromList(plainSlice.sublist(blockOffset, blockOffset + length));
  } finally {
    await raf.close();
  }
}

/// In-process HTTP server bound exclusively to `127.0.0.1` on ephemeral port `0`,
/// protected by a random per-session path token so external apps cannot query it.
/// Implements HTTP `Range: bytes=start-end` (`206 Partial Content`) AES-256-CTR
/// decryption for instant seeking inside encrypted offline tracks.
class VaultProxyServer {
  VaultProxyServer({
    required this._masterKeyProvider,
    required this._descriptorProvider,
  });

  final Future<SecretKey> Function() _masterKeyProvider;
  final Future<VaultTrackDescriptor?> Function(String trackId)
      _descriptorProvider;

  HttpServer? _server;
  String _sessionToken = '';

  bool get isRunning => _server != null;
  int? get port => _server?.port;

  Future<void> start() async {
    if (_server != null) return;
    final rng = Random.secure();
    final tokenBytes = List<int>.generate(24, (_) => rng.nextInt(256));
    _sessionToken = tokenBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    _server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0, // Ephemeral OS-assigned port
      shared: false,
    );

    _server!.listen(_handleRequest);
  }

  Future<Uri> buildTrackUri(String trackId) async {
    if (_server == null) await start();
    final encodedId = Uri.encodeComponent(trackId);
    return Uri.parse(
      'http://127.0.0.1:${_server!.port}/$_sessionToken/track/$encodedId',
    );
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final segments = request.uri.pathSegments;
      if (segments.length != 3 ||
          segments[0] != _sessionToken ||
          segments[1] != 'track') {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }

      final trackId = Uri.decodeComponent(segments[2]);
      final descriptor = await _descriptorProvider(trackId);
      if (descriptor == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final file = File(descriptor.filePath);
      if (!await file.exists()) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final total = descriptor.totalBytes;
      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = total - 1;
      var isPartial = false;

      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        isPartial = true;
        final spec = rangeHeader.substring(6).split(',').first.trim();
        final parts = spec.split('-');
        if (parts.isNotEmpty && parts[0].isNotEmpty) {
          start = int.tryParse(parts[0]) ?? 0;
        }
        if (parts.length > 1 && parts[1].isNotEmpty) {
          end = int.tryParse(parts[1]) ?? (total - 1);
        }
        if (start < 0) start = 0;
        if (end >= total) end = total - 1;
        if (start > end) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
          await request.response.close();
          return;
        }
      }

      final contentLength = end - start + 1;
      request.response.statusCode =
          isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.headers
          .set(HttpHeaders.contentTypeHeader, descriptor.mimeType);
      request.response.headers
          .set(HttpHeaders.contentLengthHeader, contentLength.toString());
      request.response.headers.set('Cache-Control', 'no-store');
      if (isPartial) {
        request.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      }

      if (request.method == 'HEAD') {
        await request.response.close();
        return;
      }

      final masterKey = await _masterKeyProvider();
      // Stream in 256 KB decrypted chunks (aligned to 16-byte AES blocks).
      const chunkSize = 256 * 1024;
      var cursor = start;
      while (cursor <= end) {
        final chunkEnd = (cursor + chunkSize - 1) <= end
            ? (cursor + chunkSize - 1)
            : end;
        final bytes = await decryptAesCtrRange(
          encryptedFile: file,
          masterKey: masterKey,
          baseNonce: descriptor.nonce,
          start: cursor,
          endInclusive: chunkEnd,
        );
        request.response.add(bytes);
        cursor = chunkEnd + 1;
      }
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }
}
