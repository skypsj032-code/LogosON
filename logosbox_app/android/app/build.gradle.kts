import java.util.Properties
import kotlin.math.max

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val sharedVersionProps = Properties()
val sharedVersionFile = rootProject.file("../../church-tv-mod/logosbox_version.properties")
if (sharedVersionFile.isFile) {
    sharedVersionFile.inputStream().use { sharedVersionProps.load(it) }
}

val resolvedVersionCode = sharedVersionProps.getProperty("versionCode")?.toIntOrNull()
    ?: flutter.versionCode
val resolvedVersionName = sharedVersionProps.getProperty("versionName")
    ?.takeIf { it.isNotBlank() }
    ?: flutter.versionName

android {
    // Compile the same native features as the phone APK, without apktool or the TV APK.
    val phone = rootProject.file("../../church-tv-mod")
    sourceSets.getByName("main") {
        java.srcDir(phone.resolve("src"))
        java.srcDir(phone.resolve("wear/src/shared/java"))
        res.srcDir(phone.resolve("android-res"))
    }
    namespace = "com.church.logosbox.logosbox_app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // AGP 9 disables generated res values unless enabled; flavors set app_name.
    buildFeatures {
        resValues = true
    }

    flavorDimensions += "distribution"
    productFlavors {
        // Existing sideload / CI APK. Same package, icons, and Watch 5.26.25 pairing.
        create("direct") {
            dimension = "distribution"
            isDefault = true
            applicationId = "yonsei_church.yonsei.tv.mod"
            resValue("string", "app_name", "로고스온")
        }
        // Google Play listing. Separate package so it can sit beside the direct install.
        create("playstore") {
            dimension = "distribution"
            applicationId = "app.logoson.player"
            // New Play apps must target API 36 (Android 16) since 2026-08-31.
            targetSdk = 36
            resValue("string", "app_name", "LogosON")
        }
    }

    defaultConfig {
        applicationId = "yonsei_church.yonsei.tv.mod"
        minSdk = max(flutter.minSdkVersion, 24)
        targetSdk = 35
        versionCode = resolvedVersionCode
        versionName = resolvedVersionName
    }

    // Strip stray x86_64/armeabi-v7a prebuilt dependency .so libs from non-Play builds.
    val isPlayStoreBuild = gradle.startParameter.taskNames.any {
        it.contains("playstore", ignoreCase = true)
    }
    if (!isPlayStoreBuild) {
        packaging {
            jniLibs {
                excludes += listOf("lib/armeabi-v7a/**", "lib/x86_64/**")
            }
        }
    }

    val keystorePath = System.getenv("LOGOSBOX_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
    val keystorePassword = System.getenv("LOGOSBOX_KEYSTORE_PASSWORD")
    val keyAliasName = System.getenv("LOGOSBOX_KEY_ALIAS")
    val keyAliasPassword = System.getenv("LOGOSBOX_KEY_PASSWORD")
    val hasReleaseSigning = keystorePath != null &&
        !keystorePassword.isNullOrEmpty() &&
        !keyAliasName.isNullOrEmpty() &&
        !keyAliasPassword.isNullOrEmpty()

    signingConfigs {
        if (hasReleaseSigning) {
            create("logosboxRelease") {
                storeFile = file(keystorePath)
                storePassword = keystorePassword
                keyAlias = keyAliasName
                keyPassword = keyAliasPassword
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("logosboxRelease")
            } else {
                null // Never sign an upgrade with a development certificate.
            }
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

dependencies {
    implementation("androidx.core:core:1.13.1")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.11.1")
    implementation("com.google.android.gms:play-services-wearable:18.2.0")
}

// CI and existing scripts run `flutter build apk --release` with no --flavor and
// then read build/app/outputs/flutter-apk/app-release.apk.
// With product flavors, assembleRelease builds every flavor and Flutter looks
// for app-release.apk, which is not produced. Publish the direct APK under the
// historical name, and keep the playstore APK out of that folder so the CI
// artifact glob (*.apk) still uploads only the direct APK.
val flutterApkDir = layout.buildDirectory.dir("outputs/flutter-apk")

tasks.configureEach {
    if (name == "assembleRelease") {
        doLast {
            val dir = flutterApkDir.get().asFile
            val direct = File(dir, "app-direct-release.apk")
            if (direct.isFile) {
                direct.copyTo(File(dir, "app-release.apk"), overwrite = true)
                direct.delete()
                File(dir, "app-direct-release.apk.sha1").delete()
            }
            File(dir, "app-playstore-release.apk").delete()
            File(dir, "app-playstore-release.apk.sha1").delete()
        }
    }
    if (name == "assembleDirectRelease") {
        doLast {
            val dir = flutterApkDir.get().asFile
            val direct = File(dir, "app-direct-release.apk")
            if (direct.isFile) {
                direct.copyTo(File(dir, "app-release.apk"), overwrite = true)
            }
        }
    }
}
