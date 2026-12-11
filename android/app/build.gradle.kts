plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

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

    buildTypes {
        release {
            // TODO: своя подпись релиза (keystore в секретах GitHub). Сейчас подпись debug-ключом,
            // чтобы APK из CI вообще устанавливался. Для RuStore/Google Play так нельзя.
            signingConfig = signingConfigs.getByName("debug")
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
