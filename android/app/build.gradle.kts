plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Постоянный ключ подписи: секреты GitHub Actions (ANDROID_KEYSTORE_*). Локально, если их нет,
// сборка подписывается debug-ключом, как раньше.
val releaseKeystorePath: String? = System.getenv("ANDROID_KEYSTORE_PATH")
val hasReleaseKey: Boolean = !releaseKeystorePath.isNullOrBlank() && file(releaseKeystorePath!!).exists()

android {
    namespace = "ru.mojnavigator.moj_navigator"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ru.mojnavigator.moj_navigator"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // valhalla-mobile требует minSdk 24 (из AndroidManifest библиотеки)
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // .so-файлы сжаты и распаковываются при установке (extractNativeLibs=true).
    // Эмуляторы с трансляцией ARM (BlueStacks) надёжнее грузят распакованные библиотеки.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("releaseKey") {
                storeFile = file(releaseKeystorePath!!)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
                // v1 нужен старым Android и некоторым установщикам (BlueStacks), v2/v3: новые.
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("releaseKey")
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

dependencies {
    // Valhalla для Android: MIT, Maven Central (проверено: версия 0.6.6 есть в maven-metadata.xml)
    implementation("io.github.rallista:valhalla-mobile:0.6.6")
    // В POM valhalla-mobile эта библиотека объявлена как runtime; наш Kotlin-код использует ее типы (ValhallaConfig),
    // поэтому нужна на этапе компиляции (проверено: без нее сборка падает).
    implementation("io.github.rallista:valhalla-models-config:0.6.0")
}

flutter {
    source = "../.."
}
