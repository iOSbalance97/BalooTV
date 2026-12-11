package com.nuvio.app.features.castellano

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nuvio.app.core.ui.NuvioToastController
import com.nuvio.app.features.addons.httpRequestRaw
import com.nuvio.app.features.debrid.DebridMagnetBuilder
import com.nuvio.app.features.debrid.DebridProviders
import com.nuvio.app.features.debrid.DebridServiceCredential
import com.nuvio.app.features.debrid.DebridSettingsRepository
import com.nuvio.app.features.debrid.LocalDebridService
import com.nuvio.app.features.debrid.TorboxApiClient
import com.nuvio.app.features.streams.StreamDebridCacheState
import com.nuvio.app.features.streams.StreamDebridCacheStatus
import com.nuvio.app.features.streams.StreamItem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * Cuando lo que se reproduce ya listo (⚡) es peor que otro enlace en castellano que hay que descargar (⏳), ese
 * mejor se manda a preparar en segundo plano. Al estar listo, el reproductor ofrece cambiar sin perder el punto.
 *
 * Dos caminos: los torrents que resuelve ViewBox con la cuenta de TorBox de Ajustes (se añaden a TorBox y se
 * comprueba su caché), y los enlaces que resuelve la propia fuente con tu clave (PeLis, Torrentio configurado):
 * pedir el enlace es lo que empieza la descarga, y está listo cuando ya responde el archivo entero.
 */
object CastellanoMejora {

    data class Estado(
        val videoId: String?,
        val stream: StreamItem,
        val etiqueta: String,
        val lista: Boolean,
    )

    private val _estado = MutableStateFlow<Estado?>(null)
    val estado: StateFlow<Estado?> = _estado.asStateFlow()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var trabajo: Job? = null

    private const val ESPERA_MS = 60_000L
    private const val INTENTOS = 90 // hora y media
    private const val MINIMO_ARCHIVO = 300L * 1024 * 1024

    fun empezar(videoId: String?, mejor: StreamItem, etiqueta: String) {
        trabajo?.cancel()
        _estado.value = null
        trabajo = scope.launch {
            val comprobar = try {
                preparar(mejor)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                null
            } ?: return@launch
            _estado.value = Estado(videoId, mejor, etiqueta, lista = false)
            NuvioToastController.show("Preparando la versión $etiqueta en castellano", durationMillis = 3500L)
            repeat(INTENTOS) {
                delay(ESPERA_MS)
                val listo = runCatching { comprobar() }.getOrNull()
                if (listo != null) {
                    _estado.value = Estado(videoId, listo, etiqueta, lista = true)
                    return@launch
                }
            }
            _estado.value = null
        }
    }

    fun descartar() {
        trabajo?.cancel()
        trabajo = null
        _estado.value = null
    }

    /** Empieza la preparación y devuelve cómo saber si ya está (el enlace listo o null), o null si no se puede. */
    private suspend fun preparar(mejor: StreamItem): (suspend () -> StreamItem?)? {
        if (mejor.needsLocalDebridResolve) {
            val cuenta = DebridSettingsRepository.snapshot().activeResolverCredential ?: return null
            if (cuenta.provider.id != DebridProviders.TORBOX_ID) return null
            val clave = cuenta.apiKey.trim().takeIf { it.isNotBlank() } ?: return null
            val hash = mejor.p2pInfoHash ?: return null
            val magnet = DebridMagnetBuilder.fromStream(mejor) ?: return null
            val creado = TorboxApiClient.createTorrent(apiKey = clave, magnet = magnet)
            if (!creado.isSuccessful) return null
            return { comprobarTorbox(cuenta, hash, mejor) }
        }
        val url = mejor.playableDirectUrl ?: return null
        // Pedir el enlace es lo que hace que la fuente lo mande a descargar a tu servicio.
        tamanoServido(url)
        val minimo = mejor.behaviorHints.videoSize?.let { it / 2 }?.coerceAtLeast(MINIMO_ARCHIVO) ?: MINIMO_ARCHIVO
        return { if ((tamanoServido(url) ?: 0L) >= minimo) mejor else null }
    }

    private suspend fun comprobarTorbox(cuenta: DebridServiceCredential, hash: String, mejor: StreamItem): StreamItem? {
        if (LocalDebridService.isCached(cuenta, hash) != true) return null
        val enCache = mejor.debridCacheStatus?.copy(state = StreamDebridCacheState.CACHED)
            ?: StreamDebridCacheStatus(
                providerId = cuenta.provider.id,
                providerName = cuenta.provider.displayName,
                state = StreamDebridCacheState.CACHED,
            )
        return mejor.copy(debridCacheStatus = enCache)
    }

    /** El tamaño del archivo que sirve el enlace (pidiendo solo el primer byte), o null si no se sabe. */
    private suspend fun tamanoServido(url: String): Long? {
        val respuesta = httpRequestRaw(
            method = "GET",
            url = url,
            headers = mapOf("Range" to "bytes=0-0"),
            body = "",
            followRedirects = true,
            maxResponseBodyBytes = 4096,
        )
        if (respuesta.status !in 200..299) return null
        val cabeceras = respuesta.headers.entries.associate { it.key.lowercase() to it.value }
        cabeceras["content-range"]?.substringAfterLast('/')?.trim()?.toLongOrNull()?.let { return it }
        return if (respuesta.status == 200) cabeceras["content-length"]?.trim()?.toLongOrNull() else null
    }
}

/** El aviso del reproductor: «Preparando…» unos segundos y, cuando está lista, «Cambiar». */
@Composable
fun AvisoMejoraCastellano(
    videoId: String?,
    onCambiar: (StreamItem) -> Unit,
    modifier: Modifier = Modifier,
) {
    val estado by CastellanoMejora.estado.collectAsState()
    val actual = estado?.takeIf { it.videoId == null || videoId == null || it.videoId == videoId }
    var verPreparando by remember(actual?.stream, actual?.lista) { mutableStateOf(true) }
    LaunchedEffect(actual?.stream, actual?.lista) {
        if (actual != null && !actual.lista) {
            delay(7000)
            verPreparando = false
        }
    }
    val visible = actual != null && (actual.lista || verPreparando)
    Box(modifier = modifier, contentAlignment = Alignment.TopCenter) {
        AnimatedVisibility(
            visible = visible,
            enter = fadeIn() + slideInVertically { -it },
            exit = fadeOut() + slideOutVertically { -it },
        ) {
            val e = actual ?: return@AnimatedVisibility
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center,
                modifier = Modifier
                    .padding(top = 18.dp)
                    .clip(RoundedCornerShape(50))
                    .background(Color(0xE6101218))
                    .border(1.dp, Brush.horizontalGradient(listOf(Color(0xFF3CD2FF), Color(0xFF5A78FF), Color(0xFFFF6A5A))), RoundedCornerShape(50))
                    .padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
            ) {
                Text(
                    text = if (e.lista) "Versión ${e.etiqueta} en castellano lista" else "Preparando ${e.etiqueta} en castellano…",
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                )
                Spacer(Modifier.width(10.dp))
                if (e.lista) {
                    Text(
                        text = "Cambiar",
                        color = Color(0xFF0B0D12),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Brush.horizontalGradient(listOf(Color(0xFF3CD2FF), Color(0xFF7AA0FF))))
                            .clickable {
                                CastellanoMejora.descartar()
                                onCambiar(e.stream)
                            }
                            .padding(horizontal = 14.dp, vertical = 6.dp),
                    )
                    Spacer(Modifier.width(4.dp))
                }
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .clickable { CastellanoMejora.descartar() },
                ) {
                    Text(text = "✕", color = Color(0xFFB0B4C0), fontSize = 13.sp)
                }
            }
        }
    }
}
