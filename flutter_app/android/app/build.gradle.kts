plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Production and integration use registrations recorded in PRODUCTION_CONFIG.md.
val quickiesDistribution = providers.gradleProperty("quickiesDistribution")
    .orElse(providers.environmentVariable("QUICKIES_ANDROID_DISTRIBUTION"))
    .orElse("development")
    .get()
val quickiesApplicationId = when (quickiesDistribution) {
    "development" -> "online.quickies.migration.quickies"
    "integration" -> "online.quickies.migration.quickies.finaltest"
    "production" -> "com.aistudio.quickiesnews.krxvpz"
    else -> throw GradleException("Unknown Quickies distribution: $quickiesDistribution")
}

android {
    namespace = "online.quickies.migration.quickies"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = quickiesApplicationId
        manifestPlaceholders["quickiesAdMobAppId"] = if (quickiesDistribution == "production") {
            "ca-app-pub-7539401624128726~5849056926"
        } else {
            "ca-app-pub-3940256099942544~3347511713"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // The existing signing pipeline processes unsigned production inputs.
            if (quickiesDistribution != "production") {
                signingConfig = signingConfigs.getByName("debug")
            }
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
