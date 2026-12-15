package com.viewbox.home

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.cos
import kotlin.math.sin

val Blanco = Color(0xFFF4F6FB)
val BlancoSuave = Color(0xB3F4F6FB)
val BlancoTenue = Color(0x99F4F6FB)
val Cristal = Color(0x14FFFFFF)
val CristalFoco = Color(0x33FFFFFF)
val BordeCristal = Color(0x29FFFFFF)
val AzulViewBox = Color(0xFF5B6CFF)

@Composable
fun Texto(
    texto: String,
    tam: TextUnit,
    peso: FontWeight = FontWeight.Normal,
    color: Color = Blanco,
    modifier: Modifier = Modifier,
    espaciado: TextUnit = 0.sp,
    lineas: Int = 1
) {
    BasicText(
        text = texto,
        modifier = modifier,
        style = TextStyle(color = color, fontSize = tam, fontWeight = peso, letterSpacing = espaciado),
        maxLines = lineas,
        overflow = TextOverflow.Ellipsis
    )
}

/**
 * Manejo con el mando de la tele: OK (pulsar), OK mantenido, botón de menú y, si hace falta, flechas.
 * Va antes que nada que haga el elemento enfocable, y lo hace enfocable él mismo.
 */
fun Modifier.mando(
    alPulsar: () -> Unit,
    alMantener: (() -> Unit)? = null,
    alMenu: (() -> Unit)? = null,
    alTecla: ((Key) -> Boolean)? = null,
    alEnfocar: ((Boolean) -> Unit)? = null,
    pedirFoco: FocusRequester? = null
): Modifier = composed {
    var pulsado by remember { mutableStateOf(false) }
    var mantenido by remember { mutableStateOf(false) }
    val base = if (pedirFoco != null) this.focusRequester(pedirFoco) else this
    base
        .onFocusChanged { estado ->
            if (!estado.isFocused) { pulsado = false; mantenido = false }
            alEnfocar?.invoke(estado.isFocused)
        }
        .onPreviewKeyEvent { e ->
            val esOk = e.key == Key.DirectionCenter || e.key == Key.Enter || e.key == Key.NumPadEnter
            when {
                esOk && e.type == KeyEventType.KeyDown -> {
                    if (e.nativeKeyEvent.repeatCount == 0) {
                        pulsado = true; mantenido = false
                    } else if (pulsado && !mantenido && alMantener != null) {
                        mantenido = true; alMantener()
                    }
                    true
                }
                esOk && e.type == KeyEventType.KeyUp -> {
                    if (pulsado && !mantenido) alPulsar()
                    pulsado = false; mantenido = false
                    true
                }
                e.key == Key.Menu && alMenu != null -> {
                    if (e.type == KeyEventType.KeyUp) alMenu()
                    true
                }
                e.type == KeyEventType.KeyDown && alTecla != null -> alTecla(e.key)
                else -> false
            }
        }
        .focusable()
}

/** Icono de ajustes dibujado (rueda dentada sencilla). */
@Composable
fun IconoAjustes(color: Color, tam: Dp = 16.dp) {
    Canvas(Modifier.size(tam)) {
        val c = Offset(size.width / 2, size.height / 2)
        val r = size.minDimension / 2
        val grosor = r * 0.16f
        drawCircle(color, radius = r * 0.62f, center = c, style = Stroke(grosor))
        drawCircle(color, radius = r * 0.22f, center = c, style = Stroke(grosor))
        for (i in 0 until 8) {
            val a = Math.toRadians(i * 45.0)
            val desde = Offset(c.x + (r * 0.62f * cos(a)).toFloat(), c.y + (r * 0.62f * sin(a)).toFloat())
            val hasta = Offset(c.x + (r * 0.95f * cos(a)).toFloat(), c.y + (r * 0.95f * sin(a)).toFloat())
            drawLine(color, desde, hasta, strokeWidth = grosor * 1.4f)
        }
    }
}

/** Icono de cuadrícula (todas las apps). */
@Composable
fun IconoCuadricula(color: Color, tam: Dp = 24.dp) {
    Canvas(Modifier.size(tam)) {
        val paso = size.width / 3
        val radio = paso * 0.22f
        for (f in 0 until 3) for (k in 0 until 3) {
            drawCircle(color, radius = radio, center = Offset(paso * k + paso / 2, paso * f + paso / 2))
        }
    }
}

/** Icono de lupa. */
@Composable
fun IconoLupa(color: Color, tam: Dp = 14.dp) {
    Canvas(Modifier.size(tam)) {
        val r = size.minDimension * 0.34f
        val c = Offset(size.width * 0.42f, size.height * 0.42f)
        val grosor = size.minDimension * 0.13f
        drawCircle(color, radius = r, center = c, style = Stroke(grosor))
        drawLine(color, Offset(c.x + r * 0.72f, c.y + r * 0.72f), Offset(size.width * 0.95f, size.height * 0.95f), strokeWidth = grosor * 1.2f)
    }
}

/** Icono del panel rápido (dos deslizadores). */
@Composable
fun IconoPanel(color: Color, tam: Dp = 16.dp) {
    Canvas(Modifier.size(tam)) {
        val grosor = size.minDimension * 0.1f
        val y1 = size.height * 0.32f
        val y2 = size.height * 0.68f
        drawLine(color, Offset(size.width * 0.08f, y1), Offset(size.width * 0.92f, y1), strokeWidth = grosor)
        drawLine(color, Offset(size.width * 0.08f, y2), Offset(size.width * 0.92f, y2), strokeWidth = grosor)
        drawCircle(color, radius = size.minDimension * 0.14f, center = Offset(size.width * 0.32f, y1))
        drawCircle(color, radius = size.minDimension * 0.14f, center = Offset(size.width * 0.68f, y2))
    }
}
