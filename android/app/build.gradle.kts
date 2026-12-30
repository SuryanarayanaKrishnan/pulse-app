plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Beta key for friends-and-family builds, so every tester build installs over the previous one.
// Never committed: CI writes android/app/pulse-beta.keystore from the ANDROID_KEYSTORE_B64 secret
// and passes ANDROID_KEYSTORE_PASSWORD, only for pushes to main (the builds android-latest
// publishes). Pull-request and local builds use the debug key.
val betaStore = file("pulse-beta.keystore")
val betaPassword: String? = System.getenv("ANDROID_KEYSTORE_PASSWORD")
val hasBetaKey = betaStore.exists() && !betaPassword.isNullOrEmpty()

// Extra R8 settings for store builds (proguard-strict.pro): off unless the build sets the
// Gradle property pulseStrictR8=true (ORG_GRADLE_PROJECT_pulseStrictR8=true in the
// environment), so tester builds stay exactly as they are. Shrinking and renaming already
// run in every release build (the Flutter Gradle plugin turns them on).
val strictR8 = (findProperty("pulseStrictR8") as String?)?.toBoolean() == true

android {
    namespace = "com.pulse.pulse"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications needs java.time on older Android.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.pulse.pulse"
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

    signingConfigs {
        if (hasBetaKey) {
            create("beta") {
                storeFile = betaStore
                storePassword = betaPassword
                keyAlias = "pulsebeta"
                keyPassword = betaPassword
            }
        }
    }

    buildTypes {
        release {
            // Beta key when present (CI on main), else the debug keys so `flutter run --release`
            // and pull-request builds work.
            signingConfig = signingConfigs.findByName("beta") ?: signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (strictR8) proguardFiles("proguard-strict.pro")
        }
    }
}

// A tester build from main must carry the beta key, or it cannot update installs in place.
// On a CI push to main, a release build without the key stops here instead of falling back
// to the debug key. Local builds, pull requests and debug builds are unaffected.
val isMainPushOnCi = System.getenv("CI") == "true" &&
    System.getenv("GITHUB_EVENT_NAME") == "push" &&
    System.getenv("GITHUB_REF") == "refs/heads/main"
if (isMainPushOnCi && !hasBetaKey) {
    gradle.taskGraph.whenReady {
        if (allTasks.any { it.project == project && it.name.contains("Release") }) {
            throw GradleException(
                "A release build on main needs the beta signing key " +
                    "(android/app/pulse-beta.keystore and ANDROID_KEYSTORE_PASSWORD).",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // MailAlerts.kt queues a check with the same WorkManager the workmanager plugin uses.
    implementation("androidx.work:work-runtime:2.12.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
