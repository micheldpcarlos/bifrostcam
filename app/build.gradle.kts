plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "io.github.micheldpcarlos.bifrostcam"
    compileSdk = 35

    defaultConfig {
        applicationId = "io.github.micheldpcarlos.bifrostcam"
        minSdk = 27
        targetSdk = 35
        versionCode = 2
        versionName = "0.1.1"
    }
    // Set by release.sh. Without them, only debug builds are signed.
    val keystore = System.getenv("BIFROSTCAM_KEYSTORE")
    if (keystore != null) {
        signingConfigs.create("release") {
            storeFile = file(keystore)
            storePassword = System.getenv("BIFROSTCAM_KEYSTORE_PASSWORD")
            keyAlias = "bifrostcam"
            keyPassword = storePassword
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("release")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}
