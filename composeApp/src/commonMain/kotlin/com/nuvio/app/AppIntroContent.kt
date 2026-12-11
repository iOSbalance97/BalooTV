package com.nuvio.app

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.nuvio.app.core.ui.nuvio
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nuvio.composeapp.generated.resources.*
import org.jetbrains.compose.resources.painterResource
import kotlin.math.cos
import kotlin.math.sin

internal const val AppIntroMinDurationMs = 1600L

// Los colores del cubo de ViewBox: cian (arriba), azul (izquierda) y coral (derecha).
private val Cian = Color(0xFF3CD2FF)
private val Azul = Color(0xFF5A78FF)
private val Coral = Color(0xFFFF6A5A)

/**
 * La pantalla al abrir ViewBox: el cubo aparece con un rebote y su brillo de neón, flota despacio, y el
 * nombre sube debajo con una barra de carga en los tres colores del cubo.
 */
@Composable
internal fun AppIntroContent(modifier: Modifier = Modifier) {
    val cuboAlfa = remember { Animatable(0f) }
    val cuboEscala = remember { Animatable(0.6f) }
    val halo = remember { Animatable(0f) }
    val nombreAlfa = remember { Animatable(0f) }
    val nombreSubida = remember { Animatable(1f) }
    val barraAlfa = remember { Animatable(0f) }

    val infinita = rememberInfiniteTransition(label = "intro_viewbox")
    val giro by infinita.animateFloat(
        initialValue = 0f,
        targetValue = (2 * kotlin.math.PI).toFloat(),
        animationSpec = infiniteRepeatable(tween(durationMillis = 9000, easing = LinearEasing), RepeatMode.Restart),
        label = "intro_giro_luces",
    )
    val flotar by infinita.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(durationMillis = 2200, easing = FastOutSlowInEasing), RepeatMode.Reverse),
        label = "intro_flotar",
    )
    val latido by infinita.animateFloat(
        initialValue = 0.75f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(durationMillis = 1400, easing = FastOutSlowInEasing), RepeatMode.Reverse),
        label = "intro_latido",
    )
    val barrido by infinita.animateFloat(
        initialValue = -0.4f,
        targetValue = 1.4f,
        animationSpec = infiniteRepeatable(tween(durationMillis = 1300, easing = LinearEasing), RepeatMode.Restart),
        label = "intro_barrido",
    )
    val density = LocalDensity.current
    val radioLuces = with(density) { 60.dp.toPx() }
    val alturaFlote = with(density) { 6.dp.toPx() }
    val subidaNombre = with(density) { 18.dp.toPx() }
    val anchoBarra = with(density) { 120.dp.toPx() }
    val anchoBrillo = with(density) { 48.dp.toPx() }

    LaunchedEffect(Unit) {
        launch { halo.animateTo(1f, tween(durationMillis = 700, easing = FastOutSlowInEasing)) }
        launch { cuboAlfa.animateTo(1f, tween(durationMillis = 320, easing = FastOutSlowInEasing)) }
        launch {
            cuboEscala.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = 140f))
        }
        delay(380)
        launch { nombreAlfa.animateTo(1f, tween(durationMillis = 420, easing = FastOutSlowInEasing)) }
        launch { nombreSubida.animateTo(0f, tween(durationMillis = 520, easing = FastOutSlowInEasing)) }
        delay(300)
        barraAlfa.animateTo(1f, tween(durationMillis = 300))
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.nuvio.colors.background),
        contentAlignment = Alignment.Center,
    ) {
        // Dos luces de color que giran despacio por detrás, como el reflejo del neón en la pared.
        LuzDeFondo(
            color = Cian,
            modifier = Modifier.graphicsLayer {
                alpha = halo.value * 0.9f
                translationX = cos(giro) * radioLuces - radioLuces * 0.6f
                translationY = sin(giro) * radioLuces * 0.7f - radioLuces
            },
        )
        LuzDeFondo(
            color = Coral,
            modifier = Modifier.graphicsLayer {
                alpha = halo.value * 0.75f
                translationX = -cos(giro) * radioLuces + radioLuces * 0.6f
                translationY = -sin(giro) * radioLuces * 0.7f + radioLuces * 0.4f
            },
        )

        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Box(contentAlignment = Alignment.Center) {
                // Halo que late detrás del cubo.
                Box(
                    modifier = Modifier
                        .size(230.dp)
                        .graphicsLayer {
                            alpha = halo.value * latido
                            scaleX = 0.9f + 0.1f * latido
                            scaleY = 0.9f + 0.1f * latido
                        }
                        .background(
                            Brush.radialGradient(
                                colorStops = arrayOf(
                                    0.0f to Azul.copy(alpha = 0.30f),
                                    0.45f to Cian.copy(alpha = 0.10f),
                                    1.0f to Color.Transparent,
                                ),
                            ),
                        ),
                )
                Image(
                    painter = painterResource(Res.drawable.viewbox_cubo),
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .size(170.dp)
                        .graphicsLayer {
                            alpha = cuboAlfa.value
                            scaleX = cuboEscala.value
                            scaleY = cuboEscala.value
                            translationY = -flotar * alturaFlote
                        },
                )
            }
            Spacer(modifier = Modifier.height(6.dp))
            Image(
                painter = painterResource(Res.drawable.viewbox_nombre),
                contentDescription = "ViewBox",
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .height(44.dp)
                    .graphicsLayer {
                        alpha = nombreAlfa.value
                        translationY = nombreSubida.value * subidaNombre
                    },
            )
            Spacer(modifier = Modifier.height(22.dp))
            // Barra de carga fina: un brillo con los tres colores del cubo que la recorre.
            Box(
                modifier = Modifier
                    .width(120.dp)
                    .height(3.dp)
                    .graphicsLayer { alpha = barraAlfa.value }
                    .clip(RoundedCornerShape(50))
                    .background(Color.White.copy(alpha = 0.08f)),
            ) {
                Box(
                    modifier = Modifier
                        .width(48.dp)
                        .height(3.dp)
                        .graphicsLayer { translationX = anchoBarra * barrido - anchoBrillo / 2f }
                        .background(Brush.horizontalGradient(listOf(Color.Transparent, Cian, Azul, Coral, Color.Transparent))),
                )
            }
        }
    }
}

@Composable
private fun LuzDeFondo(color: Color, modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .size(320.dp)
            .background(
                Brush.radialGradient(
                    colorStops = arrayOf(
                        0.0f to color.copy(alpha = 0.16f),
                        0.5f to color.copy(alpha = 0.05f),
                        1.0f to Color.Transparent,
                    ),
                ),
            ),
    )
}
