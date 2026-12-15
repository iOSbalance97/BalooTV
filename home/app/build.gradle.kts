import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// La firma es la misma que la de ViewBox TV: así ViewBox le deja leer su «Seguir viendo».
val propiedades = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val ficheroFirma = propiedades.getProperty("FIRMA_FICHERO")
val claveFirma = propiedades.getProperty("FIRMA_CLAVE")

android {
    namespace = "com.viewbox.home"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.viewbox.home"
        minSdk = 24
        targetSdk = 35
        versionCode = (project.findProperty("viewbox.versionCode") as String?)?.toIntOrNull() ?: 1
        versionName = (project.findProperty("viewbox.versionName") as String?) ?: "1.0.0"
    }

    signingConfigs {
        if (ficheroFirma != null && claveFirma != null) {
            create("viewbox") {
                storeFile = file(ficheroFirma)
                storePassword = claveFirma
                keyAlias = "viewbox"
                keyPassword = claveFirma
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("viewbox") ?: signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2026.05.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.palette:palette-ktx:1.0.0")
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
}
