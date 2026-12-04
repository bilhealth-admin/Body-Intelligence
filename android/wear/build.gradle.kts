import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val signingFile = project.file("../key.properties")
val wearVersionCode = providers.gradleProperty("bilWearVersionCode").map(String::toInt)
val wearVersionName = providers.gradleProperty("bilWearVersionName")
val usePhoneReleaseKey = signingFile.isFile && wearVersionCode.isPresent && wearVersionName.isPresent

android {
    namespace = "com.bilhealth.bodyintelligencelog.wear"
    compileSdk = 36
    sourceSets["main"].java.srcDir(project.file("../wear-common/src/main/kotlin"))

    defaultConfig {
        // Google Play services requires the same app ID and signing identity on both peers.
        applicationId = "com.bilhealth.bodyintelligencelog"
        minSdk = 30
        targetSdk = 36
        versionCode = wearVersionCode.getOrElse(1)
        versionName = wearVersionName.getOrElse("0.0.0")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (usePhoneReleaseKey) {
        val phoneSigning = Properties().apply { signingFile.inputStream().use(::load) }
        signingConfigs.create("phoneRelease") {
            storeFile = rootProject.file(phoneSigning.getProperty("storeFile"))
            storePassword = phoneSigning.getProperty("storePassword")
            keyAlias = phoneSigning.getProperty("keyAlias")
            keyPassword = phoneSigning.getProperty("keyPassword")
        }
        buildTypes.named("release") {
            signingConfig = signingConfigs.getByName("phoneRelease")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:20.0.1")
    implementation("androidx.wear.tiles:tiles:1.6.2")
    implementation("androidx.wear.protolayout:protolayout:1.4.2")
    implementation("androidx.wear.protolayout:protolayout-material3:1.4.2")
    testImplementation("junit:junit:4.13.2")
    // Local JVM tests need the Android JSON implementation outside the framework stubs.
    testImplementation("com.vaadin.external.google:android-json:0.0.20131108.vaadin1")
}
