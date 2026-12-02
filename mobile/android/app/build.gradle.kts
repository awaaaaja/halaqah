plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigning = listOf(
    "HALAQAH_ANDROID_KEYSTORE",
    "HALAQAH_ANDROID_STORE_PASSWORD",
    "HALAQAH_ANDROID_KEY_ALIAS",
    "HALAQAH_ANDROID_KEY_PASSWORD",
).associateWith { providers.environmentVariable(it) }

// Keep APK compression in sync with the manifest's native extraction setting.
val compactStagingApk = providers.environmentVariable("HALAQAH_COMPACT_STAGING_APK")
    .map { it.equals("true", ignoreCase = true) }
    .orElse(false)

android {
    namespace = "id.halaqah.halaqah_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {

        applicationId = "id.halaqah.mobile"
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

    buildFeatures { resValues = true }

    if (compactStagingApk.get() &&
        gradle.startParameter.taskNames.any { it.substringAfterLast(':') == "assembleStagingRelease" }
    ) {
        packaging.jniLibs.useLegacyPackaging = true
    }

    val productionSigning = signingConfigs.create("production") {
        storeFile = releaseSigning.getValue("HALAQAH_ANDROID_KEYSTORE").orNull
            ?.takeIf { it.isNotBlank() }?.let { rootProject.file(it) }
        storePassword = releaseSigning.getValue("HALAQAH_ANDROID_STORE_PASSWORD").orNull
        keyAlias = releaseSigning.getValue("HALAQAH_ANDROID_KEY_ALIAS").orNull
        keyPassword = releaseSigning.getValue("HALAQAH_ANDROID_KEY_PASSWORD").orNull
    }
    val debugSigning = signingConfigs.getByName("debug")

    flavorDimensions += "environment"
    productFlavors {
        create("dev") {
            dimension = "environment"
            applicationIdSuffix = ".dev"
            resValue("string", "app_name", "Halaqah Dev")
            signingConfig = debugSigning
        }
        create("staging") {
            dimension = "environment"
            applicationIdSuffix = ".staging"
            resValue("string", "app_name", "Halaqah Staging")
            signingConfig = debugSigning
        }
        create("prod") {
            dimension = "environment"
            resValue("string", "app_name", "Halaqah")
            signingConfig = productionSigning
        }
    }
}

tasks.configureEach {
    if (name == "preProdReleaseBuild") {
        doFirst {
            val missing = releaseSigning.filterValues { it.orNull.isNullOrBlank() }.keys
            if (missing.isNotEmpty()) {
                throw GradleException("Missing Halaqah Android release signing configuration: ${missing.joinToString()}")
            }
            val keyStore = rootProject.file(releaseSigning.getValue("HALAQAH_ANDROID_KEYSTORE").get())
            if (!keyStore.isFile) throw GradleException("The Halaqah Android release keystore is unavailable.")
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
