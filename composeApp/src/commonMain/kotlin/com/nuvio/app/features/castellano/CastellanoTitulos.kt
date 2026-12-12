package com.nuvio.app.features.castellano

import app.balootv.cerebro.fuentes.TitulosTmdb
import com.nuvio.app.features.addons.httpGetText
import com.nuvio.app.features.tmdb.TmdbService
import com.nuvio.app.features.tmdb.TmdbSettingsRepository
import com.nuvio.app.features.tmdb.buildTmdbUrl
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Los títulos (España, México, inglés y original) y el año de lo que se busca, pedidos a TMDB con la misma clave que
 * usa el resto de la app. Sirven para que el motor del castellano descarte lo que es otra cosa: otra entrega de la
 * saga («Spider-Man 3» cuando se pide la de 2002), otro año, u otra serie con el mismo nombre (One Piece).
 * Se pide al empezar a buscar fuentes, venga de donde venga (la ficha, Seguir viendo o el inicio).
 */
internal object CastellanoTitulos {

    /** [duracionMin]: lo que dura la película, o un episodio de la serie; null si TMDB no lo sabe. */
    data class Datos(val titulos: TitulosTmdb, val anio: Int?, val duracionMin: Int? = null)

    private val json = Json { ignoreUnknownKeys = true }
    private val memoria = HashMap<String, Datos>()

    suspend fun buscar(videoId: String, serie: Boolean): Datos? {
        val tipo = if (serie) "tv" else "movie"
        // «tt0388629:1:5» → «tt0388629»; «tmdb:123» se queda tal cual.
        val base = if (videoId.startsWith("tt")) videoId.substringBefore(':') else videoId.split(':').take(2).joinToString(":")
        val clave = "$tipo|$base"
        memoria[clave]?.let { return it }
        return try {
            val id = TmdbService.ensureTmdbId(videoId, tipo) ?: return null
            val apiKey = TmdbSettingsRepository.effectiveApiKey().takeIf { it.isNotBlank() } ?: return null
            val url = buildTmdbUrl(
                endpoint = "$tipo/$id",
                apiKey = apiKey,
                query = mapOf("language" to "es-ES", "append_to_response" to "translations"),
            )
            val r = json.decodeFromString<Respuesta>(httpGetText(url))
            val traducciones = r.translations?.translations.orEmpty()
            fun en(idioma: String, pais: String?): String? = traducciones
                .firstOrNull { it.idioma == idioma && (pais == null || it.pais == pais) }
                ?.data?.let { it.title ?: it.name }
                ?.takeIf { it.isNotBlank() }
            val datos = Datos(
                titulos = TitulosTmdb(
                    es = (r.title ?: r.name)?.takeIf { it.isNotBlank() } ?: en("es", "ES"),
                    mx = en("es", "MX"),
                    original = (r.originalTitle ?: r.originalName)?.takeIf { it.isNotBlank() },
                    en = en("en", "US") ?: en("en", null),
                ),
                anio = (r.releaseDate ?: r.firstAirDate)?.take(4)?.toIntOrNull(),
                duracionMin = (r.runtime ?: r.episodeRunTime.filter { it > 0 }.minOrNull() ?: r.lastEpisodeToAir?.runtime)
                    ?.takeIf { it > 0 },
            )
            if (memoria.size > 300) memoria.clear()
            memoria[clave] = datos
            datos
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * Lo que dura un episodio concreto según TMDB, o null si TMDB no lo sabe (o numera las temporadas de otra forma).
     * Más fiable que la media de la serie: hay series con episodios de duraciones muy distintas.
     */
    suspend fun duracionEpisodio(videoId: String, temporada: Int, episodio: Int): Int? {
        val base = if (videoId.startsWith("tt")) videoId.substringBefore(':') else videoId.split(':').take(2).joinToString(":")
        val clave = "ep|$base|$temporada|$episodio"
        duraciones[clave]?.let { return it.takeIf { m -> m > 0 } }
        return try {
            val id = TmdbService.ensureTmdbId(videoId, "tv") ?: return null
            val apiKey = TmdbSettingsRepository.effectiveApiKey().takeIf { it.isNotBlank() } ?: return null
            val url = buildTmdbUrl(endpoint = "tv/$id/season/$temporada/episode/$episodio", apiKey = apiKey)
            val minutos = json.decodeFromString<Episodio>(httpGetText(url)).runtime?.takeIf { it > 0 }
            if (duraciones.size > 500) duraciones.clear()
            duraciones[clave] = minutos ?: 0
            minutos
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }

    private val duraciones = HashMap<String, Int>()

    @Serializable
    private data class Respuesta(
        val title: String? = null,
        val name: String? = null,
        @SerialName("original_title") val originalTitle: String? = null,
        @SerialName("original_name") val originalName: String? = null,
        @SerialName("release_date") val releaseDate: String? = null,
        @SerialName("first_air_date") val firstAirDate: String? = null,
        val runtime: Int? = null,
        @SerialName("episode_run_time") val episodeRunTime: List<Int> = emptyList(),
        @SerialName("last_episode_to_air") val lastEpisodeToAir: Episodio? = null,
        val translations: Traducciones? = null,
    )

    @Serializable
    private data class Episodio(val runtime: Int? = null)

    @Serializable
    private data class Traducciones(val translations: List<Traduccion> = emptyList())

    @Serializable
    private data class Traduccion(
        @SerialName("iso_639_1") val idioma: String? = null,
        @SerialName("iso_3166_1") val pais: String? = null,
        val data: DatosTraduccion? = null,
    )

    @Serializable
    private data class DatosTraduccion(val title: String? = null, val name: String? = null)
}
