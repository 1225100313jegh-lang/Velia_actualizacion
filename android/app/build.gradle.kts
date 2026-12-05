import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // El plugin de Flutter va después de los plugins de Android y Kotlin.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProperties = Properties()
val signingPropertiesFile = rootProject.file("key.properties")
if (signingPropertiesFile.exists()) {
    signingPropertiesFile.inputStream().use(signingProperties::load)
}
val releaseStorePath = signingProperties.getProperty("storeFile")?.trim().orEmpty()
val releaseSigningConfigured = listOf("storePassword", "keyAlias", "keyPassword")
    .all {
        val value = signingProperties.getProperty(it)
        !value.isNullOrBlank() && !value.startsWith("REEMPLAZA")
    } &&
    releaseStorePath.isNotEmpty() && file(releaseStorePath).isFile
val isReleaseBuild = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}

if (isReleaseBuild && !releaseSigningConfigured) {
    throw GradleException(
        "Falta una firma release válida. Configura android/key.properties usando " +
            "android/key.properties.example; guarda la llave privada fuera del repositorio."
    )
}

android {
    namespace = "mx.velia.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Identificador único de esta aplicación en Android.
        applicationId = "mx.velia.app"
        // Las versiones mínima y objetivo se toman de la configuración de Flutter.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // La versión de Android se toma de pubspec.yaml.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (releaseSigningConfigured) {
        signingConfigs {
            create("release") {
                storeFile = file(releaseStorePath)
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (releaseSigningConfigured) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
