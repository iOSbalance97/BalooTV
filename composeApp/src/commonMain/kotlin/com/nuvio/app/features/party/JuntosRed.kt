package com.nuvio.app.features.party

import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.receiveText
import io.ktor.server.response.respondText
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.routing
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlin.time.Clock
import kotlin.time.ExperimentalTime

/** La dirección IPv4 de este aparato en la wifi de casa, o null si no hay red local. */
internal expect fun juntosIpLocal(): String?

/** El nombre de este aparato para la lista de sesiones («iPhone», «Xiaomi Redmi Note 12»…). */
internal expect fun juntosNombreAparato(): String

/** Una sesión abierta en otro aparato de casa, encontrada al buscar. */
data class JuntosSesionEncontrada(
    val base: String,
    val codigo: String,
    val anfitrion: String,
    val aparato: String,
    val titulo: String,
    val miembros: Int,
)

/**
 * ViewBox «Ver juntos» en el iPhone y en el móvil Android: si este aparato crea la sesión, hace de servidor
 * ([JuntosAnfitrion]) en el puerto 8095; si se une a otro, le habla por la wifi. [PartyApi] y [PartyChannel]
 * pasan siempre por aquí. Mismo protocolo que la tele.
 */
@OptIn(ExperimentalTime::class)
object JuntosRed {
    internal var anfitrion: JuntosAnfitrion? = null
        private set

    private var servidor: EmbeddedServer<*, *>? = null
    private var puertoServidor: Int = JuntosProtocolo.PUERTO

    /** La dirección del aparato anfitrión cuando este es invitado (http://ip:puerto). */
    private var base: String? = null

    private val pistas = mutableMapOf<String, String>()
    private val cerrojo = Mutex()

    private val json = Json { ignoreUnknownKeys = true }
    private val fondo = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    // El mismo motor que el resto de la app (OkHttp en Android, el de Apple en el iPhone), con sus tiempos.
    private val http: HttpClient by lazy {
        com.nuvio.app.core.network.createApiHttpClient().config {
            install(HttpTimeout) {
                connectTimeoutMillis = 4_000
                requestTimeoutMillis = JuntosProtocolo.ESPERA_EVENTOS_MS + 10_000
                socketTimeoutMillis = JuntosProtocolo.ESPERA_EVENTOS_MS + 10_000
            }
        }
    }

    private val httpBusqueda: HttpClient by lazy {
        com.nuvio.app.core.network.createApiHttpClient().config {
            install(HttpTimeout) {
                connectTimeoutMillis = 800
                requestTimeoutMillis = 1_500
                socketTimeoutMillis = 1_500
            }
        }
    }

    private fun ahoraMs(): Long = Clock.System.now().toEpochMilliseconds()

    val esAnfitrion: Boolean get() = anfitrion != null

    /** Recordar dónde está la sesión de un código (del QR o de la búsqueda) para no tener que buscarla. */
    fun pista(codigo: String, base: String) {
        pistas[normalizePartyCode(codigo)] = base.trimEnd('/')
    }

    /** Un enlace viewbox://juntos o http://…/unirse del QR: guarda la dirección y devuelve el código. */
    fun leerInvitacion(enlace: String): String? {
        val (b, codigo) = JuntosProtocolo.leerEnlace(enlace) ?: return null
        pista(codigo, b)
        return normalizePartyCode(codigo)
    }

    /** El QR que enseña el anfitrión: una página que abre ViewBox en el otro móvil con la dirección y el código. */
    fun enlaceInvitacion(codigo: String): String {
        val b = if (esAnfitrion) miBase() else base
        return if (b != null) "$b${JuntosProtocolo.RUTA_UNIRSE}?c=$codigo" else "viewbox://juntos?c=$codigo"
    }

    // ── Crear y unirse ──────────────────────────────────────────────────────────────────────

    internal suspend fun crear(identity: PartyIdentity, media: PartyMedia, playback: PartyPlayback?): PartySnapshot =
        cerrojo.withLock {
            dejarDeSerAnfitrion()
            base = null
            val nuevo = JuntosAnfitrion(ahoraMs = ::ahoraMs, nombreAparato = juntosNombreAparato())
            arrancarServidor(nuevo)
            anfitrion = nuevo
            nuevo.crear(identity, media, playback)
        }

    /** Una llamada «watch_party_*»: a este aparato si es el anfitrión; si no, al que lo sea. */
    internal suspend fun rpc(funcion: String, params: JsonObject): String {
        val codigo = (params["p_code"] as? JsonPrimitive)?.contentOrNull
        if (codigo != null && (funcion == "watch_party_join" || funcion == "watch_party_preview")) {
            val normal = normalizePartyCode(codigo)
            val propio = anfitrion?.takeIf { it.codigo.equals(normal, ignoreCase = true) }
            if (propio == null) {
                val destino = resolver(normal) ?: return """{"error":"party_not_found"}"""
                if (funcion == "watch_party_join") {
                    cerrojo.withLock { dejarDeSerAnfitrion() }
                    base = destino
                }
                return post(destino + JuntosProtocolo.RUTA_RPC + funcion, params.toString())
            }
        }
        anfitrion?.let { return it.rpc(funcion, params).toString() }
        val destino = base ?: return """{"error":"party_not_found"}"""
        return post(destino + JuntosProtocolo.RUTA_RPC + funcion, params.toString())
    }

    // ── El canal (avisos y quién está) ──────────────────────────────────────────────────────

    internal suspend fun enviar(miembroId: String, evento: String, datos: JsonObject) {
        anfitrion?.let { return it.enviar(miembroId, evento, datos) }
        val destino = base ?: return
        post(destino + JuntosProtocolo.RUTA_ENVIAR, buildJsonObject {
            put("member_id", miembroId)
            put("event", evento)
            put("payload", datos)
        }.toString())
    }

    internal suspend fun presencia(miembroId: String, datos: JsonObject) {
        anfitrion?.let { return it.presencia(miembroId, datos) }
        val destino = base ?: return
        post(destino + JuntosProtocolo.RUTA_PRESENCIA, buildJsonObject {
            put("member_id", miembroId)
            put("payload", datos)
        }.toString())
    }

    internal suspend fun eventos(miembroId: String, desde: Long): JsonObject {
        anfitrion?.let { return it.eventos(miembroId, desde, JuntosProtocolo.ESPERA_EVENTOS_MS) }
        val destino = base ?: error("Sin sesión")
        val texto = get("$destino${JuntosProtocolo.RUTA_EVENTOS}?member_id=$miembroId&desde=$desde", http)
        return json.parseToJsonElement(texto).jsonObject
    }

    /** Al acabar la sesión: si este aparato era el anfitrión, avisa a los demás y cierra el servidor al rato. */
    internal fun cerrarSesion(partyId: String) {
        val actual = anfitrion ?: return
        if (actual.partyId != partyId) return
        fondo.launch {
            actual.cerrar()
            delay(8_000)
            cerrojo.withLock { if (anfitrion === actual) dejarDeSerAnfitrion() }
        }
    }

    // ── Buscar sesiones en casa ─────────────────────────────────────────────────────────────

    /** Las sesiones abiertas en la red de casa (pregunta a los aparatos de la misma red, en paralelo). */
    suspend fun buscar(): List<JuntosSesionEncontrada> {
        val ip = juntosIpLocal() ?: return emptyList()
        val prefijo = ip.substringBeforeLast('.')
        val limite = Semaphore(48)
        val propio = anfitrion?.codigo
        val encontradas = coroutineScope {
            (1..254).flatMap { n -> JuntosProtocolo.PUERTOS.map { puerto -> "http://$prefijo.$n:$puerto" } }
                .map { candidato ->
                    async {
                        limite.withPermit {
                            runCatching {
                                val info = json.parseToJsonElement(get(candidato + JuntosProtocolo.RUTA_INFO, httpBusqueda)).jsonObject
                                if (info.texto("servicio") != JuntosProtocolo.SERVICIO) return@runCatching null
                                if (info.texto("terminada") == "true") return@runCatching null
                                JuntosSesionEncontrada(
                                    base = candidato,
                                    codigo = info.texto("codigo").orEmpty(),
                                    anfitrion = info.texto("anfitrion").orEmpty(),
                                    aparato = info.texto("aparato").orEmpty(),
                                    titulo = info.texto("titulo").orEmpty(),
                                    miembros = info.texto("miembros")?.toIntOrNull() ?: 0,
                                )
                            }.getOrNull()
                        }
                    }
                }
                .awaitAll()
                .filterNotNull()
                .filter { it.codigo != propio }
                .distinctBy { it.codigo }
        }
        encontradas.forEach { pista(it.codigo, it.base) }
        return encontradas
    }

    private suspend fun resolver(codigo: String): String? {
        pistas[codigo]?.let { conocida ->
            val sigue = runCatching {
                json.parseToJsonElement(get(conocida + JuntosProtocolo.RUTA_INFO, httpBusqueda)).jsonObject.texto("codigo")
            }.getOrNull()
            if (sigue.equals(codigo, ignoreCase = true)) return conocida
        }
        return buscar().firstOrNull { it.codigo.equals(codigo, ignoreCase = true) }?.base
    }

    // ── El servidor de este aparato ─────────────────────────────────────────────────────────

    private fun arrancarServidor(sesion: JuntosAnfitrion) {
        var ultimoError: Throwable? = null
        for (puerto in JuntosProtocolo.PUERTOS) {
            try {
                val srv = embeddedServer(CIO, port = puerto, host = "0.0.0.0") {
                    routing {
                        get(JuntosProtocolo.RUTA_INFO) {
                            call.respondText(sesion.info().toString(), ContentType.Application.Json)
                        }
                        get(JuntosProtocolo.RUTA_UNIRSE) {
                            val titulo = (sesion.info()["titulo"] as? JsonPrimitive)?.contentOrNull.orEmpty()
                            val host = call.request.headers["Host"].orEmpty()
                            call.respondText(
                                JuntosProtocolo.paginaUnirse("http://$host", sesion.codigo, titulo),
                                ContentType.Text.Html,
                            )
                        }
                        post(JuntosProtocolo.RUTA_RPC + "{funcion}") {
                            val funcion = call.parameters["funcion"].orEmpty()
                            val params = leer(call.receiveText())
                            call.respondText(sesion.rpc(funcion, params).toString(), ContentType.Application.Json)
                        }
                        post(JuntosProtocolo.RUTA_ENVIAR) {
                            val c = leer(call.receiveText())
                            val datos = c["payload"] as? JsonObject ?: JsonObject(emptyMap())
                            sesion.enviar(c.texto("member_id").orEmpty(), c.texto("event").orEmpty(), datos)
                            call.respondText("""{"ok":true}""", ContentType.Application.Json)
                        }
                        post(JuntosProtocolo.RUTA_PRESENCIA) {
                            val c = leer(call.receiveText())
                            val datos = c["payload"] as? JsonObject ?: JsonObject(emptyMap())
                            sesion.presencia(c.texto("member_id").orEmpty(), datos)
                            call.respondText("""{"ok":true}""", ContentType.Application.Json)
                        }
                        get(JuntosProtocolo.RUTA_EVENTOS) {
                            val miembro = call.request.queryParameters["member_id"].orEmpty()
                            val desde = call.request.queryParameters["desde"]?.toLongOrNull() ?: 0L
                            val respuesta = sesion.eventos(miembro, desde, JuntosProtocolo.ESPERA_EVENTOS_MS)
                            call.respondText(respuesta.toString(), ContentType.Application.Json)
                        }
                    }
                }
                srv.start(wait = false)
                servidor = srv
                puertoServidor = puerto
                return
            } catch (e: Throwable) {
                ultimoError = e
            }
        }
        throw IllegalStateException("No se pudo abrir el puerto de Ver juntos", ultimoError)
    }

    private fun dejarDeSerAnfitrion() {
        servidor?.let { srv -> runCatching { srv.stop(500, 1_000) } }
        servidor = null
        anfitrion = null
    }

    private fun miBase(): String? {
        val ip = juntosIpLocal() ?: return null
        return "http://$ip:$puertoServidor"
    }

    private fun leer(texto: String): JsonObject =
        runCatching { json.parseToJsonElement(texto.ifBlank { "{}" }).jsonObject }.getOrDefault(JsonObject(emptyMap()))

    private suspend fun post(url: String, cuerpo: String): String {
        val r = http.post(url) {
            contentType(ContentType.Application.Json)
            setBody(cuerpo)
        }
        val texto = r.bodyAsText()
        if (!r.status.isSuccess()) error("HTTP ${r.status.value}")
        return texto
    }

    private suspend fun get(url: String, cliente: HttpClient): String {
        val r = cliente.get(url)
        val texto = r.bodyAsText()
        if (!r.status.isSuccess()) error("HTTP ${r.status.value}")
        return texto
    }

    private fun JsonObject.texto(clave: String): String? = (this[clave] as? JsonPrimitive)?.contentOrNull
}
