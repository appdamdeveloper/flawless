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
// Some plugins (desktop_drop) reach this build without a compileSdk.
// This must stay above evaluationDependsOn, before any project is evaluated.
subprojects {
    afterEvaluate {
        // Dynamic call: it works with both the old and the new Android DSL.
        extensions.findByName("android")?.withGroovyBuilder {
            if (getProperty("compileSdkVersion") == null) {
                "compileSdkVersion"(36)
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
