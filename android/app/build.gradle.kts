import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// 从仓库根目录 VERSION 读取统一版本号
val versionProps = Properties().apply {
    val versionFile = rootProject.file("../VERSION")
    if (versionFile.exists()) {
        versionFile.inputStream().use { load(it) }
    }
}
val appVersionName = versionProps.getProperty("VERSION_NAME", "1.4.0").trim()
val appVersionCode = versionProps.getProperty("VERSION_CODE", "5").trim().toIntOrNull() ?: 5

// 从本地忽略的 signing.properties 或环境变量读取签名信息（绝不硬编码密码）
val signingProps = Properties().apply {
    val propFile = rootProject.file("signing.properties")
    if (propFile.exists()) {
        propFile.inputStream().use { load(it) }
    }
}
val keystorePath = System.getenv("ANDROID_KEYSTORE_FILE")
    ?: signingProps.getProperty("storeFile", "subpulse-release.jks")
val keystoreFile = rootProject.file(keystorePath)
val keystorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
    ?: signingProps.getProperty("storePassword")
val keystoreAlias = System.getenv("ANDROID_KEY_ALIAS")
    ?: signingProps.getProperty("keyAlias")
val keystoreKeyPassword = System.getenv("ANDROID_KEY_PASSWORD")
    ?: signingProps.getProperty("keyPassword")
val hasValidSigning = keystoreFile.exists()
    && !keystorePassword.isNullOrBlank()
    && !keystoreAlias.isNullOrBlank()
    && !keystoreKeyPassword.isNullOrBlank()

android {
    namespace = "com.subpulse.android"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.subpulse.android"
        minSdk = 26
        targetSdk = 34
        versionCode = appVersionCode
        versionName = appVersionName
    }

    signingConfigs {
        if (hasValidSigning) {
            create("fixed") {
                storeFile = keystoreFile
                storePassword = keystorePassword
                keyAlias = keystoreAlias
                keyPassword = keystoreKeyPassword
            }
        }
    }

    buildTypes {
        getByName("debug") {
            if (hasValidSigning) {
                signingConfig = signingConfigs.getByName("fixed")
            }
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (hasValidSigning) {
                signingConfigs.getByName("fixed")
            } else {
                signingConfigs.getByName("debug")
            }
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

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.6")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.work:work-runtime-ktx:2.9.1")

    implementation(platform("androidx.compose:compose-bom:2024.09.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")

    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
