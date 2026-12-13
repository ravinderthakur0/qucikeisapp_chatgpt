pluginManagement {
  repositories {
    google {
      content {
        includeGroupByRegex("com\\.android.*")
        includeGroupByRegex("com\\.google.*")
        includeGroupByRegex("androidx.*")
      }
    }
    maven {
      url = uri("https://maven-central.storage-download.googleapis.com/maven2")
      content {
        includeGroupByRegex("org\\.jetbrains\\.kotlin(\\..*)?")
        includeGroup("com.google.devtools.ksp")
      }
    }
    mavenCentral()
    gradlePluginPortal()
  }
}

dependencyResolutionManagement {
  repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
  repositories {
    google()
    maven {
      url = uri("https://maven-central.storage-download.googleapis.com/maven2")
      content { includeGroup("org.robolectric") }
    }
    mavenCentral()
  }
}

rootProject.name = "Quickies"

include(":app")
