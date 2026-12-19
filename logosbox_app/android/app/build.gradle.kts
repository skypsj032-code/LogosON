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

    defaultConfig {
        applicationId = "yonsei_church.yonsei.tv.mod"
        minSdk = max(flutter.minSdkVersion, 24)
        targetSdk = 35
        versionCode = resolvedVersionCode
        versionName = resolvedVersionName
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
