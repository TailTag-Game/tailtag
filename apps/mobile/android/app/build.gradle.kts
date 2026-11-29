import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing for store builds (#546). The owner keeps an untracked
// android/key.properties that points to an upload keystore outside the
// repository. With no file, release builds stay unsigned, as CI needs.
// An incomplete or unreadable file fails release builds only. Messages name
// a missing key or file and never print a value. See docs/development/mobile.md.
val releaseSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val releaseSigningFile = rootProject.file("key.properties")
val releaseSigningProperties = Properties()
val releaseSigningProblem: String? =
    if (!releaseSigningFile.exists()) {
        null
    } else if (
        // A backslash starts an escape in a properties file. A Windows path
        // such as C:\Users\... throws here, so report it instead of failing
        // every build during configuration.
        runCatching {
            releaseSigningFile.inputStream().use { releaseSigningProperties.load(it) }
        }.isFailure
    ) {
        "android/key.properties could not be read. Write Windows paths with forward slashes, such as C:/Users/<you>/tailtag-upload.jks."
    } else {
        val missing = releaseSigningKeys.filter {
            releaseSigningProperties.getProperty(it).isNullOrBlank()
        }
        when {
            missing.isNotEmpty() ->
                "android/key.properties is missing: ${missing.joinToString(", ")}."
            !file(releaseSigningProperties.getProperty("storeFile")).isFile ->
                "The storeFile in android/key.properties names a file that does not exist."
            else -> null
        }
    }
val releaseSigningReady = releaseSigningFile.exists() && releaseSigningProblem == null

android {
    namespace = "app.tailtag"
    // permission_handler_android 14.1 needs compileSdk 37 or later (#511).
    // The target SDK stays on the Flutter default.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.tailtag"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningReady) {
            create("release") {
                storeFile = file(releaseSigningProperties.getProperty("storeFile"))
                storePassword = releaseSigningProperties.getProperty("storePassword")
                keyAlias = releaseSigningProperties.getProperty("keyAlias")
                keyPassword = releaseSigningProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (releaseSigningReady) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

val checkReleaseSigning by tasks.registering {
    description = "Fails a release build when android/key.properties is incomplete or unreadable."
    val problem = releaseSigningProblem
    doLast {
        if (problem != null) {
            throw GradleException(problem)
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(checkReleaseSigning)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
