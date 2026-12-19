import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Resolve Google Maps API key securely from local.properties OR lib/config/secrets.local.dart
// (both files are gitignored so API keys are never committed to GitHub).
val localProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    }
}
val resolvedMapsApiKey: String = run {
    val fromProps = localProperties.getProperty("MAPS_API_KEY", "").trim()
    if (fromProps.isNotEmpty()) {
        fromProps
    } else {
        val secretsDart = rootProject.file("../lib/config/secrets.local.dart")
        if (secretsDart.exists()) {
            val match = Regex("""googleMapsApiKey\s*=\s*['"]([^'"]+)['"]""")
                .find(secretsDart.readText())
            match?.groupValues?.getOrNull(1)?.trim() ?: ""
        } else {
            ""
        }
    }
}

android {
    namespace = "com.tancarplay.tancarplay"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.tancarplay.tancarplay"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["MAPS_API_KEY"] = resolvedMapsApiKey
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
