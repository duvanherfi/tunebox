import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signing key, kept out of the repository. Without it the build
// still works — it falls back to the debug key — so a fresh clone compiles;
// only the release someone installs needs the real one.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.tunebox.tunebox"
    // Pinned above the Flutter default because flutter_secure_storage compiles
    // against SDK 37. Android SDKs are backward compatible, so raising the
    // compile target does not change which devices can install the app.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.tunebox.tunebox"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            storeFile = keyProperties.getProperty("storeFile")?.let { rootProject.file(it) }
            storePassword = keyProperties.getProperty("storePassword")

            // v2 is what every device that can install this app verifies; v3
            // additionally lets the key be replaced later without every install
            // having to be removed first.
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    // Lint under AGP 9 crashes inside file_selector_android's sources ("a bug
    // in lint or one of the libraries it depends on") and fails the release
    // build with it. flutter analyze and the tests are this project's checks;
    // the vital-lint pass over third-party plugins adds nothing it can act on.
    lint {
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            // Every build of a given version has to be signed by the same key or
            // Android refuses to install it over the last one. Updates outside a
            // store are the whole point here, so this is the release's identity.
            signingConfig = signingConfigs.getByName(
                if (keyProperties.isEmpty) "debug" else "release",
            )
        }
    }
}

// Outside `android`: Kotlin 2.4 turned the old `kotlinOptions` block inside it
// into a compile error.
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Same version flutter_chrome_cast builds against; its dependency is not
    // exported, and CastControl talks to the session directly for the two
    // things the plugin does not pass along: custom messages and the
    // speaker's own volume changes.
    implementation("com.google.android.gms:play-services-cast-framework:21.5.0")
}
