import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services") apply false
}

val stopiqDefines: Map<String, String> = (project.findProperty("dart-defines") as String?)
    ?.split(",")?.mapNotNull {
        val pair = String(Base64.getDecoder().decode(it)).split("=", limit = 2)
        if (pair.size == 2) pair[0] to pair[1] else null
    }?.toMap() ?: emptyMap()
val stopiqDemo = stopiqDefines["STOPIQ_LOCAL_DEMO"] == "true" &&
    stopiqDefines["USE_FIREBASE_EMULATORS"] == "true"
if (!stopiqDemo) apply(plugin = "com.google.gms.google-services")

val stopiqLocal = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val stopiqSigning = Properties().apply {
    val file = rootProject.file("key.properties")
    if (!stopiqDemo && file.exists()) file.inputStream().use { load(it) }
}
android {
    namespace = "com.stopiq.stopiq"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Final store identifier must be registered by the release owner.
        applicationId = "com.stopiq.stopiq"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(24, flutter.minSdkVersion)
        manifestPlaceholders["firebaseInitEnabled"] = (stopiqDefines["USE_FIREBASE_EMULATORS"] != "true").toString()
        manifestPlaceholders["firebaseAutoCollectionEnabled"] = (!stopiqDemo).toString()
        manifestPlaceholders["googleMapsApiKey"] = if (stopiqDemo) "" else stopiqDefines["GOOGLE_MAPS_API_KEY"] ?: stopiqLocal.getProperty("MAPS_API_KEY", "")
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (stopiqSigning.getProperty("storeFile") != null) {
                storeFile = file(stopiqSigning.getProperty("storeFile"))
                storePassword = stopiqSigning.getProperty("storePassword")
                keyAlias = stopiqSigning.getProperty("keyAlias")
                keyPassword = stopiqSigning.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Import the Firebase BoM
    implementation(platform("com.google.firebase:firebase-bom:34.16.0"))

    // Add the dependency for Firebase SDKs
    implementation("com.google.firebase:firebase-analytics")
}
