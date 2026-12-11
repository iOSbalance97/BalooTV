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
import com.nuvio.app.features.streams.SmartInstant
import com.nuvio.app.features.streams.SmartStreamQuality

/**
 * La prioridad de ViewBox: castellano de España y, dentro, la máxima calidad. Es el motor de BalooTV
 * (`app.balootv.cerebro`) puesto sobre las fuentes de Nuvio.
 */
object Castellano {

    /** Lo que se está buscando: temporada, episodio, año y si es anime. Lo fija la pantalla de fuentes. */
    data class Contexto(val temporada: Int? = null, val episodio: Int? = null, val anio: Int? = null, val anime: Boolean = false)

    var contexto: Contexto = Contexto()
        private set

    /** El vídeo que se está buscando, para que el aviso de «versión mejor» no salga en otro. */
    var videoId: String? = null
        private set

    private val ANIO = Regex("""(19|20)\d{2}""")
    private val JAPON = Regex("(?i)japan|japón|japon|\\bjp\\b|\\bja\\b")
    private val ANIMACION = Regex("(?i)anim")

    val activo: Boolean
        get() = PlayerSettingsRepository.uiState.value.streamAutoPlayMode == StreamAutoPlayMode.CASTELLANO

    /**
     * Anime: primero castellano, como todo lo demás; si no hay castellano que valga, japonés con subtítulos.
     */

    fun preparar(videoId: String, season: Int?, episode: Int?) {
        val meta = MetaDetailsRepository.uiState.value.meta
        val propio = meta != null && (videoId.startsWith(meta.id) || (meta.imdbId != null && videoId.startsWith(meta.imdbId)))
        val anio = if (propio) meta?.releaseInfo?.let { ANIO.find(it)?.value?.toIntOrNull() } else null
        val anime = propio && meta != null && meta.genres.any { ANIMACION.containsMatchIn(it) || it.equals("Anime", true) } &&
            (JAPON.containsMatchIn(meta.country.orEmpty()) || JAPON.containsMatchIn(meta.language.orEmpty()))
        contexto = Contexto(season, episode, if (season == null) anio else null, anime)
        // Otro vídeo: lo que se preparaba para el anterior ya no sirve (el mismo, al recargar fuentes, sigue).
        if (videoId != this.videoId) CastellanoMejora.descartar()
        this.videoId = videoId
        ultimaMejora = null
    }

    private fun peticion(anime: Boolean = false) = Peticion(
        titulos = TitulosTmdb(),
        anio = contexto.anio,
        temporada = contexto.temporada,
        episodio = contexto.episodio,
        anime = anime,
    )

    private val CASTELLANO = setOf(Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE)

    /** Ya listo para ver (⚡) o sin saber; no lo está si hay que descargarlo (⏳). */
    private fun listo(s: StreamItem): Boolean =
        runCatching { SmartStreamQuality.cached(s).instant != SmartInstant.NO }.getOrDefault(true)

    /** Castellano primero; en anime, si no hay castellano que valga, la elección en japonés. */
    private fun elegir(candidatos: List<Candidato>, grupo: String?): Eleccion? {
        val enCastellano = runCatching { SelectorBalooTV.elegir(candidatos, peticion(anime = false), preferencias, grupo) }.getOrNull()
        if (!contexto.anime) return enCastellano
        if (enCastellano is Eleccion.Elegido && enCastellano.mejor.idioma in CASTELLANO) return enCastellano
        return runCatching { SelectorBalooTV.elegir(candidatos, peticion(anime = true), preferencias, grupo) }.getOrNull()
            ?.takeIf { it is Eleccion.Elegido }
            ?: enCastellano
    }

    /** La elegida y la mejor que hay que descargar, de la última vez que se eligió. */
    private var ultimaMejora: Pair<StreamItem, StreamItem>? = null
    private var ultimaEtiqueta: String = ""

    /**
     * Si lo elegido (listo) es peor que otro enlace del mismo idioma que hay que descargar, manda ese a preparar
     * en segundo plano. Se llama cuando la reproducción automática ya ha elegido [elegido].
     */
    fun prepararMejora(elegido: StreamItem) {
        val (de, mejor) = ultimaMejora ?: return
        if (de != elegido) return
        CastellanoMejora.empezar(videoId, mejor, ultimaEtiqueta)
    }

    private fun etiqueta(alto: Int?): String = when {
        alto == null -> "mejor"
        alto >= 2160 -> "4K"
        else -> "${alto}p"
    }

    private fun buscarMejora(e: Eleccion.Elegido, por: Map<Candidato, StreamItem>): Puntuado? {
        val elegido = e.mejor
        val alto = elegido.calidad.alto ?: 0
        val idiomas = if (elegido.idioma in CASTELLANO) CASTELLANO else setOf(elegido.idioma)
        return e.lista
            .filter { !it.candidato.enCache && it.idioma in idiomas && por[it.candidato] != null }
            .filter { x -> (x.calidad.alto ?: 0) > alto || ((x.calidad.alto ?: 0) == alto && x.puntos >= elegido.puntos + 40) }
            .maxWithOrNull(compareBy<Puntuado>({ it.calidad.alto ?: 0 }, { it.puntos }))
    }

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
        val porCandidato = streams.associateBy { candidato(it, listo(it)) }
        val eleccion = elegir(porCandidato.keys.toList(), grupo)
        if (eleccion !is Eleccion.Elegido) {
            ultimaMejora = null
            return emptyList()
        }
        val buenos = eleccion.lista.filter { it.idioma != Idioma.DUDOSO && (it.calidad.alto ?: 0) >= (eleccion.mejor.calidad.alto ?: 0).coerceAtMost(preferencias.altoMinimo) }
        val orden = listOf(eleccion.mejor) + buenos.filter { it != eleccion.mejor }
        val elegido = porCandidato[eleccion.mejor.candidato]
        val mejora = buscarMejora(eleccion, porCandidato)
        ultimaMejora = if (elegido != null && mejora != null) elegido to porCandidato.getValue(mejora.candidato) else null
        ultimaEtiqueta = etiqueta(mejora?.calidad?.alto)
        return orden.mapNotNull { porCandidato[it.candidato] }.distinct()
    }

    /** Todas, castellano primero y por calidad: para preparar enlaces en ese orden. */
    fun ordenar(streams: List<StreamItem>): List<StreamItem> =
        streams.map { s -> s to runCatching { puntuado(s) }.getOrNull() }
            .sortedWith(compareBy<Pair<StreamItem, Puntuado?>> { it.second?.let { p -> rango(p.idioma) } ?: 9 }.thenByDescending { it.second?.puntos ?: 0 })
            .map { it.first }

    private fun puntuado(s: StreamItem): Puntuado = SelectorBalooTV.puntuar(candidato(s, listo(s)), peticion(), preferencias)

    private fun rango(i: Idioma): Int = when (i) {
        Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE -> 0
        Idioma.JAPONES -> if (contexto.anime) 1 else 3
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
                    contexto.anime && p.idioma !in CASTELLANO && ClasificadorAnime.audio(p.candidato) in JAPONES_O_DUAL -> Idioma.JAPONES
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

    /** La pista de audio que toca: castellano de España (o japonés en anime si no hay castellano). [pistas]: (índice, nombre, idioma). */
    fun indicePistaAudio(pistas: List<Triple<Int, String, String?>>): Int? {
        val lista = pistas.map { (i, nombre, idioma) -> Pista(grupo = 0, indice = i, idioma = idioma, nombre = nombre) }
        // Castellano si lo hay (también en anime); si no, en anime, el japonés.
        val castellano = runCatching { EleccionPistas.alEmpezar(lista, null, anime = false) }.getOrNull()
        if (castellano?.castellano == true) return castellano.pista?.indice
        if (!contexto.anime) return castellano?.pista?.indice
        return runCatching { EleccionPistas.alEmpezar(lista, null, anime = true).pista?.indice }.getOrNull()
    }
}
