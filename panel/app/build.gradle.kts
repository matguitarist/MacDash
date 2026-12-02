plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.matguitarist.macdash.panel"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.matguitarist.macdash.panel"
        // Android 7.0+ so older phones can be reused as panels.
        minSdk = 24
        // Kept at 35 for now: newer targets enforce Android's local-network permission.
        targetSdk = 35
        versionCode = 3
        versionName = "0.3.0"
        manifestPlaceholders["appLabel"] = "@string/app_name"
    }

    buildTypes {
        // Debug and test copies never pass for the release: their own id, name and striped icon.
        // `-PtestCopy` gives a throwaway copy for checks, separate from the debug one.
        debug {
            val testCopy = project.hasProperty("testCopy")
            applicationIdSuffix = if (testCopy) ".test" else ".debug"
            manifestPlaceholders["appLabel"] = if (testCopy) "MacDash Test" else "MacDash Debug"
        }
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
    }
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)

    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons.extended)
    debugImplementation(libs.compose.ui.tooling)

    implementation(libs.okhttp)
    implementation(libs.kotlinx.serialization.json)

    testImplementation(libs.junit)
}
