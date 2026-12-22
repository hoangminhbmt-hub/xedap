import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Khoá ký APK cố định (để cài bản mới đè lên bản cũ, giữ lịch sử chuyến đi).
// Đọc từ android/key.properties (không đưa lên GitHub) hoặc biến môi trường trên GitHub Actions.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun keyProp(name: String, env: String): String? = keyProps.getProperty(name) ?: System.getenv(env)
val storeFilePath = keyProp("storeFile", "XEDAP_KEYSTORE")

android {
    namespace = "vn.xedap.guard"
    compileSdk = maxOf(37, flutter.compileSdkVersion)   // gói thông báo cần SDK 37 để biên dịch
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // gói thông báo (nhắc dự báo tối hôm trước) cần desugaring
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Giữ nguyên mã ứng dụng của Hành Trình để cài đè lên bản đã cài
        applicationId = "com.hanhtrinh.hanh_trinh"
        minSdk = maxOf(26, flutter.minSdkVersion)   // Android 8.0 trở lên (phần canh xe cần)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (storeFilePath != null) {
            create("release") {
                storeFile = file(storeFilePath)
                storePassword = keyProp("storePassword", "XEDAP_STORE_PASSWORD")
                keyAlias = keyProp("keyAlias", "XEDAP_KEY_ALIAS")
                keyPassword = keyProp("keyPassword", "XEDAP_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0") // giao diện vân tay (local_auth)
    testImplementation("junit:junit:4.13.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
