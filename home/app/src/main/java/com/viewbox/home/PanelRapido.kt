package com.viewbox.home

import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

private val TEMPORIZADORES = listOf(0, 30, 60, 90, 120)

private class Accion(val titulo: String, val detalle: String?, val alPulsar: () -> Unit)

/** Panel lateral con lo que más se usa: wifi, mandos, sonido y apagar el TV Box. */
@Composable
fun PanelRapido(ahora: Long, alCerrar: () -> Unit) {
    val context = LocalContext.current
    val primera = remember { FocusRequester() }
    var enfocada by remember { mutableIntStateOf(0) }
    // Sube al cambiar el temporizador para redibujar el texto sin esperar al reloj.
    var cambios by remember { mutableIntStateOf(0) }
    BackHandler { alCerrar() }
    LaunchedEffect(Unit) {
        delay(60)
        runCatching { primera.requestFocus() }
    }

    val servicio = BotonInicioService.instancia
    val fin = BotonInicioService.finApagado.also { cambios.hashCode() }
    val quedan = if (fin > 0) ((fin - ahora) / 60_000L + 1).coerceAtLeast(1) else 0L

    fun siguienteTemporizador() {
        val s = servicio ?: return
        val actual = if (fin > 0) TEMPORIZADORES.firstOrNull { it >= quedan } ?: 0 else 0
        val siguiente = TEMPORIZADORES[(TEMPORIZADORES.indexOf(actual) + 1) % TEMPORIZADORES.size]
        s.apagarEn(siguiente)
        cambios++
    }

    val acciones = listOf(
        Accion("Wi-Fi", "Red e internet") { Apps.abrirAjuste(context, Settings.ACTION_WIFI_SETTINGS) },
        Accion("Mandos y Bluetooth", "Emparejar mandos, auriculares o altavoces") {
            Apps.abrirAjuste(context, Settings.ACTION_BLUETOOTH_SETTINGS)
        },
        Accion("Sonido", "Salida de audio y sonido envolvente") { Apps.abrirAjuste(context, Settings.ACTION_SOUND_SETTINGS) },
        Accion(
            "Apagar en…",
            when {
                servicio == null -> "Necesita el botón de inicio activado (Ajustes)"
                quedan > 0 -> "Se apaga en $quedan min · OK para cambiar"
                else -> "Desactivado · OK: 30, 60, 90 o 120 min"
            }
        ) { siguienteTemporizador() },
        Accion(
            "Apagar ahora",
            if (servicio == null) "Necesita el botón de inicio activado (Ajustes)" else "Pone el TV Box en reposo"
        ) { servicio?.apagarAhora() }
    )

    Box(Modifier.fillMaxSize().background(Color(0x8005070D)), contentAlignment = Alignment.CenterEnd) {
        Column(
            Modifier
                .onPreviewKeyEvent { e ->
                    if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    when (e.key) {
                        Key.DirectionLeft, Key.DirectionRight -> true
                        Key.DirectionUp -> enfocada == 0
                        Key.DirectionDown -> enfocada == acciones.lastIndex
                        else -> false
                    }
                }
                .fillMaxHeight()
                .width(320.dp)
                .background(Color(0xF20D1122))
                .padding(horizontal = 22.dp, vertical = 30.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Texto("Panel rápido", 20.sp, FontWeight.SemiBold)
            Spacer(Modifier.height(10.dp))
            acciones.forEachIndexed { i, accion ->
                FilaPanel(accion, if (i == 0) primera else null) { enfocada = i }
            }
        }
    }
}

@Composable
private fun FilaPanel(accion: Accion, pedirFoco: FocusRequester?, alEnfocar: () -> Unit) {
    var foco by remember { mutableStateOf(false) }
    val forma = RoundedCornerShape(14.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .mando(alPulsar = accion.alPulsar, alEnfocar = { foco = it; if (it) alEnfocar() }, pedirFoco = pedirFoco)
            .clip(forma)
            .background(if (foco) Blanco else Cristal)
            .border(0.5.dp, BordeCristal, forma)
            .padding(horizontal = 16.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column {
            Texto(accion.titulo, 14.sp, FontWeight.SemiBold, color = if (foco) Color(0xFF0A0D18) else Blanco)
            if (accion.detalle != null) {
                Spacer(Modifier.height(2.dp))
                Texto(accion.detalle, 10.sp, color = if (foco) Color(0xB30A0D18) else BlancoSuave, lineas = 2)
            }
        }
    }
}
