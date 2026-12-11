package com.nuvio.app.features.castellano

import app.balootv.cerebro.addons.Enlace
import app.balootv.cerebro.fuentes.Candidato
import app.balootv.cerebro.fuentes.AudioAnime
import app.balootv.cerebro.fuentes.ClasificadorAnime
import app.balootv.cerebro.fuentes.Eleccion
import app.balootv.cerebro.fuentes.Idioma
import app.balootv.cerebro.fuentes.Peticion
import app.balootv.cerebro.fuentes.Preferencias
import app.balootv.cerebro.fuentes.Puntuado
import app.balootv.cerebro.fuentes.SelectorBalooTV
import app.balootv.cerebro.fuentes.TitulosTmdb
import app.balootv.cerebro.reproduccion.EleccionPistas
import app.balootv.cerebro.reproduccion.Pista
import com.nuvio.app.features.details.MetaDetailsRepository
import com.nuvio.app.features.player.PlayerSettingsRepository
import com.nuvio.app.features.streams.AddonStreamGroup
import com.nuvio.app.features.streams.StreamAutoPlayMode
import com.nuvio.app.features.streams.StreamBadge
import com.nuvio.app.features.streams.StreamItem

/**
 * La prioridad de ViewBox: castellano de España y, dentro, la máxima calidad. Es el motor de BalooTV
 * (`app.balootv.cerebro`) puesto sobre las fuentes de Nuvio.
 */
object Castellano {

    /** Lo que se está buscando: temporada, episodio, año y si es anime. Lo fija la pantalla de fuentes. */
    data class Contexto(val temporada: Int? = null, val episodio: Int? = null, val anio: Int? = null, val anime: Boolean = false)

    var contexto: Contexto = Contexto()
        private set

    private val ANIO = Regex("""(19|20)\d{2}""")
    private val JAPON = Regex("(?i)japan|japón|japon|\\bjp\\b|\\bja\\b")
    private val ANIMACION = Regex("(?i)anim")

    val activo: Boolean
        get() = PlayerSettingsRepository.uiState.value.streamAutoPlayMode == StreamAutoPlayMode.CASTELLANO

    /** El anime va en japonés con subtítulos, salvo que se pida en castellano. */
    var animeEnCastellano: Boolean = false

    fun preparar(videoId: String, season: Int?, episode: Int?) {
        val meta = MetaDetailsRepository.uiState.value.meta
        val propio = meta != null && (videoId.startsWith(meta.id) || (meta.imdbId != null && videoId.startsWith(meta.imdbId)))
        val anio = if (propio) meta?.releaseInfo?.let { ANIO.find(it)?.value?.toIntOrNull() } else null
        val anime = propio && meta != null && meta.genres.any { ANIMACION.containsMatchIn(it) || it.equals("Anime", true) } &&
            (JAPON.containsMatchIn(meta.country.orEmpty()) || JAPON.containsMatchIn(meta.language.orEmpty()))
        contexto = Contexto(season, episode, if (season == null) anio else null, anime && !animeEnCastellano)
    }

    private fun peticion() = Peticion(
        titulos = TitulosTmdb(),
        anio = contexto.anio,
        temporada = contexto.temporada,
        episodio = contexto.episodio,
        anime = contexto.anime,
    )

    private val preferencias = Preferencias()
    private val JAPONES_O_DUAL = setOf(AudioAnime.JAPONES, AudioAnime.DUAL)

    private fun texto(s: StreamItem): String = listOfNotNull(
        s.name, s.title, s.description, s.behaviorHints.filename, s.addonName,
    ).joinToString("\n")

    private fun candidato(s: StreamItem, listo: Boolean): Candidato {
        val enlace = Enlace(
            addon = s.addonName,
            name = s.name,
            title = s.title,
            description = s.description,
            url = s.playableDirectUrl ?: s.url,
            infoHash = s.infoHash,
            fileIdx = s.fileIdx,
            filename = s.behaviorHints.filename,
            videoSize = s.behaviorHints.videoSize,
            bingeGroup = s.behaviorHints.bingeGroup,
            enCache = listo,
        )
        return Candidato(texto(s), s.addonName, listo, s.behaviorHints.videoSize, s.infoHash, s.behaviorHints.bingeGroup, enlace)
    }

    /**
     * Para reproducir solo: las fuentes que el motor elegiría (castellano, del título pedido, 1080p o más), la mejor
     * primero. Vacío si no hay nada que valga: entonces se abre la lista para elegir a mano.
     */
    fun elegibles(streams: List<StreamItem>, grupo: String? = null): List<StreamItem> {
        if (streams.isEmpty()) return emptyList()
        val porCandidato = streams.associateBy { candidato(it, true) }
        val eleccion = runCatching { SelectorBalooTV.elegir(porCandidato.keys.toList(), peticion(), preferencias, grupo) }.getOrNull()
        if (eleccion !is Eleccion.Elegido) return emptyList()
        val buenos = eleccion.lista.filter { it.idioma != Idioma.DUDOSO && (it.calidad.alto ?: 0) >= (eleccion.mejor.calidad.alto ?: 0).coerceAtMost(preferencias.altoMinimo) }
        val orden = listOf(eleccion.mejor) + buenos.filter { it != eleccion.mejor }
        return orden.mapNotNull { porCandidato[it.candidato] }.distinct()
    }

    /** Todas, castellano primero y por calidad: para preparar enlaces en ese orden. */
    fun ordenar(streams: List<StreamItem>): List<StreamItem> =
        streams.map { s -> s to runCatching { puntuado(s) }.getOrNull() }
            .sortedWith(compareBy<Pair<StreamItem, Puntuado?>> { it.second?.let { p -> rango(p.idioma) } ?: 9 }.thenByDescending { it.second?.puntos ?: 0 })
            .map { it.first }

    private fun puntuado(s: StreamItem): Puntuado = SelectorBalooTV.puntuar(candidato(s, true), peticion(), preferencias)

    private fun rango(i: Idioma): Int = when (i) {
        Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE -> 0
        Idioma.JAPONES -> if (contexto.anime) 0 else 3
        Idioma.DUDOSO -> 1
        Idioma.SIN_ESPANOL -> 2
        Idioma.LATINO -> 4
    }

    private fun insignia(i: Idioma): StreamBadge? = when (i) {
        Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE -> StreamBadge("Castellano", tagColor = "#C8762E", textColor = "#FFFFFF")
        Idioma.LATINO -> StreamBadge("Latino", tagColor = "#3A3A40", textColor = "#D0D0D0")
        Idioma.DUDOSO -> StreamBadge("¿Castellano?", tagColor = "#3A3A40", textColor = "#D0D0D0")
        Idioma.JAPONES -> StreamBadge("Japonés", tagColor = "#3A3A40", textColor = "#D0D0D0")
        Idioma.SIN_ESPANOL -> null
    }

    /** La lista de fuentes: castellano primero y, dentro, por calidad, con la insignia del idioma. */
    fun presentar(groups: List<AddonStreamGroup>): List<AddonStreamGroup> {
        if (!activo) return groups
        return groups.map { g ->
            val puntuados = g.streams.map { s ->
                val p = runCatching { puntuado(s) }.getOrNull()
                val idioma = when {
                    p == null -> Idioma.SIN_ESPANOL
                    contexto.anime && ClasificadorAnime.audio(p.candidato) in JAPONES_O_DUAL -> Idioma.JAPONES
                    else -> p.idioma
                }
                Triple(s, idioma, p?.puntos ?: 0)
            }
            val ordenados = puntuados.sortedWith(compareBy<Triple<StreamItem, Idioma, Int>> { rango(it.second) }.thenByDescending { it.third })
            g.copy(streams = ordenados.map { (s, idioma, _) ->
                val b = insignia(idioma)
                if (b == null || s.badges.any { it.name == b.name }) s else s.copy(badges = listOf(b) + s.badges)
            })
        }
    }

    /** La pista de audio que toca: castellano de España (o japonés en anime). [pistas]: (índice, nombre, idioma). */
    fun indicePistaAudio(pistas: List<Triple<Int, String, String?>>): Int? {
        val lista = pistas.map { (i, nombre, idioma) -> Pista(grupo = 0, indice = i, idioma = idioma, nombre = nombre) }
        return runCatching { EleccionPistas.alEmpezar(lista, null, contexto.anime).pista?.indice }.getOrNull()
    }
}
