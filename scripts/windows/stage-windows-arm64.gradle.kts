import org.gradle.jvm.tasks.Jar
import org.gradle.api.tasks.testing.Test
import org.gradle.api.file.DuplicatesStrategy
import java.util.jar.JarOutputStream
import java.util.jar.Manifest
import java.security.MessageDigest as Arm64JarDigest

// Stage a portable distribution independently of Compose's installer task.
// A small manifest JAR supplies the exact resolved application classpath.
tasks.register<Sync>("stageWindowsArm64Portable") {
    group = "distribution"
    description = "Stages the native Windows ARM64 app and its resolved JVM dependencies."
    notCompatibleWithConfigurationCache("Writes the portable launch manifest after staging dependencies.")
    dependsOn("desktopJar", "createRuntimeImage", "validateWindowsNativeLibraries")
    duplicatesStrategy = DuplicatesStrategy.EXCLUDE
    from(configurations.named("desktopRuntimeClasspath")) {
        eachFile {
            if (file.isFile && file.extension == "jar") {
                val hash = Arm64JarDigest.getInstance("SHA-256").digest(file.readBytes())
                    .take(12).joinToString("") { "%02x".format(it) }
                name = "${file.nameWithoutExtension}-$hash.jar"
            }
        }
    }
    from(tasks.named<Jar>("desktopJar").flatMap { it.archiveFile })
    into(layout.buildDirectory.dir("windows-arm64/input"))
    doLast {
        val manifest = Manifest().apply {
            mainAttributes.putValue("Manifest-Version", "1.0")
            mainAttributes.putValue("Main-Class", "com.nuvio.app.MainKt")
            mainAttributes.putValue("Class-Path", destinationDir.listFiles().orEmpty()
                .filter { it.extension == "jar" && it.name != "nuvio-launcher.jar" }
                .sortedBy(File::getName).joinToString(" ") { it.name })
        }
        JarOutputStream(destinationDir.resolve("nuvio-launcher.jar").outputStream(), manifest).use { }
    }
}

// KMP assigns its test classpath during target configuration. Add the packaged
// native resources afterwards so integration tests exercise the shipped DLLs.
afterEvaluate {
    tasks.named<Test>("desktopTest") {
        dependsOn("desktopJar")
        classpath += files(tasks.named<Jar>("desktopJar").flatMap { it.archiveFile })
    }
}
