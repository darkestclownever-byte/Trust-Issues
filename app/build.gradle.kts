plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.kptyagi.trustissues"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.kptyagi.trustissues"
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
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
    // The game itself is framework-only (Canvas + AudioTrack). The single
    // library dependency is Google Mobile Ads, wired with Google's official
    // TEST ad IDs (see AndroidManifest.xml / GameView.kt) - replace with real
    // AdMob IDs before publishing. This pulls AndroidX transitively, hence
    // android.useAndroidX=true in gradle.properties.
    implementation("com.google.android.gms:play-services-ads:23.1.0")
}
