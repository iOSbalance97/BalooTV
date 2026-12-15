package com.viewbox.home

import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri

/** Un elemento de «Seguir viendo» que comparte ViewBox TV. */
data class Continuar(
    val titulo: String,
    val detalle: String,
    val imagen: String?,
    /** De 0 a 1, o null si es el siguiente episodio sin empezar. */
    val progreso: Float?,
    val enlace: String
)

object SeguirViendo {
    private val URI: Uri = Uri.parse("content://$PAQUETE_VIEWBOX.seguirviendo/elementos")

    /** Lee la lista de ViewBox. Si ViewBox no está, no se ha actualizado o no deja leer, la lista sale vacía. */
    fun cargar(context: Context): List<Continuar> = runCatching {
        context.contentResolver.query(URI, null, null, null, null)?.use { c ->
            buildList {
                while (c.moveToNext()) leer(c)?.let { add(it) }
            }
        }.orEmpty()
    }.getOrDefault(emptyList())

    private fun leer(c: Cursor): Continuar? {
        fun texto(col: String) = c.getColumnIndex(col).takeIf { it >= 0 && !c.isNull(it) }?.let { c.getString(it) }
        fun numero(col: String) = c.getColumnIndex(col).takeIf { it >= 0 && !c.isNull(it) }?.let { c.getLong(it) }

        val titulo = texto("titulo") ?: return null
        val enlace = texto("enlace") ?: return null
        val temporada = numero("temporada")
        val episodio = numero("episodio")
        val posicion = numero("posicion") ?: 0L
        val duracion = numero("duracion") ?: 0L

        val progreso = if (posicion > 0 && duracion > 0) (posicion.toFloat() / duracion).coerceIn(0f, 1f) else null
        val capitulo = if (temporada != null && episodio != null) "T$temporada · E$episodio" else null
        // ViewBox pone una duración ficticia de 100 000 ms cuando solo sabe el porcentaje (viene de Trakt).
        val minutos = if (progreso != null && duracion != 100_000L) ((duracion - posicion) / 60_000L).coerceAtLeast(1) else null
        val resto = when {
            progreso == null -> null
            minutos != null -> "quedan $minutos min"
            else -> "visto el ${(progreso * 100).toInt()} %"
        }
        val detalle = when {
            progreso == null && capitulo != null -> "Siguiente: $capitulo"
            progreso == null -> "Empezar"
            capitulo != null -> "$capitulo · $resto"
            else -> resto!!.replaceFirstChar { it.uppercase() }
        }
        return Continuar(titulo, detalle, texto("imagen"), progreso, enlace)
    }

    /** Abre ViewBox justo en ese episodio o película. Solo acepta enlaces que lleven a ViewBox. */
    fun reanudar(context: Context, item: Continuar) {
        val intent = runCatching { Intent.parseUri(item.enlace, Intent.URI_INTENT_SCHEME) }.getOrNull() ?: return
        val destino = intent.component?.packageName ?: intent.`package`
        if (destino != PAQUETE_VIEWBOX) return
        intent.selector = null
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }.onFailure { Apps.abrir(context, PAQUETE_VIEWBOX) }
    }
}
