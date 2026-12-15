package com.viewbox.home

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay

/** Tiempo máximo que el salvapantallas mantiene la tele encendida; después manda el reposo del sistema. */
private const val MANTENER_ENCENDIDA_MS = 60 * 60_000L

/**
 * Salvapantallas de ViewBox Home: las carátulas de lo que estás viendo pasando despacio, con la hora encima.
 * Sin nada en «Seguir viendo», solo el cielo y la hora. Cualquier botón del mando lo quita.
 */
@Composable
fun Salvapantallas(
    hora: String,
    fecha: String,
    seguir: List<Continuar>,
    dinamico: Boolean,
    momento: Momento
) {
    // La pantalla no se apaga mientras se ve el salvapantallas, como mucho una hora.
    val vista = LocalView.current
    DisposableEffect(Unit) {
        vista.keepScreenOn = true
        onDispose { vista.keepScreenOn = false }
    }
    LaunchedEffect(Unit) {
        delay(MANTENER_ENCENDIDA_MS)
        vista.keepScreenOn = false
    }

    val conImagen = seguir.filter { it.imagen != null }
    var indice by remember { mutableIntStateOf(0) }
    LaunchedEffect(conImagen.size) {
        while (conImagen.size > 1) {
            delay(10_000)
            indice = (indice + 1) % conImagen.size
        }
    }

    Box(Modifier.fillMaxSize().background(Color(0xFF05070D))) {
        if (conImagen.isEmpty()) {
            Fondo(dinamico, momento, AzulViewBox)
        } else {
            val actual = conImagen[indice % conImagen.size]
            Crossfade(targetState = actual, animationSpec = tween(1500), label = "salvapantallas") { item ->
                // Acercamiento lento sobre cada carátula.
                val transicion = rememberInfiniteTransition(label = "zoom")
                val zoom by transicion.animateFloat(
                    initialValue = 1f,
                    targetValue = 1.12f,
                    animationSpec = infiniteRepeatable(tween(20_000, easing = LinearEasing), RepeatMode.Reverse),
                    label = "zoom"
                )
                AsyncImage(
                    model = item.imagen,
                    contentDescription = item.titulo,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().scale(zoom)
                )
            }
            Box(
                Modifier.fillMaxSize().background(
                    Brush.verticalGradient(listOf(Color(0x3305070D), Color(0x2605070D), Color(0xE605070D)))
                )
            )
        }

        Column(Modifier.align(Alignment.BottomStart).padding(start = 60.dp, bottom = 48.dp)) {
            Texto(hora, 72.sp, FontWeight.ExtraLight, espaciado = (-2).sp)
            Texto(fecha, 13.sp, color = BlancoSuave)
            if (conImagen.isNotEmpty()) {
                val actual = conImagen[indice % conImagen.size]
                Spacer(Modifier.height(18.dp))
                Texto("SEGUIR VIENDO", 9.sp, FontWeight.SemiBold, BlancoTenue, espaciado = 1.sp)
                Spacer(Modifier.height(4.dp))
                Texto(actual.titulo, 16.sp, FontWeight.SemiBold)
                Texto(actual.detalle, 11.sp, color = BlancoSuave)
            }
        }
    }
}
