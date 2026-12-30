import java.io.IOException
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val releaseKeystoreProperties = Properties()
val releasePropertiesFile = rootProject.file("key.properties")
val requiredSigningProperties = listOf("storePassword", "keyPassword", "keyAlias", "storeFile")
val releaseSigningError = try {
    if (!releasePropertiesFile.isFile) {
        "Falta android/key.properties. Configura las credenciales de la clave de carga."
    } else {
        releasePropertiesFile.inputStream().use(releaseKeystoreProperties::load)
        val missingProperties = requiredSigningProperties.filter {
            releaseKeystoreProperties.getProperty(it).isNullOrBlank()
        }
        if (missingProperties.isNotEmpty()) {
            "Completa estas propiedades en android/key.properties: ${missingProperties.joinToString()}."
        } else {
            val keystore = File(releaseKeystoreProperties.getProperty("storeFile"))
            when {
                !keystore.isAbsolute -> "storeFile debe indicar la ruta absoluta del keystore."
                keystore.canonicalFile.toPath().startsWith(rootProject.projectDir.parentFile.canonicalFile.toPath()) ->
                    "storeFile debe apuntar a un keystore externo al repositorio."
                !keystore.isFile || !keystore.canRead() ->
                    "El keystore indicado en storeFile no existe o no se puede leer."
                else -> null
            }
        }
    }
} catch (_: IOException) {
    "No se pudo leer la configuración de firma release. Revisa android/key.properties y storeFile."
} catch (_: IllegalArgumentException) {
    "android/key.properties tiene un formato inválido. Revisa las secuencias de escape."
}

// Runs for release variants even when another Gradle task requests them indirectly.
val validateReleaseKeystore = tasks.register("validateReleaseKeystore") {
    doLast {
        releaseSigningError?.let { throw GradleException(it) }
    }
}
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        val variantName = variant.name.replaceFirstChar { it.uppercaseChar() }
        tasks.matching { it.name == "pre${variantName}Build" }.configureEach {
            dependsOn(validateReleaseKeystore)
        }
    }
}

android {
    namespace = "com.redsky.skygmovil"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.redsky.skygmovil"

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (releaseSigningError == null) {
                keyAlias = releaseKeystoreProperties.getProperty("keyAlias")
                keyPassword = releaseKeystoreProperties.getProperty("keyPassword")
                storeFile = File(releaseKeystoreProperties.getProperty("storeFile"))
                storePassword = releaseKeystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("com.google.mlkit:text-recognition:16.0.1")
}
