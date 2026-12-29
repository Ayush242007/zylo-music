allprojects {
    repositories {
        maven {
            url = uri("https://storage.googleapis.com/download.flutter.io")
            content {
                includeGroup("io.flutter")
            }
        }
        google()
        maven {
            url = uri("https://jitpack.io")
            content {
                includeGroupByRegex("com\\.github\\..*")
            }
        }
        mavenCentral()
    }
    buildscript {
        configurations.all {
            resolutionStrategy {
                force(
                    "org.ow2.asm:asm:9.8",
                    "org.ow2.asm:asm-analysis:9.8",
                    "org.ow2.asm:asm-commons:9.8",
                    "org.ow2.asm:asm-tree:9.8",
                    "org.ow2.asm:asm-util:9.8",
                    "com.android.tools.build:gradle:8.12.1",
                    "org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.10",
                    "org.jetbrains.kotlin:kotlin-stdlib:2.2.10",
                    "org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.2.10",
                    "org.jetbrains.kotlin:kotlin-stdlib-jdk8:2.2.10",
                    "org.jetbrains.kotlin:kotlin-reflect:2.2.10",
                    "com.google.guava:listenablefuture:9999.0-empty-to-avoid-conflict-with-guava",
                )
            }
        }
    }
    configurations.all {
        resolutionStrategy {
            force(
                "com.google.guava:listenablefuture:9999.0-empty-to-avoid-conflict-with-guava",
            )
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
