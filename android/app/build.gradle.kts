plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Medición de rendimiento en el teléfono: con HOYMONI_PERF=1 la app se compila
// aparte (com.hoymoni.app.perf), sin Firebase. Seguir docs/DESARROLLO.md al pie de
// la letra: `flutter drive` sin --use-application-binary desinstaló la app real.
val perfBuild = System.getenv("HOYMONI_PERF") == "1"

android {
    namespace = "com.hoymoni.app"
    // flutter_local_notifications y androidx.core 1.19 exigen compilar contra
    // la API 37. Solo afecta la compilación: targetSdk y minSdk no cambian.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Requerido por flutter_local_notifications (notificaciones programadas).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Identificador definitivo (D56): Firebase y Play Store dependen de él;
        // no cambiarlo más.
        applicationId = "com.hoymoni.app"
        if (perfBuild) applicationIdSuffix = ".perf"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Firebase (inicio de sesión con Google, D56). `google-services.json` no va al
// repositorio (es público): sin él la app compila igual y solo ofrece
// "Continuar sin cuenta". Ver docs/DESARROLLO.md.
if (file("google-services.json").exists() && !perfBuild) {
    apply(plugin = "com.google.gms.google-services")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Temas AppCompat: la huella (local_auth) falla en Android 8 o anterior
    // sin ellos.
    implementation("androidx.appcompat:appcompat:1.7.1")
    // IA del propio teléfono (D66, capa 3). Pide Android 8; DeviceAi.kt la usa
    // solo si lo hay. Ver también AndroidManifest.xml (sin telemetría).
    implementation("com.google.mlkit:genai-prompt:1.0.0")
    implementation("com.google.mlkit:genai-common:1.0.0")
    implementation("com.google.mlkit:common:18.11.1")
    // Leer el texto de recibos y pantallazos (D103): el modelo latino lo trae
    // Google Play (una vez, compartido) y lee en el teléfono, sin internet. Así
    // el APK no crece 12 MB. Lo usa TextChannel.kt.
    implementation("com.google.android.gms:play-services-mlkit-text-recognition:19.0.2")
    // Leer un SMS con la app cerrada y las copias automáticas (D76, D77).
    implementation("androidx.work:work-runtime:2.11.2")
}
