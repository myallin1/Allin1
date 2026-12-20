plugins {
    id("com.google.gms.google-services") version "4.4.4" apply false
}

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

// flutter_webrtc's Android module contains a Kotlin helper referenced by a
// Java source file. With the current AGP/Kotlin toolchain Gradle may schedule
// Java compilation before Kotlin compilation, so javac cannot see that helper
// even though it is present in the plugin sources. Make the dependency
// explicit for that module only; this does not change runtime behavior.
subprojects {
    if (name == "flutter_webrtc") {
        // The plugin keeps one Kotlin source under src/main/java. Newer AGP
        // source-set handling does not include that file in compileKotlin,
        // even though Java sources in the same module reference it.
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            source(fileTree(projectDir.resolve("src/main/java")) {
                include("**/*.kt")
            })
        }

        tasks.withType<org.gradle.api.tasks.compile.JavaCompile>().configureEach {
            val variant = name
                .removePrefix("compile")
                .removeSuffix("JavaWithJavac")
            if (variant.isNotEmpty()) {
                dependsOn("compile${variant}Kotlin")
                // flutter_webrtc's Java sources reference its Kotlin helper,
                // but this legacy plugin does not expose Kotlin output to
                // javac automatically under the current AGP toolchain.
                classpath = project.files(
                    classpath,
                    layout.buildDirectory.dir(
                        "tmp/kotlin-classes/${variant.lowercase()}"
                    )
                )
            }
        }
    }

    // GeneratedPluginRegistrant.java is compiled by the app module and
    // references Kotlin plugin classes from sibling Flutter plugin modules.
    // With the current Kotlin/AGP combination those classes are not always
    // visible on javac's compile classpath for the selected flavor.  Add the
    // matching Kotlin outputs and dependencies for the app Java compile task.
    if (name == "app") {
        tasks.withType<org.gradle.api.tasks.compile.JavaCompile>().configureEach {
            val variant = name
                .removePrefix("compile")
                .removeSuffix("JavaWithJavac")
            if (variant.isNotEmpty()) {
                // App flavors are named AdminDebug/AdminRelease while
                // library plugins expose only debug/release variants.
                val pluginVariant = when {
                    variant.endsWith("Debug") -> "Debug"
                    variant.endsWith("Release") -> "Release"
                    variant.endsWith("Profile") -> "Profile"
                    else -> variant
                }
                // These two FlutterFire plugins expose Kotlin plugin classes
                // directly in GeneratedPluginRegistrant.java. Register their
                // library Kotlin compile tasks explicitly; relying only on
                // the sibling task-name scan is racy during project setup.
                val flutterFirePlugins = listOf("firebase_analytics", "firebase_performance")
                flutterFirePlugins.forEach { pluginName ->
                    if (rootProject.findProject(":$pluginName") != null) {
                        dependsOn(":$pluginName:compile${pluginVariant}Kotlin")
                    }
                }
                val kotlinProjects = rootProject.subprojects.filter { sibling ->
                    sibling != project &&
                        sibling.tasks.names.contains("compile${pluginVariant}Kotlin")
                }
                dependsOn(
                    kotlinProjects.map { sibling ->
                        sibling.tasks.named("compile${pluginVariant}Kotlin")
                    }
                )
                classpath = project.files(
                    classpath,
                    flutterFirePlugins.map { pluginName ->
                        rootProject.layout.buildDirectory.dir(
                            "$pluginName/tmp/kotlin-classes/${pluginVariant.lowercase()}"
                        )
                    },
                    kotlinProjects.map { sibling ->
                        sibling.layout.buildDirectory.dir(
                            "tmp/kotlin-classes/${pluginVariant.lowercase()}"
                        )
                    }
                )
            }
        }
    }
}

// FIX (build failure): sentry_flutter (and other older Flutter
// plugins pulled from pub cache) ship their own Android module with a
// Kotlin compiler config pinned to languageVersion "1.6" -- Kotlin
// 2.x (we're on 2.2.20, see settings.gradle.kts) refuses to compile
// against a language version that old ("Language version 1.6 is no
// longer supported; please, use version 1.8 or greater."), and this
// setting lives inside the PLUGIN's own build.gradle, not ours, so it
// can't be fixed by editing this repo's source. Forcing every
// subproject's Kotlin compile tasks to a modern language/API version
// here overrides whatever each plugin module set internally. This is
// the standard workaround for this exact class of error across the
// Flutter plugin ecosystem while individual plugins catch up to
// newer Kotlin Gradle Plugin versions.
// FIX v2: setting the extension-level default (above approach) was not
// enough -- sentry_flutter's own build.gradle sets languageVersion="1.6"
// directly on its KotlinCompile TASK, and task-level config always wins
// over the project's extension default. That's exactly why the error
// showed apiVersion=1.9 (nothing overrode our extension default) but
// languageVersion stuck at 1.6 (task-level override survived). Fix: force
// every KotlinCompile task's compilerOptions directly.
// FIX v3: v2 wrapped this in "afterEvaluate {}", which crashed with
// "Cannot run Project.afterEvaluate(Action) when the project is already
// evaluated" -- because the "evaluationDependsOn(:app)" line above forces
// :app to evaluate early (during some other subproject's evaluation), so
// by the time this block's own loop reached :app, it was already
// evaluated, and Gradle refuses to schedule a NEW afterEvaluate callback
// on a project that already finished evaluating.
// We still need afterEvaluate semantics (run AFTER the plugin's own
// build.gradle sets its task-level languageVersion=1.6, so our override
// applies last and wins) -- so check project.state.executed first: if
// the project already evaluated, run the config directly right now
// (safe, since "already evaluated" means the plugin's own settings are
// already in place); otherwise register the normal afterEvaluate.
subprojects {
    val applyKotlinVersionFix: Project.() -> Unit = {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_9)
                apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_1_9)
            }
        }
    }
    if (state.executed) {
        applyKotlinVersionFix()
    } else {
        afterEvaluate { applyKotlinVersionFix() }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
