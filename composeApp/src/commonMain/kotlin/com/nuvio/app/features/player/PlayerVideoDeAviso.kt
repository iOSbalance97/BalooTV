package com.nuvio.app.features.player

import com.nuvio.app.core.ui.NuvioToastController
import com.nuvio.app.features.castellano.Castellano
import com.nuvio.app.features.watching.domain.isShortPlaceholderDuration

/** El último enlace ya comprobado, para mirar cada uno una sola vez. */
private var enlaceDeAvisoComprobado: String? = null

/**
 * ViewBox: algunas fuentes (AnimeSub+, Torrentio con clave…) no fallan cuando un enlace no está disponible en tu
 * servicio, sino que mandan un vídeo corto con el aviso. El reproductor lo toma por bueno y no salta. Si el vídeo dura
 * menos de dos minutos, lo eligió la reproducción automática y lo que se pidió dura más, se salta al siguiente
 * enlace bueno, de cualquier fuente, igual que si hubiera fallado. Lo elegido a mano no se toca.
 */
internal fun PlayerScreenRuntime.comprobarVideoDeAviso() {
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
