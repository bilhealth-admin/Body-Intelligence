pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // AGP 9.1.1 supports compile SDK 37 and requires Gradle 9.3.1.
    id("com.android.application") version "9.1.1" apply false
    // Keep the legacy Kotlin bridge on a compatible plugin while dependencies migrate.
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    id("com.google.gms.google-services") version "4.5.0" apply false
}

include(":app")
if (providers.gradleProperty("bilWearCompanion").orNull == "true") {
    include(":wear")
}
