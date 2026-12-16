allprojects {
    repositories {
        google()
        mavenCentral()
    }
    // posthog_flutter asks for posthog-android as a version range, which makes Gradle
    // fetch Maven Central's version list on every cold build. When that list fails to
    // load the release build fails. One exact version needs no list.
    configurations.all {
        resolutionStrategy.force("com.posthog:posthog-android:3.77.1")
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
