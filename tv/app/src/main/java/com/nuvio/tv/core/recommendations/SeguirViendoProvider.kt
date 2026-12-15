package com.nuvio.tv.core.recommendations

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Binder
import androidx.tvprovider.media.tv.TvContractCompat

/**
 * Comparte el «Seguir viendo» de ViewBox con ViewBox Home (el launcher propio del TV Box).
 *
 * Devuelve lo mismo que ViewBox ya publica en el sistema para la fila «Seguir viendo» de Android TV
 * (ver [TvRecommendationManager]): título, episodio, imagen, progreso y el enlace que abre ViewBox justo ahí.
 * Solo pueden leerlo las apps firmadas con la misma firma (permiso com.viewbox.permiso.SEGUIR_VIENDO).
 */
class SeguirViendoProvider : ContentProvider() {

    private class Fila(
        val titulo: String,
        val tituloEpisodio: String?,
        val temporada: Long?,
        val episodio: Long?,
        val imagen: String?,
        val posicion: Long,
        val duracion: Long,
        val enlace: String,
        val ultimaVez: Long
    )

    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor {
        val salida = MatrixCursor(COLUMNAS)
        val context = context ?: return salida
        val filas = mutableListOf<Fila>()
        // Se lee la fila del sistema como ViewBox, no como la app que pregunta: si no, el sistema solo
        // devolvería las filas de esa otra app.
        val identidad = Binder.clearCallingIdentity()
        try {
            context.contentResolver.query(
                TvContractCompat.WatchNextPrograms.CONTENT_URI, null, null, null, null
            )?.use { c ->
                fun texto(col: String) = c.getColumnIndex(col).takeIf { it >= 0 && !c.isNull(it) }?.let { c.getString(it) }
                fun numero(col: String) = c.getColumnIndex(col).takeIf { it >= 0 && !c.isNull(it) }?.let { c.getLong(it) }
                while (c.moveToNext()) {
                    // Lo que se ha quitado a mano de la fila del sistema tampoco sale aquí.
                    if (numero(TvContractCompat.WatchNextPrograms.COLUMN_BROWSABLE) == 0L) continue
                    val titulo = texto(TvContractCompat.WatchNextPrograms.COLUMN_TITLE) ?: continue
                    val enlace = texto(TvContractCompat.WatchNextPrograms.COLUMN_INTENT_URI) ?: continue
                    filas += Fila(
                        titulo = titulo,
                        tituloEpisodio = texto(TvContractCompat.WatchNextPrograms.COLUMN_EPISODE_TITLE),
                        temporada = texto(TvContractCompat.WatchNextPrograms.COLUMN_SEASON_DISPLAY_NUMBER)?.toLongOrNull(),
                        episodio = texto(TvContractCompat.WatchNextPrograms.COLUMN_EPISODE_DISPLAY_NUMBER)?.toLongOrNull(),
                        imagen = texto(TvContractCompat.WatchNextPrograms.COLUMN_POSTER_ART_URI),
                        posicion = numero(TvContractCompat.WatchNextPrograms.COLUMN_LAST_PLAYBACK_POSITION_MILLIS) ?: 0L,
                        duracion = numero(TvContractCompat.WatchNextPrograms.COLUMN_DURATION_MILLIS) ?: 0L,
                        enlace = enlace,
                        ultimaVez = numero(TvContractCompat.WatchNextPrograms.COLUMN_LAST_ENGAGEMENT_TIME_UTC_MILLIS) ?: 0L
                    )
                }
            }
        } catch (_: Exception) {
            // Sin acceso a la fila del sistema: se devuelve la lista vacía.
        } finally {
            Binder.restoreCallingIdentity(identidad)
        }

        filas.sortedByDescending { it.ultimaVez }.take(MAXIMO).forEach { f ->
            salida.addRow(
                arrayOf<Any?>(
                    f.titulo, f.tituloEpisodio, f.temporada, f.episodio, f.imagen,
                    f.posicion, f.duracion, f.enlace, f.ultimaVez
                )
            )
        }
        return salida
    }

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0

    private companion object {
        const val MAXIMO = 15
        val COLUMNAS = arrayOf(
            "titulo", "titulo_episodio", "temporada", "episodio", "imagen",
            "posicion", "duracion", "enlace", "ultima_vez"
        )
    }
}
