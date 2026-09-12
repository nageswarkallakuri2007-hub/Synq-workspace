allprojects {
    repositories {
        google()
        mavenCentral()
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

// Force third-party plugins to SDK 37 instantly as they load
subprojects {
    pluginManager.withPlugin("com.android.library") {
        val androidExt = extensions.getByName("android") as com.android.build.gradle.BaseExtension
        androidExt.compileSdkVersion(37) // <-- FIX THIS BACK TO 37
    }
}