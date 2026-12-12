package com.nuvio.app.features.player

import com.nuvio.app.core.ui.NuvioToastController
import com.nuvio.app.features.castellano.Castellano
import com.nuvio.app.features.watching.domain.isShortPlaceholderDuration

/** El último enlace ya comprobado, para mirar cada uno una sola vez. */
private var enlaceDeAvisoComprobado: String? = null

/** El último enlace al que ya se le ha comprobado la duración. */
private var enlaceDeDuracionComprobado: String? = null

/**
 * ViewBox: algunas fuentes (AnimeSub+, Torrentio con clave…) no fallan cuando un enlace no está disponible en tu
 * servicio, sino que mandan un vídeo corto con el aviso. El reproductor lo toma por bueno y no salta. Si el vídeo dura
 * menos de dos minutos, lo eligió la reproducción automática y lo que se pidió dura más, se salta al siguiente
 * enlace bueno, de cualquier fuente, igual que si hubiera fallado. Lo elegido a mano no se toca.
 */
internal fun PlayerScreenRuntime.comprobarVideoDeAviso() {
    comprobarDuracion()
    if (!isShortPlaceholderDuration(playbackSnapshot.durationMs)) return
    val url = activeSourceUrl
    if (url.isBlank() || url == enlaceDeAvisoComprobado) return
    enlaceDeAvisoComprobado = url
    val esperado = Castellano.duracionEsperadaMin()
    if (esperado != null && esperado < 5) return
    if (tryFallbackToNextSourceAfterError(message = null, aunqueYaHayaEmpezado = true)) {
        NuvioToastController.show("Este enlace era un aviso de la fuente. Probando el siguiente…")
    }
}

/** Cuánto puede durar de más o de menos un enlace respecto a lo que dice TMDB antes de tomarlo por otra cosa. */
internal const val DURACION_MAXIMA_RELATIVA = 1.7
internal const val DURACION_MINIMA_RELATIVA = 0.5

/** Si [realMs] no cuadra con los [esperadoMin] minutos que debería durar (cuando se sabe y no es algo muy corto). */
internal fun duracionNoCuadra(realMs: Long, esperadoMin: Int?): Boolean {
    if (esperadoMin == null || esperadoMin < 5 || isShortPlaceholderDuration(realMs) || realMs <= 0) return false
    val realMin = realMs / 60_000.0
    return realMin > esperadoMin * DURACION_MAXIMA_RELATIVA || realMin < esperadoMin * DURACION_MINIMA_RELATIVA
}

/**
 * ViewBox: el enlace elegido solo dura lo que no es (One Piece: el episodio del anime dura 24 minutos y se ha puesto la
 * serie de imagen real, de una hora, porque se llama igual y tiene el mismo número de episodio). Se apunta para no
 * volver a elegirlo y se salta al siguiente enlace bueno. Lo elegido a mano no se toca.
 */
private fun PlayerScreenRuntime.comprobarDuracion() {
    val duracionMs = playbackSnapshot.durationMs
    if (duracionMs <= 0) return
    val url = activeSourceUrl
    if (url.isBlank() || url == enlaceDeDuracionComprobado) return
    if (url != autoSelectedSourceUrl) return
    val videoId = activeVideoId
    val esperado = Castellano.duracionEsperadaMin(videoId)
    // Aún no ha llegado lo de TMDB: se vuelve a mirar en la siguiente actualización.
    if (esperado == null) return
    enlaceDeDuracionComprobado = url
    if (!duracionNoCuadra(duracionMs, esperado)) return
    Castellano.descartar(videoId ?: return, activeStream, url)
    if (tryFallbackToNextSourceAfterError(message = null, aunqueYaHayaEmpezado = true)) {
        val minutos = duracionMs / 60_000
        NuvioToastController.show("Este enlace dura $minutos min y debería durar $esperado min. Probando el siguiente…")
    }
}
