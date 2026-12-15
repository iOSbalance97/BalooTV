package com.viewbox.home

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
fun PantallaAjustes(
    fondoDinamico: Boolean,
    salvapantallasMin: Int,
    alCambiarSalvapantallas: () -> Unit,
    botonInicioActivo: Boolean,
    sustituirGoogleTv: Boolean,
    ocultas: List<AppTV>,
    focoInicial: FocusRequester,
    alCambiarFondo: () -> Unit,
    alAbrirAccesibilidad: () -> Unit,
    alCambiarSustituir: () -> Unit,
    alAjustesSistema: () -> Unit,
    alMostrar: (AppTV) -> Unit,
    alLiberar: (AppTV) -> Unit
) {
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 60.dp, end = 60.dp, top = 32.dp, bottom = 40.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        item {
            Column {
                Texto("Ajustes", 30.sp, FontWeight.SemiBold, espaciado = (-0.5).sp)
                Spacer(Modifier.height(14.dp))
            }
        }
        item {
            FilaAjuste(
                "Fondo",
                if (fondoDinamico) "Dinámico" else "Estático",
                if (fondoDinamico) "Los colores cambian con la hora: mañana, tarde y noche."
                else "Siempre el mismo fondo azul noche.",
                alCambiarFondo,
                focoInicial
            )
        }
        item {
            FilaAjuste(
                "Salvapantallas",
                if (salvapantallasMin > 0) "A los $salvapantallasMin min" else "Desactivado",
                "Carátulas de lo que estás viendo y la hora, cuando no tocas el mando en el inicio.",
                alCambiarSalvapantallas
            )
        }
        item {
            FilaAjuste(
                "Botón de inicio del mando",
                if (botonInicioActivo) "Activado" else "Desactivado",
                if (botonInicioActivo) "El botón de inicio abre ViewBox Home."
                else "OK para abrir Accesibilidad y activar «ViewBox Home: botón de inicio».",
                alAbrirAccesibilidad
            )
        }
        item {
            FilaAjuste(
                "Al salir de una app",
                if (sustituirGoogleTv) "ViewBox Home" else "Google TV",
                "Qué pantalla aparece al volver atrás desde una app (necesita el botón de inicio activado).",
                alCambiarSustituir
            )
        }
        item {
            FilaAjuste("Ajustes del TV Box", "", "Wi-Fi, mandos, pantalla, sonido…", alAjustesSistema)
        }
        if (ocultas.isNotEmpty()) {
            item {
                Column {
                    Spacer(Modifier.height(12.dp))
                    Texto("APPS OCULTAS", 10.sp, FontWeight.SemiBold, BlancoTenue, espaciado = 1.sp)
                    Spacer(Modifier.height(4.dp))
                    Texto(
                        "No salen en ViewBox Home. «Liberar espacio» abre la ficha de la app en el sistema: ahí puedes " +
                            "desinstalar sus actualizaciones, borrar sus datos o inhabilitarla, si el TV Box lo permite.",
                        10.sp, color = BlancoSuave, lineas = 3
                    )
                }
            }
            items(ocultas, key = { it.paquete }) { app ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(Cristal)
                        .border(0.5.dp, BordeCristal, RoundedCornerShape(14.dp))
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Image(app.icono, app.nombre, Modifier.size(28.dp).clip(RoundedCornerShape(7.dp)))
                    Spacer(Modifier.width(12.dp))
                    Texto(app.nombre, 13.sp, FontWeight.Medium, modifier = Modifier.weight(1f))
                    BotonTexto("Mostrar") { alMostrar(app) }
                    Spacer(Modifier.width(10.dp))
                    BotonTexto("Liberar espacio") { alLiberar(app) }
                }
            }
        }
    }
}

@Composable
private fun FilaAjuste(
    titulo: String,
    valor: String,
    descripcion: String,
    alPulsar: () -> Unit,
    pedirFoco: FocusRequester? = null
) {
    var foco by remember { mutableStateOf(false) }
    val forma = RoundedCornerShape(14.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it }, pedirFoco = pedirFoco)
            .clip(forma)
            .background(if (foco) CristalFoco else Cristal)
            .border(if (foco) 1.5.dp else 0.5.dp, if (foco) Blanco else BordeCristal, forma)
            .padding(horizontal = 18.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Texto(titulo, 14.sp, FontWeight.SemiBold)
            Spacer(Modifier.height(3.dp))
            Texto(descripcion, 10.sp, color = BlancoSuave, lineas = 2)
        }
        if (valor.isNotEmpty()) {
            Spacer(Modifier.width(16.dp))
            Texto(valor, 13.sp, FontWeight.Medium, color = if (foco) Blanco else BlancoSuave)
        }
    }
}

@Composable
private fun BotonTexto(texto: String, alPulsar: () -> Unit) {
    var foco by remember { mutableStateOf(false) }
    Box(
        Modifier
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it })
            .clip(RoundedCornerShape(18.dp))
            .background(if (foco) Blanco else Color(0x1FFFFFFF))
            .padding(horizontal = 14.dp, vertical = 7.dp)
    ) {
        Texto(texto, 11.sp, FontWeight.SemiBold, color = if (foco) Color(0xFF0A0D18) else Blanco)
    }
}
