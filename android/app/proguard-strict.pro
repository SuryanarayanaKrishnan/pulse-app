# Extra R8 settings for store builds, off unless the build passes
# the Gradle property pulseStrictR8=true (see android/app/build.gradle.kts and
# docs/RELEASE_BUILDS.md). Shrinking and renaming already run in every
# release build through the Flutter Gradle plugin; this file only adds to it.

# Drop verbose, debug and info lines that plugins write to the Android log.
# Warnings and errors stay, for crash reports.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

# Keep line numbers in stack traces, with every file named "SourceFile".
# The mapping file R8 writes (build/app/outputs/mapping/release/mapping.txt)
# turns traces back into readable ones; keep it with the build, not in a
# public download.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
