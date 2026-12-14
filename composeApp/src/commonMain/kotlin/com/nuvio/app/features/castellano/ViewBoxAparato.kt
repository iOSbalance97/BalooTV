package com.nuvio.app.features.castellano

import com.nuvio.app.core.storage.AppFileCache
import com.nuvio.app.features.player.PlayerSettingsRepository

/** Lo que ViewBox ha visto en este móvil y lo que recomienda para él. */
data class RecomendacionAparato(
    /** «Gama alta», «Gama media» o «Gama baja». */
    val gama: String,
    val nivel: NivelCalidad,
    /** Tope del escalador de anime: 0 desactivado, 1 rápido, 3 cualquiera. */
    val escaladorMaximo: Int,
    /** Lo que decodifica por hardware: el motor no elige solo lo que el móvil no aguanta si hay otra opción. */
    val altoMaximo: Int,
    val hevc: Boolean,
    val dolbyVision: Boolean,
    /** Qué se ha detectado, en una frase. */
    val detalle: String,
)

/** En Android mira el móvil; en el iPhone y en el ordenador no hace falta y devuelve null. */
internal expect fun detectarAparato(): RecomendacionAparato?

/**
 * ViewBox: recomienda una configuración según el móvil (memoria, procesador y qué vídeo decodifica por hardware).
 * La primera vez la aplica sola; luego, solo si se pulsa «Recomendar para este móvil». No viaja en el código de
 * configuración: cada aparato se queda con la suya.
 */
object ViewBoxAparato {

    private const val HECHA = "viewbox/recomendacion_aplicada.txt"

    val recomendacion: RecomendacionAparato? by lazy { runCatching { detectarAparato() }.getOrNull() }

    /** Aplica la calidad y limita el escalador de anime a lo que aguanta el móvil. */
    fun aplicar(): RecomendacionAparato? {
        val r = recomendacion ?: return null
        CastellanoCalidad.cambiar(r.nivel)
        runCatching {
            PlayerSettingsRepository.ensureLoaded()
            val actual = PlayerSettingsRepository.uiState.value.animePresetIndex
            if (actual > r.escaladorMaximo) PlayerSettingsRepository.setAnimePresetIndex(r.escaladorMaximo)
        }
        runCatching { AppFileCache.write(HECHA, r.nivel.name) }
        return r
    }

    /** Solo la primera vez que se abre la app en este móvil. */
    fun aplicarLaPrimeraVez() {
        if (recomendacion == null) return
        val yaHecha = runCatching { AppFileCache.read(HECHA) }.getOrNull() != null
        if (!yaHecha) aplicar()
    }

    fun describir(r: RecomendacionAparato): String =
        "${r.gama}: ${r.detalle}. Calidad «${r.nivel.titulo}» y escalador de anime " +
            when (r.escaladorMaximo) {
                0 -> "desactivado."
                1 -> "en modo rápido."
                else -> "permitido."
            }
}

/** La opción «Recomendar para este móvil» del diálogo de calidad (solo en Android). */
@androidx.compose.runtime.Composable
internal fun DialogoRecomendar(onAplicada: () -> Unit) {
    val r = ViewBoxAparato.recomendacion ?: return
    com.nuvio.app.core.ui.DialogOption(
        text = "Recomendar para este móvil",
        description = "${r.gama}: ${r.nivel.titulo}. También ajusta el escalador de anime.",
        selected = false,
        role = androidx.compose.ui.semantics.Role.Button,
        onClick = {
            ViewBoxAparato.aplicar()
            onAplicada()
        },
    )
}
