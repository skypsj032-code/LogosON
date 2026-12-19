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
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("logosboxRelease")
            } else {
                signingConfigs.getByName("debug")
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
    implementation("com.google.android.gms:play-services-wearable:18.2.0")
}
