#!/usr/bin/env ruby
# Idempotently adds ZyloWidgetExtension (WidgetKit) target to ios/Runner.xcodeproj
# and embeds ZyloWidgetExtension.appex into Runner.app/PlugIns/.
# Uses the `xcodeproj` gem bundled with CocoaPods on macOS CI / developer Macs.

require 'xcodeproj'

repo_root = File.expand_path('..', __dir__)
pubspec_path = File.join(repo_root, 'pubspec.yaml')
project_path = File.join(repo_root, 'ios', 'Runner.xcodeproj')

version_line = File.readlines(pubspec_path).find { |l| l.start_with?('version:') } || 'version: 2.0.1+21'
raw_ver = version_line.sub(/^version:\s*/, '').strip
marketing_version, build_number = raw_ver.split('+', 2)
build_number ||= '1'

puts "[ZyloWidget] Configuring ZyloWidgetExtension v#{marketing_version} (#{build_number})..."

project = Xcodeproj::Project.open(project_path)
runner_target = project.targets.find { |t| t.name == 'Runner' }
raise 'Runner target not found!' unless runner_target

# Attach App Group entitlements to Runner host app.
runner_group = project.main_group.find_subpath('Runner', false)
runner_ent_ref = runner_group.files.find { |f| f.path == 'Runner.entitlements' } ||
                 runner_group.new_file('Runner.entitlements')
runner_target.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

ext_name = 'ZyloWidgetExtension'
existing = project.targets.find { |t| t.name == ext_name }
if existing
  puts "[ZyloWidget] Target #{ext_name} already exists; syncing version settings."
  existing.build_configurations.each do |config|
    config.build_settings['MARKETING_VERSION'] = marketing_version
    config.build_settings['CURRENT_PROJECT_VERSION'] = build_number
  end
  project.save
  exit 0
end

# Create WidgetKit App Extension target.
ext_target = project.new_target(:app_extension, ext_name, :ios, '15.0')
ext_target.product_name = ext_name

# Add source group + files.
widget_group = project.main_group.find_subpath('ZyloWidget', true)
widget_group.set_path('ZyloWidget')
swift_ref = widget_group.new_file('ZyloWidget.swift')
plist_ref = widget_group.new_file('Info.plist')
ent_ref = widget_group.new_file('ZyloWidgetExtension.entitlements')
_ = plist_ref
_ = ent_ref

ext_target.source_build_phase.add_file_reference(swift_ref)

# Link WidgetKit & SwiftUI frameworks cleanly.
%w[WidgetKit SwiftUI].each do |fw_name|
  fw_ref = project.frameworks_group.files.find { |f| f.name == "#{fw_name}.framework" } ||
           project.frameworks_group.new_file("System/Library/Frameworks/#{fw_name}.framework", :sdk_root)
  ext_target.frameworks_build_phase.add_file_reference(fw_ref, true)
end

runner_bundle_id = 'com.pulse.music.pulse'
ext_target.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = "#{runner_bundle_id}.ZyloWidget"
  config.build_settings['INFOPLIST_FILE'] = 'ZyloWidget/Info.plist'
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'ZyloWidget/ZyloWidgetExtension.entitlements'
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['MARKETING_VERSION'] = marketing_version
  config.build_settings['CURRENT_PROJECT_VERSION'] = build_number
  config.build_settings['GENERATE_INFOPLIST_FILE'] = 'NO'
  config.build_settings['SKIP_INSTALL'] = 'YES'
  config.build_settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  config.build_settings['PRODUCT_NAME'] = ext_name
  config.build_settings['CODE_SIGN_STYLE'] = 'Automatic'
  config.build_settings['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  config.build_settings['LD_RUNPATH_SEARCH_PATHS'] = [
    '$(inherited)',
    '@executable_path/Frameworks',
    '@executable_path/../../Frameworks'
  ]
  if ENV['ZYLO_NO_CODESIGN'] == '1'
    config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    config.build_settings['CODE_SIGNING_REQUIRED'] = 'NO'
  end
end

# Add Runner -> ZyloWidgetExtension dependency and Embed App Extensions phase (PlugIns).
runner_target.add_dependency(ext_target)
embed_phase = runner_target.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' } ||
              runner_target.new_copy_files_build_phase('Embed Foundation Extensions')
embed_phase.dst_subfolder_spec = '13' # PlugIns
embed_phase.run_only_for_deployment_postprocessing = '0'
build_file = embed_phase.add_file_reference(ext_target.product_reference)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# CRITICAL: Move 'Embed Foundation Extensions' BEFORE Flutter's 'Thin Binary' script phase
# to prevent Xcode 15/16+ circular dependency cycle inside Runner.
thin_idx = runner_target.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin_idx
  runner_target.build_phases.delete(embed_phase)
  new_thin_idx = runner_target.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
  runner_target.build_phases.insert(new_thin_idx, embed_phase)
end

project.save
puts "[ZyloWidget] Successfully added #{ext_name} before Thin Binary and embedded into Runner.app/PlugIns/!"
