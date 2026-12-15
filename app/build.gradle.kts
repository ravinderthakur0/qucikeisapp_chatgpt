import com.google.gms.googleservices.GoogleServicesPlugin.MissingGoogleServicesStrategy

plugins {
  alias(libs.plugins.android.application)
  alias(libs.plugins.kotlin.compose)
  alias(libs.plugins.google.devtools.ksp)
  alias(libs.plugins.secrets)
  alias(libs.plugins.google.services)
}

android {
  namespace = "com.example"
  compileSdk { version = release(36) { minorApiLevel = 1 } }
  val ciBuildNumber = providers.environmentVariable("QUICKIES_VERSION_CODE").orNull?.toInt()
  val releaseKeyPath = providers.environmentVariable("KEYSTORE_PATH").orNull
  val releaseStorePassword = providers.environmentVariable("STORE_PASSWORD").orNull
  val releaseKeyPassword = providers.environmentVariable("KEY_PASSWORD").orNull
  val hasReleaseSigning = releaseStorePassword != null && releaseKeyPassword != null
  val googleDemoAds = providers.environmentVariable("QUICKIES_GOOGLE_DEMO_ADS").orNull == "true"
  val googleDemoAppId = "ca-app-pub-3940256099942544~3347511713"

  defaultConfig {
    val diagnostics = providers.environmentVariable("QUICKIES_DEVELOPER_DIAGNOSTICS").orNull != "false"
    val gitCommit = providers.environmentVariable("GITHUB_SHA").orNull?.takeIf { it.matches(Regex("[0-9a-f]{40}")) } ?: "local"
    buildConfigField("boolean", "DEVELOPER_DIAGNOSTICS", diagnostics.toString())
    buildConfigField("String", "GIT_COMMIT", "\"$gitCommit\"")
    applicationId = "com.aistudio.quickiesnews.krxvpz"
    buildConfigField("boolean", "GOOGLE_DEMO_ADS", googleDemoAds.toString())
    manifestPlaceholders["adMobAppId"] = if (googleDemoAds) googleDemoAppId else "ca-app-pub-7539401624128726~5849056926"
    minSdk = 24
    targetSdk = 36
    versionCode = ciBuildNumber?.let { Math.addExact(10_000, it) } ?: 3
    versionName = "2.1-beta"

    testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
  }

  // Do not remove or modify these signingConfigs. They are necessary for building, installing,
  // and updating Android apps in AI Studio.
  signingConfigs {
    create("release") {
      val keystorePath = releaseKeyPath ?: "${rootDir}/my-upload-key.jks"
      storeFile = file(keystorePath)
      storePassword = releaseStorePassword
      keyAlias = providers.environmentVariable("KEY_ALIAS").orElse("upload").get()
      keyPassword = releaseKeyPassword
    }
    create("debugConfig") {
      storeFile = file("${rootDir}/debug.keystore")
      storePassword = "android"
      keyAlias = "androiddebugkey"
      keyPassword = "android"
    }
  }

  buildTypes {
    release {
      isCrunchPngs = false
      isMinifyEnabled = false
      proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
      // Do not remove or modify this signingConfig assignment. It is necessary for Android apps in
      // AI Studio.
      if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release")
    }
    debug {
      buildConfigField("boolean", "GOOGLE_DEMO_ADS", "true")
      manifestPlaceholders["adMobAppId"] = googleDemoAppId
      // Do not remove or modify this signingConfig assignment. It is necessary for Android apps in
      // AI Studio.
      if (rootProject.file("debug.keystore").isFile) {
        signingConfig = signingConfigs.getByName("debugConfig")
      }
    }
  }
  compileOptions {
    isCoreLibraryDesugaringEnabled = true
    sourceCompatibility = JavaVersion.VERSION_11
    targetCompatibility = JavaVersion.VERSION_11
  }
  buildFeatures {
    compose = true
    buildConfig = true
  }
  testOptions { unitTests { isIncludeAndroidResources = true } }
  sourceSets.getByName("main").assets.srcDir(layout.buildDirectory.dir("generated/quickiesPrompt").get().asFile)
  sourceSets.getByName("main").assets.srcDir(rootProject.file("shared/content"))
  dependenciesInfo {
    includeInApk = false
    includeInBundle = true
  }
}

val prepareMasterPrompt by tasks.registering(Copy::class) {
  from(rootProject.file("functions/master-prompt.txt"), rootProject.file("admin-web/default-research.json"))
  into(layout.buildDirectory.dir("generated/quickiesPrompt"))
}
tasks.named("preBuild") { dependsOn(prepareMasterPrompt) }

// Configure the Secrets Gradle Plugin to use .env and .env.example files
// to match the convention used in Web projects.
secrets {
  propertiesFileName = ".env"
  defaultPropertiesFileName = ".env.example"
  ignoreList.add("FIREBASE_APPCHECK_DEBUG_TOKEN")
}

googleServices { missingGoogleServicesStrategy = MissingGoogleServicesStrategy.WARN }

// Some unused dependencies are commented out below instead of being removed.
// This makes it easy to add them back in the future if needed.
dependencies {
  coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
  implementation(project(":shared"))
  implementation(platform(libs.androidx.compose.bom))
  implementation(platform(libs.firebase.bom))
  // implementation(libs.accompanist.permissions)
  implementation(libs.androidx.activity.compose)
  // implementation(libs.androidx.camera.camera2)
  // implementation(libs.androidx.camera.core)
  // implementation(libs.androidx.camera.lifecycle)
  // implementation(libs.androidx.camera.view)
  implementation(libs.androidx.compose.material.icons.core)
  implementation(libs.androidx.compose.material.icons.extended)
  implementation(libs.androidx.compose.material3)
  implementation(libs.androidx.compose.ui)
  implementation(libs.androidx.compose.ui.graphics)
  implementation(libs.androidx.compose.ui.tooling.preview)
  implementation(libs.androidx.core.ktx)
  implementation(libs.androidx.datastore.preferences)
  implementation(libs.androidx.lifecycle.runtime.compose)
  implementation(libs.androidx.lifecycle.runtime.ktx)
  implementation(libs.androidx.lifecycle.viewmodel.compose)
  // implementation(libs.androidx.navigation.compose)
  implementation(libs.androidx.room.ktx)
  implementation(libs.androidx.room.runtime)
  implementation(libs.coil.compose)
  // implementation(libs.converter.moshi)
  implementation(libs.androidx.work.runtime)
  implementation(libs.google.mobile.ads)
  implementation(libs.google.ump)
  implementation(libs.firebase.firestore)
  implementation(libs.firebase.functions)

  implementation(libs.firebase.auth)
  implementation(libs.firebase.appcheck.recaptcha)
  implementation(libs.firebase.appcheck.debug)
  implementation(libs.kotlinx.coroutines.android)
  implementation(libs.kotlinx.coroutines.core)
  implementation(libs.kotlinx.coroutines.reactive)
  // implementation(libs.logging.interceptor)
  // implementation(libs.moshi.kotlin)
  implementation(libs.okhttp)
  implementation("org.jsoup:jsoup:1.24.1")
  // implementation(libs.play.services.location)
  // implementation(libs.retrofit)
  testImplementation(libs.androidx.compose.ui.test.junit4)
  testImplementation(libs.androidx.core)
  testImplementation(libs.androidx.junit)
  testImplementation(libs.junit)
  testImplementation(libs.kotlinx.coroutines.test)
  testImplementation(libs.robolectric)
  androidTestImplementation(platform(libs.androidx.compose.bom))
  androidTestImplementation(libs.androidx.compose.ui.test.junit4)
  androidTestImplementation(libs.androidx.espresso.core)
  androidTestImplementation(libs.androidx.junit)
  androidTestImplementation(libs.androidx.runner)
  debugImplementation(libs.androidx.compose.ui.test.manifest)
  debugImplementation(libs.androidx.compose.ui.tooling)
  "ksp"(libs.androidx.room.compiler)
  // "ksp"(libs.moshi.kotlin.codegen)
}
