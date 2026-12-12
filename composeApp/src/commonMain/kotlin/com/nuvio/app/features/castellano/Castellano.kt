package com.nuvio.app.features.castellano

import com.nuvio.app.features.player.playerSourceIdentityKey
import app.balootv.cerebro.addons.Enlace
import app.balootv.cerebro.fuentes.Candidato
import app.balootv.cerebro.fuentes.ClasificadorCalidad
import app.balootv.cerebro.fuentes.Tipo
import app.balootv.cerebro.fuentes.Confirmacion
import app.balootv.cerebro.fuentes.ValidadorTitulo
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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * La prioridad de ViewBox: castellano de España y, dentro, la máxima calidad. Es el motor de BalooTV
 * (`app.balootv.cerebro`) puesto sobre las fuentes de Nuvio.
 */
object Castellano {

    /** Lo que se está buscando: temporada, episodio, año y si es anime. Lo fija la pantalla de fuentes. */
    data class Contexto(
        val temporada: Int? = null,
        val episodio: Int? = null,
        val anio: Int? = null,
        val anime: Boolean = false,
        /** Año en que empezó la serie (solo series): para no confundirla con otra del mismo nombre. */
        val anioSerie: Int? = null,
        /** Títulos de TMDB (España, México, original, inglés): para descartar otras entregas y homónimos. */
        val titulos: TitulosTmdb = TitulosTmdb(),
        /** Lo que dura la película o un episodio (TMDB): para el tope de peso y para ver si el tamaño cuadra. */
        val duracionMin: Int? = null,
    )

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    /** Lo que debería durar lo que se reproduce (TMDB), o null si no se sabe. */
    fun duracionEsperadaMin(): Int? = contexto.duracionMin

    /** Lo que debería durar [videoId] (TMDB), o null si no se sabe o el motor está preparando otro vídeo. */
    fun duracionEsperadaMin(videoId: String?): Int? = contexto.duracionMin.takeIf { videoId != null && videoId == this.videoId }

    /**
     * Enlaces que, al reproducirse, duraban lo que no era (otra serie u otra cosa con el mismo nombre), por vídeo: no se
     * vuelven a elegir y salen al final de la lista con «Otra serie». Solo mientras la app está abierta.
     */
    private val descartados = HashMap<String, MutableSet<String>>()

    private fun huellas(s: StreamItem): List<String> = buildList {
        s.playerSourceIdentityKey()?.let { add(it) }
        s.url?.takeIf { it.isNotBlank() }?.let { add("url:$it") }
        s.playableDirectUrl?.takeIf { it.isNotBlank() }?.let { add("url:$it") }
        if (!s.title.isNullOrBlank() || !s.description.isNullOrBlank()) {
            add("texto:" + listOf(s.addonName, s.name, s.title, s.description).joinToString("|"))
        }
    }

    /** Apunta que [stream] (reproducido en [url]) no es lo que se pidió en [videoId]. */
    fun descartar(videoId: String, stream: StreamItem?, url: String) {
        val apuntados = descartados.getOrPut(videoId) { mutableSetOf() }
        stream?.let { apuntados += huellas(it) }
        if (url.isNotBlank()) apuntados += "url:$url"
    }

    private fun descartado(s: StreamItem): Boolean {
        val apuntados = descartados[videoId ?: return false] ?: return false
        return huellas(s).any { it in apuntados }
    }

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
        // El mismo vídeo otra vez (el reproductor buscando el siguiente enlace): se conserva lo que ya se sabe.
        if (videoId == this.videoId && season == contexto.temporada && episode == contexto.episodio) return
        val meta = MetaDetailsRepository.uiState.value.meta
        val propio = meta != null && (videoId.startsWith(meta.id) || (meta.imdbId != null && videoId.startsWith(meta.imdbId)))
        val anio = if (propio) meta?.releaseInfo?.let { ANIO.find(it)?.value?.toIntOrNull() } else null
        val anime = propio && meta != null && meta.genres.any { ANIMACION.containsMatchIn(it) || it.equals("Anime", true) } &&
            (JAPON.containsMatchIn(meta.country.orEmpty()) || JAPON.containsMatchIn(meta.language.orEmpty()))
        val anterior = contexto
        contexto = Contexto(season, episode, if (season == null) anio else null, anime, if (season != null) anio else null)
        // Otro episodio de la misma serie (el siguiente, desde el reproductor): los títulos y el año de la serie siguen
        // valiendo mientras llega lo de TMDB, por si hay que elegir enseguida.
        val mismaSerie = season != null && this.videoId != null && anterior.temporada != null &&
            serieDe(videoId) == serieDe(this.videoId!!)
        if (mismaSerie) {
            contexto = contexto.copy(
                titulos = anterior.titulos,
                anioSerie = contexto.anioSerie ?: anterior.anioSerie,
                anime = contexto.anime || anterior.anime,
            )
        }
        // Otro vídeo: lo que se preparaba para el anterior ya no sirve (el mismo, al recargar fuentes, sigue).
        if (videoId != this.videoId) CastellanoMejora.descartar()
        this.videoId = videoId
        ultimaMejora = null
        // Títulos y año de TMDB, también si se abre desde Seguir viendo o el inicio (sin la ficha cargada). Tarda menos
        // que las fuentes en responder; si aún no han llegado, el motor sigue con lo que hay.
        val serie = season != null
        scope.launch {
            val datos = CastellanoTitulos.buscar(videoId, serie) ?: return@launch
            if (this@Castellano.videoId != videoId) return@launch
            contexto = contexto.copy(
                titulos = datos.titulos,
                anio = if (serie) null else (datos.anio ?: contexto.anio),
                anioSerie = if (serie) (datos.anio ?: contexto.anioSerie) else null,
                duracionMin = datos.duracionMin,
            )
            // La duración de este episodio en concreto, mejor que la media de la serie.
            if (season != null && episode != null) {
                val delEpisodio = CastellanoTitulos.duracionEpisodio(videoId, season, episode) ?: return@launch
                if (this@Castellano.videoId != videoId) return@launch
                contexto = contexto.copy(duracionMin = delEpisodio)
            }
        }
    }

    /** «tt0388629:1:5» → «tt0388629»; «kitsu:12:5» → «kitsu:12». */
    private fun serieDe(videoId: String): String =
        if (videoId.startsWith("tt")) videoId.substringBefore(':') else videoId.split(':').take(2).joinToString(":")

    private fun peticion(anime: Boolean = false) = Peticion(
        titulos = contexto.titulos,
        anio = contexto.anio,
        temporada = contexto.temporada,
        episodio = contexto.episodio,
        duracionMin = contexto.duracionMin,
        anime = anime,
    )

    private val CASTELLANO = setOf(Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE)

    /** «One.Piece.2023.S01E01», «One Piece (2023) - S02E05»: el año justo antes del episodio. */
    private val ANIO_ANTES_DEL_EPISODIO = Regex(
        """(?<![0-9])((?:19|20)[0-9]{2})(?![0-9p])\)?[\s._\-\]]*S[0-9]{1,2}(?:E[0-9]{1,4}|\b)""",
        RegexOption.IGNORE_CASE,
    )

    /** «Specials/[Erai-raws] Barto no Himitsu no Heya! - 01.mkv»: dentro del paquete, una carpeta de especiales o extras. */
    private val CARPETA_DE_EXTRAS = Regex("""(?:^|[/\\])(?:specials?|extras?|featurettes?|bonus|sp|ova|ovas|ncop|nced|especiales)[/\\]""", RegexOption.IGNORE_CASE)

    /** Series: el archivo que se reproduciría es un especial o un extra del paquete, no un episodio de la temporada. */
    private fun esUnEspecial(s: StreamItem): Boolean {
        val temporada = contexto.temporada ?: return false
        if (temporada == 0) return false
        val nombre = archivo(s) ?: return false
        return CARPETA_DE_EXTRAS.containsMatchIn(nombre)
    }

    private val EXTENSION_VIDEO = Regex("""\.(mkv|mp4|avi|m2ts|ts|mov|webm)\b""", RegexOption.IGNORE_CASE)

    /** El nombre del archivo que se reproduce de verdad (en un pack, el de dentro), si se sabe. */
    private fun archivo(s: StreamItem): String? =
        s.behaviorHints.filename?.takeIf { it.isNotBlank() }
            ?: listOfNotNull(s.title, s.description).flatMap { it.lines() }.map { it.trim() }
                .firstOrNull { EXTENSION_VIDEO.containsMatchIn(it) }

    /**
     * El pack nombra lo pedido, pero el archivo es otra cosa: «Spider-Man Trilogía 2002-2007» con el archivo
     * «Spider-Man.3.2007.mkv» cuando se pide la de 2002.
     */
    private fun archivoDeOtroTitulo(s: StreamItem): Boolean {
        val nombre = archivo(s) ?: return false
        val soloArchivo = Candidato(nombre, s.addonName, true, null, null, null, null)
        return runCatching { ValidadorTitulo.comprobar(soloArchivo, peticion()) == Confirmacion.DESCARTADO }.getOrDefault(false)
    }

    private val EPISODIO_SUELTO = Regex("""\bS[0-9]{1,2}\s?E[0-9]{1,4}\b|\b[0-9]{1,2}x[0-9]{2,3}\b|\bcap\.?\s?[0-9]{3,4}\b""", RegexOption.IGNORE_CASE)

    /** Megabits por segundo normales para cada tipo de copia y resolución (lo habitual, no el máximo). */
    private fun mbpsHabitual(alto: Int?, tipo: Tipo): Double {
        val a = alto ?: 1080
        return when (tipo) {
            Tipo.REMUX -> if (a >= 2160) 70.0 else if (a >= 1080) 32.0 else 20.0
            Tipo.BLURAY -> if (a >= 2160) 45.0 else if (a >= 1080) 14.0 else 7.0
            Tipo.WEBDL -> if (a >= 2160) 22.0 else if (a >= 1080) 8.0 else 4.0
            Tipo.HDTV -> if (a >= 1080) 6.0 else if (a >= 720) 4.0 else 3.0
            Tipo.RIP, Tipo.MICRO -> if (a >= 2160) 15.0 else if (a >= 1080) 5.0 else 2.5
            Tipo.DESCONOCIDO -> if (a >= 2160) 40.0 else if (a >= 1080) 12.0 else 6.0
        }
    }

    /**
     * Series: el archivo pesa lo que pesaría un episodio de más del doble de lo que dura este. Es otra serie con el
     * mismo nombre y los mismos números de episodio: «One Piece [HDTV 1080p][Cap.101]» de 2,8 GB (la de imagen real,
     * de una hora) cuando el episodio del anime dura 24 minutos.
     */
    private fun tamanoNoCuadra(s: StreamItem): Boolean {
        if (contexto.temporada == null) return false
        val minutos = contexto.duracionMin?.takeIf { it > 0 } ?: return false
        val calidad = runCatching { ClasificadorCalidad.clasificar(candidato(s, true)) }.getOrNull() ?: return false
        // El tamaño exacto del archivo o, si no, el del texto solo cuando nombra un episodio suelto (en un paquete de
        // temporada el texto puede dar el tamaño de todo el paquete).
        val bytes = s.behaviorHints.videoSize?.takeIf { it > 0 }
            ?: calidad.bytes?.takeIf { EPISODIO_SUELTO.containsMatchIn(texto(s)) }
            ?: return false
        val minutosQueDaria = bytes * 8.0 / (mbpsHabitual(calidad.alto, calidad.tipo) * 1e6) / 60.0
        return minutosQueDaria > minutos * 2.2
    }

    /**
     * Otra serie con el mismo nombre (el anime de One Piece de 1999 y la de imagen real de 2023): el enlace lleva un año
     * delante del episodio que no es el de la serie (con un año de margen).
     */
    private fun deOtraSerie(s: StreamItem): Boolean {
        if (descartado(s) || archivoDeOtroTitulo(s) || tamanoNoCuadra(s) || esUnEspecial(s)) return true
        val anio = contexto.anioSerie ?: return false
        return ANIO_ANTES_DEL_EPISODIO.findAll(texto(s)).any { m ->
            val otro = m.groupValues[1].toIntOrNull() ?: return@any false
            kotlin.math.abs(otro - anio) > 1
        }
    }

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

    private val preferencias: Preferencias get() = CastellanoCalidad.preferencias()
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
    fun elegibles(todos: List<StreamItem>, grupo: String? = null): List<StreamItem> {
        val streams = todos.filterNot(::deOtraSerie)
        if (streams.isEmpty()) {
            ultimaMejora = null
            return emptyList()
        }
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
    fun ordenar(streams: List<StreamItem>): List<StreamItem> {
        val fuera = streams.associateWith { deOtraSerie(it) }
        return streams.map { s -> s to runCatching { puntuado(s) }.getOrNull() }
            .sortedWith(
                compareBy<Pair<StreamItem, Puntuado?>> { fuera[it.first] == true }
                    .thenBy { it.second?.let { p -> rango(p.idioma) } ?: 9 }
                    .thenByDescending { it.second?.puntos ?: 0 },
            )
            .map { it.first }
    }

    private fun puntuado(s: StreamItem): Puntuado = SelectorBalooTV.puntuar(candidato(s, listo(s)), peticion(), preferencias)

    private fun rango(i: Idioma): Int = when (i) {
        Idioma.CASTELLANO_SEGURO, Idioma.CASTELLANO_PROBABLE -> 0
        Idioma.JAPONES -> if (contexto.anime) 1 else 3
        Idioma.DUDOSO -> 1
        Idioma.SIN_ESPANOL -> 2
        Idioma.LATINO -> 4
    }

    private val OTRA_SERIE = StreamBadge("Otra serie", tagColor = "#3A3A40", textColor = "#D0D0D0")
    private val OTRO_TITULO = StreamBadge("Otro título", tagColor = "#3A3A40", textColor = "#D0D0D0")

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
            // Lo de otra serie u otro título va al final y se marca, para que se vea por qué no se eligió.
            val fuera = g.streams.associateWith { deOtraSerie(it) }
            val ordenados = puntuados.sortedWith(
                compareBy<Triple<StreamItem, Idioma, Int>> { fuera[it.first] == true }
                    .thenBy { rango(it.second) }
                    .thenByDescending { it.third },
            )
            g.copy(streams = ordenados.map { (s, idioma, _) ->
                val b = if (fuera[s] == true) (if (contexto.temporada != null) OTRA_SERIE else OTRO_TITULO) else insignia(idioma)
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
