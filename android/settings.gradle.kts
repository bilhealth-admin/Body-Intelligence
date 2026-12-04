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
    // Keep this trio aligned with the Flutter 3.44 stable template. AGP 9.2
    // requires Gradle 9.4.1, which is outside Kotlin 2.2.20's supported range.
    id("com.android.application") version "9.0.1" apply false
    // Flutter versions before 3.47 still use the temporary legacy-KGP bridge
    // for plugins that have not completed their built-in Kotlin migration.
    id("org.jetbrains.kotlin.android") version "2.3.20" apply false
    id("com.google.gms.google-services") version "4.5.0" apply false
}

include(":app")
if (providers.gradleProperty("bilWearCompanion").orNull == "true") {
    include(":wear")
}
