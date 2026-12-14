package com.nuvio.app.features.castellano

import app.balootv.cerebro.fuentes.Preferencias
import com.nuvio.app.core.storage.AppFileCache
import com.nuvio.app.isIos
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Cuánto puede pesar lo que el motor del castellano elige solo. */
enum class NivelCalidad(val titulo: String, val descripcion: String) {
    MAXIMA("Máxima", "Siempre la mejor calidad, aunque el archivo pese mucho. Para el iPhone o una tele potente."),
    EQUILIBRADA("Equilibrada", "Muy buena calidad sin los archivos más pesados. Para teles o redes normales."),
    LIGERA("Ligera", "Hasta 1080p y archivos ligeros. Para aparatos flojos o conexiones lentas."),
}

/**
 * ViewBox: el tope de calidad del motor del castellano. Por defecto, máxima en el iPhone y equilibrada en el resto
 * (teles), y cada uno puede cambiarlo en Ajustes. Se guarda en este aparato.
 */
object CastellanoCalidad {

    private const val ARCHIVO = "viewbox/nivel_calidad.txt"

    private val _nivel = MutableStateFlow(cargar())
    val nivel: StateFlow<NivelCalidad> = _nivel.asStateFlow()

    /** En un móvil Android, lo que recomienda [ViewBoxAparato]; si no, máxima en el iPhone y equilibrada en las teles. */
    fun predeterminado(): NivelCalidad =
        ViewBoxAparato.recomendacion?.nivel ?: if (isIos) NivelCalidad.MAXIMA else NivelCalidad.EQUILIBRADA

    fun cambiar(nuevo: NivelCalidad) {
        _nivel.value = nuevo
        runCatching { AppFileCache.write(ARCHIVO, nuevo.name) }
    }

    /** Las preferencias del motor para el nivel elegido. */
    fun preferencias(): Preferencias {
        val base = when (_nivel.value) {
            NivelCalidad.MAXIMA -> PREF_MAXIMA
            NivelCalidad.EQUILIBRADA -> PREF_EQUILIBRADA
            NivelCalidad.LIGERA -> PREF_LIGERA
        }
        // En un móvil Android, además, lo que de verdad decodifica por hardware.
        val aparato = ViewBoxAparato.recomendacion ?: return base
        return base.copy(
            altoMaximo = minOf(base.altoMaximo, aparato.altoMaximo),
            dolbyVision = base.dolbyVision && aparato.dolbyVision,
            hevc = base.hevc && aparato.hevc,
        )
    }

    private val PREF_MAXIMA = Preferencias(mbpsMaximo = 1000.0)
    private val PREF_EQUILIBRADA = Preferencias(mbpsMaximo = 40.0)
    private val PREF_LIGERA = Preferencias(altoMaximo = 1080, mbpsMaximo = 15.0, dolbyVision = false)

    private fun cargar(): NivelCalidad =
        runCatching { AppFileCache.read(ARCHIVO)?.trim() }.getOrNull()
            ?.let { guardado -> NivelCalidad.entries.firstOrNull { it.name == guardado } }
            ?: predeterminado()
}
