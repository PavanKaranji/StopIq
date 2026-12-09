allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir = File(rootProject.projectDir, "../build")
rootProject.buildDir = newBuildDir
rootProject.layout.buildDirectory.value(rootProject.layout.projectDirectory.dir(newBuildDir.absolutePath))

subprojects {
    val newSubprojectBuildDir = File(newBuildDir, project.name)
    project.buildDir = newSubprojectBuildDir
    project.layout.buildDirectory.value(project.layout.projectDirectory.dir(newSubprojectBuildDir.absolutePath))
}

// file_picker's cached Android build declares API 34, but its lifecycle
// dependency requires API 36. Align only that library with Flutter's SDK.
subprojects {
    if (name == "file_picker") {
        plugins.withId("com.android.library") {
            extensions.getByType<com.android.build.api.variant.LibraryAndroidComponentsExtension>()
                .finalizeDsl { library ->
                    if ((library.compileSdk ?: 0) < 36) library.compileSdk = 36
                }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
