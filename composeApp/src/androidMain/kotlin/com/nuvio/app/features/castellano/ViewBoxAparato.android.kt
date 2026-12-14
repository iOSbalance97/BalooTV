package com.nuvio.app.features.castellano

import android.app.ActivityManager
import android.content.Context
import android.hardware.display.DisplayManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.view.Display

/** El contexto de la app, para mirar el móvil. Se pone al arrancar (NuvioApplication). */
object ViewBoxAparatoAndroid {
    @Volatile
    internal var contexto: Context? = null

    fun iniciar(context: Context) {
        contexto = context.applicationContext
    }
}

internal actual fun detectarAparato(): RecomendacionAparato? {
    val ctx = ViewBoxAparatoAndroid.contexto ?: return null
    val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
    val memoria = ActivityManager.MemoryInfo().also { am?.getMemoryInfo(it) }
    // La RAM que anuncia el fabricante es algo mayor que la que ve Android: se redondea hacia arriba.
    val gb = memoria.totalMem / (1024.0 * 1024.0 * 1024.0)
    val gbAnunciados = kotlin.math.ceil(gb).toInt().coerceAtLeast(1)
    val pocaMemoria = am?.isLowRamDevice == true
    val nucleos = Runtime.getRuntime().availableProcessors()
    val de64 = Build.SUPPORTED_64_BIT_ABIS.isNotEmpty()

    val decodificadores = runCatching {
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder }
    }.getOrDefault(emptyList())

    fun porHardware(info: MediaCodecInfo): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            info.isHardwareAccelerated
        } else {
            val n = info.name.lowercase()
            !n.startsWith("omx.google.") && !n.startsWith("c2.android.") && !n.contains(".sw.")
        }

    fun soporta(tipo: String, ancho: Int, alto: Int): Boolean = decodificadores.any { info ->
        porHardware(info) && info.supportedTypes.any { it.equals(tipo, ignoreCase = true) } && runCatching {
            info.getCapabilitiesForType(tipo).videoCapabilities?.isSizeSupported(ancho, alto) == true
        }.getOrDefault(false)
    }

    val hevc1080 = soporta("video/hevc", 1920, 1080)
    val hevc4k = soporta("video/hevc", 3840, 2160)
    val avc4k = soporta("video/avc", 3840, 2160)
    val dv = decodificadores.any { info -> info.supportedTypes.any { it.equals("video/dolby-vision", ignoreCase = true) } }
    val pantallaHdr = runCatching {
        val dm = ctx.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        dm.getDisplay(Display.DEFAULT_DISPLAY)?.hdrCapabilities?.supportedHdrTypes?.isNotEmpty() == true
    }.getOrDefault(false)
    val de4k = hevc4k || avc4k

    val gama = when {
        pocaMemoria || gbAnunciados <= 3 || !de64 || !hevc1080 -> 2
        gbAnunciados >= 8 && nucleos >= 8 && hevc4k -> 0
        else -> 1
    }

    val partes = buildList {
        add("$gbAnunciados GB de memoria")
        add("$nucleos núcleos")
        add(
            when {
                hevc4k -> "4K en HEVC por hardware"
                de4k -> "4K por hardware (sin HEVC 4K)"
                hevc1080 -> "HEVC por hardware hasta 1080p"
                else -> "sin HEVC por hardware"
            },
        )
        if (dv) add("Dolby Vision") else if (pantallaHdr) add("pantalla HDR")
        if (!de64) add("de 32 bits")
    }

    return when (gama) {
        0 -> RecomendacionAparato(
            gama = "Gama alta",
            nivel = NivelCalidad.MAXIMA,
            escaladorMaximo = 3,
            altoMaximo = if (de4k) 2160 else 1080,
            hevc = true,
            dolbyVision = dv,
            detalle = partes.joinToString(", "),
        )
        1 -> RecomendacionAparato(
            gama = "Gama media",
            nivel = NivelCalidad.EQUILIBRADA,
            escaladorMaximo = 1,
            altoMaximo = if (de4k) 2160 else 1080,
            hevc = hevc1080,
            dolbyVision = dv,
            detalle = partes.joinToString(", "),
        )
        else -> RecomendacionAparato(
            gama = "Gama baja",
            nivel = NivelCalidad.LIGERA,
            escaladorMaximo = 0,
            altoMaximo = 1080,
            hevc = hevc1080,
            dolbyVision = false,
            detalle = partes.joinToString(", "),
        )
    }
}
