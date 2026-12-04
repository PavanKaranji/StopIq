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

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
