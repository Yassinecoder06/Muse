import java.util.Properties

// Signs releases. Keep the key it points to: without it the phone refuses updates.
val keys = Properties().apply { rootProject.file("key.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) } }

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.muse.muse_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973" // only strips libraries; the app has no native code of its own

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true // flutter_local_notifications
    }

    defaultConfig {
        applicationId = "app.muse.muse_mobile"
        minSdk = 26 // ListenService: foreground services and notification channels
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keys.isNotEmpty()) create("release") {
            storeFile = file(keys.getProperty("storeFile"))
            storePassword = keys.getProperty("storePassword")
            keyAlias = keys.getProperty("keyAlias")
            keyPassword = keys.getProperty("keyPassword")
        }
    }

    buildTypes {
        release { signingConfig = signingConfigs.getByName(if (keys.isNotEmpty()) "release" else "debug") }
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

dependencies {
    implementation("androidx.core:core:1.13.1") // FileProvider
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
