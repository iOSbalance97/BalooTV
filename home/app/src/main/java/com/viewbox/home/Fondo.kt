package com.viewbox.home

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.runtime.remember
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil3.compose.AsyncImage
import coil3.request.ImageRequest

enum class Momento(val saludo: String) {
    MANANA("Buenos días"),
    TARDE("Buenas tardes"),
    NOCHE("Buenas noches")
}

/** Días de 6:00 a 13:59, tardes de 14:00 a 20:59 y noches el resto. */
fun momentoDe(hora: Int): Momento = when (hora) {
    in 6..13 -> Momento.MANANA
    in 14..20 -> Momento.TARDE
    else -> Momento.NOCHE
}

private const val DIBUJAR_ASTRO = false

private class Cielo(
    val base: Color,
    val arriba: Color,
    val abajo: Color,
    val astro: Color,
    val halo: Color,
    val astroX: Float,
    val astroY: Float,
    val astroRadio: Float
)

private val CIELO_ESTATICO = Cielo(
    Color(0xFF070A14), Color(0xFF16204A), Color(0xFF0B1028), Color.Transparent, Color.Transparent, 0.8f, 0.1f, 0f
)

private fun cieloDe(momento: Momento): Cielo = when (momento) {
    Momento.MANANA -> Cielo(
        Color(0xFF18243A), Color(0xFF3C6FA8), Color(0xFF9A6A4A), Color(0xFFFFE2B0), Color(0x59FFC882), 0.80f, 0.11f, 0.031f
    )
    Momento.TARDE -> Cielo(
        Color(0xFF1A1022), Color(0xFFB0523A), Color(0xFF3A2350), Color(0xFFFFB07A), Color(0x59FF8250), 0.78f, 0.18f, 0.036f
    )
    Momento.NOCHE -> Cielo(
        Color(0xFF05070D), Color(0xFF1D2A5C), Color(0xFF12183A), Color(0xFFE9ECF7), Color(0x40BECDFF), 0.80f, 0.11f, 0.024f
    )
}

/**
 * Fondo de la pantalla: cielo según la hora (dinámico) o siempre el mismo (estático), con el brillo de lo enfocado.
 * Con «imagen» (la carátula de una tarjeta de «Seguir viendo») el fondo pasa a ser esa imagen, difuminada y oscurecida.
 */
@Composable
fun Fondo(dinamico: Boolean, momento: Momento, brillo: Color, imagen: String? = null) {
    val cielo = if (dinamico) cieloDe(momento) else CIELO_ESTATICO
    val lento = tween<Color>(1200)
    val base by animateColorAsState(cielo.base, lento, label = "base")
    val arriba by animateColorAsState(cielo.arriba, lento, label = "arriba")
    val abajo by animateColorAsState(cielo.abajo, lento, label = "abajo")
    val astro by animateColorAsState(cielo.astro, lento, label = "astro")
    val halo by animateColorAsState(cielo.halo, lento, label = "halo")
    val luz by animateColorAsState(brillo, tween(500), label = "brillo")

    Box(Modifier.fillMaxSize()) {
    Box(
        Modifier
            .fillMaxSize()
            .drawBehind {
                val w = size.width
                val h = size.height
                drawRect(base)
                drawRect(
                    Brush.radialGradient(
                        listOf(arriba, Color.Transparent),
                        center = Offset(w * 0.78f, h * 0.08f),
                        radius = w * 0.62f
                    )
                )
                drawRect(
                    Brush.radialGradient(
                        listOf(abajo, Color.Transparent),
                        center = Offset(w * 0.08f, h),
                        radius = w * 0.5f
                    )
                )
                // Sin luna ni sol: el cielo queda limpio (se ve solo el cambio de color según la hora).
                if (DIBUJAR_ASTRO && cielo.astroRadio > 0f) {
                    val centro = Offset(w * cielo.astroX, h * cielo.astroY)
                    val r = w * cielo.astroRadio
                    drawCircle(Brush.radialGradient(listOf(halo, Color.Transparent), centro, r * 4f), r * 4f, centro)
                    drawCircle(astro, r, centro)
                }
            }
    )
    CaratulaDifuminada(imagen)
    Box(
        Modifier
            .fillMaxSize()
            .drawBehind {
                val w = size.width
                val h = size.height
                drawRect(
                    Brush.radialGradient(
                        listOf(luz.copy(alpha = 0.40f), Color.Transparent),
                        center = Offset(w / 2f, h),
                        radius = w * 0.5f
                    )
                )
                drawRect(
                    Brush.verticalGradient(
                        listOf(Color.Transparent, Color(0xCC05070D)),
                        startY = h * 0.3f,
                        endY = h
                    )
                )
            }
    )
}
}

/**
 * La carátula, cargada diminuta y estirada a toda la pantalla: así queda difuminada también en Android 11,
 * donde el desenfoque del sistema no funciona. Cambia con un fundido.
 */
@Composable
private fun CaratulaDifuminada(imagen: String?) {
    val context = LocalContext.current
    Crossfade(targetState = imagen, animationSpec = tween(700), label = "caratula") { url ->
        if (url != null) {
            val peticion = remember(url) {
                ImageRequest.Builder(context).data(url).size(48, 27).build()
            }
            Box(Modifier.fillMaxSize()) {
                AsyncImage(
                    model = peticion,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    filterQuality = FilterQuality.High,
                    modifier = Modifier.fillMaxSize().alpha(0.75f)
                )
                Box(Modifier.fillMaxSize().background(Color(0x8C05070D)))
            }
        }
    }
}
