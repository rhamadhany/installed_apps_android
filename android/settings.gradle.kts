pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }

    plugins {
        id("com.android.library") version "9.3.1" apply false
        id("org.jetbrains.kotlin.android") version "2.42.20" apply false


    }
}

include(":src")
rootProject.name = "installed_apps_android"
