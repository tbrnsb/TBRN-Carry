import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release credentials live outside version control. Debug builds use the SDK's
// debug key and remain available without release credentials.
val keystorePropertiesFile = rootProject.file(
    providers.gradleProperty("tbrnSigningProperties").getOrElse("key.properties")
)
val keystoreProperties = Properties()
if (keystorePropertiesFile.isFile) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}
val requiredSigningProperties = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingSigningProperties = requiredSigningProperties.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
val releaseStoreFile = keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { file(it) }
val releaseSigningError = when {
    !keystorePropertiesFile.isFile -> "Create android/key.properties or set -PtbrnSigningProperties to a signing properties file."
    missingSigningProperties.isNotEmpty() -> "Set ${missingSigningProperties.joinToString()} in the release signing properties."
    releaseStoreFile?.isFile != true -> "Set storeFile to an existing release keystore."
    else -> null
}
val checkReleaseSigning by tasks.registering {
    doLast {
        releaseSigningError?.let { throw GradleException("Release signing is required. $it") }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(checkReleaseSigning)
}

android {
    namespace = "com.tbrnsb.daily_companion"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications, which uses java.time on
        // API levels below 26. Without it the AAR metadata check fails and the
        // build stops with "Dependency ':flutter_local_notifications' requires
        // core library desugaring to be enabled for :app".
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.tbrnsb.daily_companion"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // gradle.properties keeps this code for both universal and split APKs.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (releaseSigningError == null) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            proguardFiles("proguard-rules.pro")
        }
    }

    // Deflate the native code inside downloadable APKs. This keeps the
    // offline map and receipt recognizer together in a single download.
    // Android extracts the libraries during installation.
    packaging {
        jniLibs.useLegacyPackaging = true
    }
}

// Build all phone variants in a single pass on memory-constrained machines.
// Leave Flutter's default outputs alone for existing release and CI scripts.
if (providers.gradleProperty("companionUniversal").orNull == "true") {
    androidComponents.finalizeDsl { config ->
        check(config.splits.abi.isEnable) { "Use --split-per-abi with companionUniversal." }
        val platforms = providers.gradleProperty("target-platform").orNull?.split(",")
        check(platforms == null || platforms.containsAll(listOf("android-arm", "android-arm64", "android-x64"))) {
            "Include android-arm,android-arm64,android-x64 for a universal release."
        }
        // Several plugins still ship x86 libraries. Flutter has no x86
        // release engine, so advertising that ABI would allow a broken install.
        config.packaging.jniLibs.excludes.add("**/x86/*.so")
        config.splits.abi.isUniversalApk = true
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

dependencies {
    // The same location runtime already used by geolocator.
    implementation("com.google.android.gms:play-services-location:21.2.0")
    // Bundle the Latin receipt model so scanning works offline on first use.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Backport of the java.time APIs flutter_local_notifications needs.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
}
