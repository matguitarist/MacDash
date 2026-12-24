import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.matguitarist.macdash.panel"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.matguitarist.macdash.panel"
        // Android 7.0+ so older phones can be reused as panels.
        minSdk = 24
        // Kept at 35 for now: newer targets enforce Android's local-network permission.
        targetSdk = 35
        versionCode = 9
        versionName = "0.9.0"
        manifestPlaceholders["appLabel"] = "@string/app_name"
    }

    val keystorePropsFile = rootProject.file("keystore.properties")
    val keystoreProps = Properties().apply {
        if (keystorePropsFile.isFile) keystorePropsFile.inputStream().use(::load)
    }

    signingConfigs {
        if (keystorePropsFile.isFile) {
            create("release") {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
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
            signingConfigs.findByName("release")?.let { signingConfig = it }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    buildFeatures {
        compose = true
    }
}

dependencies {
    implementation("io.github.matguitarist.androidlib:glass:0.1.0")
    implementation("io.github.matguitarist.androidlib:qr:0.1.0")
    implementation("io.github.matguitarist.androidlib:store:0.2.1")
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
