package com.nuvio.app.features.addons

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import com.nuvio.app.core.storage.AppFileCache
import com.nuvio.app.core.ui.NuvioPrimaryButton
import com.nuvio.app.core.ui.NuvioSurfaceCard
import com.nuvio.app.features.player.PlayerSettingsRepository
import com.nuvio.app.features.profiles.ProfileRepository
import com.nuvio.app.features.tmdb.TmdbSettingsRepository
import com.nuvio.app.features.trakt.TraktClientId
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi

/**
 * ViewBox: el «código de configuración» para pasar todo de un aparato a otro (otro iPhone o la tele).
 *
 * Lleva los perfiles (nombre, color, avatar y fondo), las fuentes configuradas de cada perfil, tus claves propias de
 * TMDB y de Trakt y algunos ajustes (anime). No lleva Trakt conectado (cada aparato inicia sesión) ni la calidad
 * (es de cada aparato). Las fuentes llevan tu cuenta de debrid dentro: con fuentes es solo para tus aparatos.
 *
 * Formato: una línea «VBX1:» seguida del JSON en Base64. También se aceptan listas de enlaces sueltos (versiones
 * anteriores). La tele lee el mismo formato.
 */
@OptIn(ExperimentalEncodingApi::class)
object ViewBoxTraspaso {
    const val CABECERA = "ViewBox · configuración"
    private const val PREFIJO = "VBX1:"

    @Serializable
    data class Configuracion(
        val v: Int = 1,
        val origen: String = "ios",
        val perfiles: List<Perfil> = emptyList(),
        val claves: Claves = Claves(),
        val ajustes: Ajustes = Ajustes(),
    )

    @Serializable
    data class Perfil(
        val nombre: String,
        val color: String = "#1E88E5",
        val avatarId: String? = null,
        val avatarUrl: String? = null,
        val fondoId: String? = null,
        val fondoUrl: String? = null,
        val fuentes: List<String> = emptyList(),
    )

    @Serializable
    data class Claves(
        val tmdb: String? = null,
        val trakt: String? = null,
        val tmdbActivado: Boolean? = null,
        val tmdbIdioma: String? = null,
    )

    @Serializable
    data class Ajustes(
        val escaladorAnime: Int? = null,
        val escaladorTodo: Boolean? = null,
    )

    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = false; explicitNulls = false }

    private val ENLACE = Regex("""(?:https?|stremio)://[^\s"'<>]+""", RegexOption.IGNORE_CASE)

    /** El mismo enlace escrito de formas distintas («stremio://», con o sin «/manifest.json») cuenta como uno. */
    fun base(url: String): String =
        url.trim().replaceFirst(Regex("^stremio://", RegexOption.IGNORE_CASE), "https://")
            .removeSuffix("/").removeSuffix("/manifest.json").trimEnd('/').lowercase()

    private fun servidor(url: String): String = base(url).substringAfter("://").substringBefore('/')

    private fun esDeSerie(url: String): Boolean = VIEWBOX_DEFAULT_ADDONS.any { base(it) == base(url) }

    private fun fuentesDe(profileIndex: Int): List<String> {
        val urls = if (profileIndex == ProfileRepository.activeProfileId) {
            AddonRepository.uiState.value.addons.map { it.manifestUrl }
        } else {
            runCatching { AddonStorage.loadInstalledAddonUrls(profileIndex) }.getOrDefault(emptyList())
        }
        return urls.filterNot(::esDeSerie).distinctBy(::base)
    }

    /** El código con todo lo de este aparato. Sin fuentes, vale para dárselo a otra persona (solo claves y ajustes). */
    fun codigo(conFuentes: Boolean = true): String {
        val tmdb = TmdbSettingsRepository.snapshot()
        val reproductor = PlayerSettingsRepository.uiState.value
        val configuracion = Configuracion(
            perfiles = ProfileRepository.state.value.profiles.sortedBy { it.profileIndex }.map { p ->
                Perfil(
                    nombre = p.name,
                    color = p.avatarColorHex,
                    avatarId = p.avatarId,
                    avatarUrl = p.avatarUrl,
                    fondoId = p.profileBackgroundId,
                    fondoUrl = p.profileBackgroundUrl,
                    fuentes = if (conFuentes) fuentesDe(p.profileIndex) else emptyList(),
                )
            },
            claves = Claves(
                tmdb = tmdb.apiKey.takeIf { it.isNotBlank() },
                trakt = TraktClientId.propio().takeIf { it.isNotBlank() },
                tmdbActivado = tmdb.enabled,
                tmdbIdioma = tmdb.language,
            ),
            ajustes = Ajustes(
                escaladorAnime = reproductor.animePresetIndex,
                escaladorTodo = reproductor.animeAllMedia,
            ),
        )
        val datos = Base64.Default.encode(json.encodeToString(Configuracion.serializer(), configuracion).encodeToByteArray())
        return "$CABECERA\n$PREFIJO$datos"
    }

    /** Lee un código pegado: el formato nuevo o, si no, una lista de enlaces (que van al perfil activo). */
    fun leer(texto: String): Configuracion? {
        val datos = texto.substringAfter(PREFIJO, "").trim().takeWhile { !it.isWhitespace() }
        if (datos.isNotEmpty()) {
            return runCatching {
                json.decodeFromString(Configuracion.serializer(), Base64.Default.decode(datos).decodeToString())
            }.getOrNull()
        }
        val enlaces = ENLACE.findAll(texto).map { it.value.trimEnd('.', ',', ';', ')') }.toList()
        if (enlaces.isEmpty()) return null
        val activo = ProfileRepository.state.value.activeProfile
        return Configuracion(
            perfiles = listOf(Perfil(nombre = activo?.name ?: "", fuentes = enlaces)),
        )
    }

    data class Resumen(val perfilesNuevos: Int, val perfiles: Int, val fuentes: Int, val claves: Boolean)

    /** Las fuentes de [actuales] con las de [nuevas]: cada configurada ocupa el sitio de la vacía de serie. */
    private fun mezclar(actuales: List<String>, nuevas: List<String>): Pair<List<String>, Int> {
        val lista = actuales.toMutableList()
        var anadidas = 0
        for (url in nuevas.filterNot(::esDeSerie)) {
            if (lista.any { base(it) == base(url) }) continue
            val vacia = lista.indexOfFirst { esDeSerie(it) && servidor(it) == servidor(url) }
            if (vacia >= 0) lista[vacia] = url else lista += url
            anadidas++
        }
        return lista to anadidas
    }

    private fun rutaPendiente(profileIndex: Int) = "viewbox/configuracion_pendiente_$profileIndex.json"

    /**
     * Aplica el código: crea los perfiles que falten (los que se llaman igual se actualizan; no se borra nada), pone las
     * fuentes de cada uno y deja las claves y los ajustes listos para cada perfil (al perfil activo, ya; a los demás,
     * cuando se elijan).
     */
    suspend fun importar(configuracion: Configuracion): Resumen {
        var perfilesNuevos = 0
        var fuentes = 0
        val tocados = mutableListOf<Int>()
        for (p in configuracion.perfiles) {
            val existentes = ProfileRepository.state.value.profiles
            // Una lista de enlaces sueltos (sin nombre de perfil) va al perfil activo.
            if (p.nombre.isBlank() && ProfileRepository.state.value.activeProfile == null) continue
            var perfil = if (p.nombre.isBlank()) {
                ProfileRepository.state.value.activeProfile
            } else {
                existentes.firstOrNull { it.name.equals(p.nombre, ignoreCase = true) }
            }
            if (perfil == null) {
                ProfileRepository.createProfile(
                    name = p.nombre,
                    avatarColorHex = p.color,
                    avatarId = p.avatarId,
                    avatarUrl = p.avatarUrl,
                )
                perfil = ProfileRepository.state.value.profiles.firstOrNull { it.name.equals(p.nombre, ignoreCase = true) }
                    ?: continue
                perfilesNuevos++
            }
            if (p.fondoId != null || p.fondoUrl != null) {
                ProfileRepository.updateProfile(
                    profileIndex = perfil.profileIndex,
                    name = perfil.name,
                    avatarColorHex = p.color,
                    avatarId = p.avatarId ?: perfil.avatarId,
                    avatarUrl = p.avatarUrl ?: perfil.avatarUrl,
                    profileBackgroundId = p.fondoId,
                    profileBackgroundUrl = p.fondoUrl,
                    usesPrimaryAddons = perfil.usesPrimaryAddons,
                )
            }
            if (p.fuentes.isNotEmpty() && !perfil.usesPrimaryAddons) {
                val actuales = runCatching { AddonStorage.loadInstalledAddonUrls(perfil.profileIndex) }
                    .getOrDefault(emptyList()).ifEmpty { VIEWBOX_DEFAULT_ADDONS }
                val (lista, anadidas) = mezclar(actuales, p.fuentes)
                if (anadidas > 0) {
                    AddonStorage.saveInstalledAddonUrls(perfil.profileIndex, lista)
                    fuentes += anadidas
                }
            }
            tocados += perfil.profileIndex
        }
        // Claves y ajustes: para cada perfil tocado, al elegirlo; el activo, ahora mismo.
        val hayClaves = configuracion.claves.tmdb != null || configuracion.claves.trakt != null
        val pendiente = json.encodeToString(Configuracion.serializer(), configuracion.copy(perfiles = emptyList()))
        val activo = ProfileRepository.activeProfileId
        for (indice in tocados.distinct()) {
            if (indice == activo) continue
            runCatching { AppFileCache.write(rutaPendiente(indice), pendiente) }
        }
        if (activo in tocados || tocados.isEmpty()) aplicarClavesYAjustes(configuracion)
        if (activo in tocados) AddonRepository.onProfileChanged(activo)
        return Resumen(perfilesNuevos, tocados.distinct().size, fuentes, hayClaves)
    }

    /** Al elegir un perfil: aplica lo que dejó pendiente un código pegado. Lo llama ProfileRepository.selectProfile. */
    fun aplicarPendiente(profileIndex: Int) {
        val texto = runCatching { AppFileCache.read(rutaPendiente(profileIndex)) }.getOrNull()?.takeIf { it.isNotBlank() } ?: return
        runCatching { AppFileCache.write(rutaPendiente(profileIndex), "") }
        val configuracion = runCatching { json.decodeFromString(Configuracion.serializer(), texto) }.getOrNull() ?: return
        aplicarClavesYAjustes(configuracion)
    }

    private fun aplicarClavesYAjustes(c: Configuracion) {
        runCatching {
            c.claves.tmdb?.let { TmdbSettingsRepository.setApiKey(it) }
            c.claves.tmdbActivado?.let { TmdbSettingsRepository.setEnabled(it) }
            c.claves.tmdbIdioma?.let { TmdbSettingsRepository.setLanguage(it) }
        }
        runCatching { c.claves.trakt?.let { TraktClientId.guardar(it) } }
        runCatching {
            c.ajustes.escaladorAnime?.let { PlayerSettingsRepository.setAnimePresetIndex(it) }
            c.ajustes.escaladorTodo?.let { PlayerSettingsRepository.setAnimeAllMedia(it) }
        }
    }

    fun describir(r: Resumen): String = buildList {
        if (r.perfilesNuevos > 0) add("${r.perfilesNuevos} ${if (r.perfilesNuevos == 1) "perfil creado" else "perfiles creados"}")
        if (r.fuentes > 0) add("${r.fuentes} ${if (r.fuentes == 1) "fuente añadida" else "fuentes añadidas"}")
        if (r.claves) add("claves de TMDB y Trakt puestas")
    }.joinToString(" · ").ifBlank { "No había nada nuevo que añadir." }
}

/** Los botones de copiar y pegar la configuración (en Complementos y en Ajustes). */
@Composable
internal fun ViewBoxTraspasoCard() {
    val portapapeles = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var mensaje by remember { mutableStateOf<String?>(null) }
    var ocupado by remember { mutableStateOf(false) }

    NuvioSurfaceCard {
        Text(
            text = "Configura un aparato y pásalo todo a los demás: perfiles, fuentes, claves de TMDB y Trakt y ajustes " +
                "de anime. En otro iPhone pulsa «Pegar»; en la tele, pégalo en la página que abre el QR de «Administrar " +
                "desde teléfono». Trakt se conecta luego en cada aparato. Con fuentes lleva tu cuenta de debrid: úsalo " +
                "solo en tus aparatos; para otra persona, copia sin fuentes.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(modifier = Modifier.height(16.dp))
        NuvioPrimaryButton(
            text = "Copiar mi configuración",
            enabled = !ocupado,
            onClick = {
                portapapeles.setText(AnnotatedString(ViewBoxTraspaso.codigo(conFuentes = true)))
                mensaje = "Copiada. Pégala en el otro aparato."
            },
        )
        Spacer(modifier = Modifier.height(12.dp))
        NuvioPrimaryButton(
            text = "Copiar sin fuentes (para otra persona)",
            enabled = !ocupado,
            onClick = {
                portapapeles.setText(AnnotatedString(ViewBoxTraspaso.codigo(conFuentes = false)))
                mensaje = "Copiada sin fuentes: lleva perfiles, claves y ajustes, pero no tu cuenta de debrid."
            },
        )
        Spacer(modifier = Modifier.height(12.dp))
        NuvioPrimaryButton(
            text = if (ocupado) "Aplicando…" else "Pegar configuración",
            enabled = !ocupado,
            onClick = {
                val configuracion = ViewBoxTraspaso.leer(portapapeles.getText()?.text.orEmpty())
                if (configuracion == null) {
                    mensaje = "En el portapapeles no hay ninguna configuración. Cópiala primero en el otro aparato."
                    return@NuvioPrimaryButton
                }
                ocupado = true
                mensaje = null
                scope.launch {
                    val resumen = runCatching { ViewBoxTraspaso.importar(configuracion) }.getOrNull()
                    ocupado = false
                    mensaje = resumen?.let(ViewBoxTraspaso::describir) ?: "No se pudo aplicar. Vuelve a intentarlo."
                }
            },
        )
        mensaje?.let {
            Spacer(modifier = Modifier.height(12.dp))
            Text(text = it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface)
        }
    }
}
