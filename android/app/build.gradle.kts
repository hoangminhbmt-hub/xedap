plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Số bản tăng theo mỗi lần GitHub build (GITHUB_RUN_NUMBER); build trên máy = 1
val buildNo = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()

android {
    namespace = "vn.xedap.guard"
    compileSdk = 34

    defaultConfig {
        applicationId = "vn.xedap.guard"
        minSdk = 26          // Android 8.0 trở lên
        targetSdk = 34
        versionCode = buildNo
        versionName = "1.0.$buildNo"
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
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
