package com.viewbox.home

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage

@Composable
fun PantallaInicio(
    hora: String,
    momento: Momento,
    fecha: String,
    favoritas: List<AppTV>,
    seguir: List<Continuar>,
    botonInicioActivo: Boolean,
    focoPrimeraApp: FocusRequester,
    alBrillo: (Color) -> Unit,
    alAbrirApp: (AppTV) -> Unit,
    alMantenerApp: () -> Unit,
    alReanudar: (Continuar) -> Unit,
    alAbrirViewBox: () -> Unit,
    alTodasLasApps: () -> Unit,
    alAjustes: () -> Unit,
    hayViewBox: Boolean,
    alBuscarEnViewBox: () -> Unit,
    alPanelRapido: () -> Unit,
    alImagenFondo: (String?) -> Unit
) {
    Column(
        Modifier
            .fillMaxSize()
            .padding(start = 60.dp, end = 60.dp, top = 32.dp, bottom = 24.dp)
    ) {
        // Cabecera: hora, saludo y ajustes.
        Row(verticalAlignment = Alignment.CenterVertically) {
            Texto(hora, 56.sp, FontWeight.ExtraLight, espaciado = (-2).sp)
            Spacer(Modifier.width(18.dp))
            Column {
                Texto(momento.saludo, 15.sp, FontWeight.Medium)
                Spacer(Modifier.height(3.dp))
                Texto(fecha, 11.sp, color = BlancoSuave)
            }
            Spacer(Modifier.weight(1f))
            if (!botonInicioActivo) {
                Texto("Activa el botón de inicio en Ajustes", 10.sp, color = BlancoTenue)
                Spacer(Modifier.width(14.dp))
            }
            if (hayViewBox) {
                BotonBuscarViewBox(alBuscarEnViewBox)
                Spacer(Modifier.width(10.dp))
            }
            BotonRedondo(alPanelRapido) { IconoPanel(it) }
            Spacer(Modifier.width(10.dp))
            BotonRedondo(alAjustes) { IconoAjustes(it) }
        }

        // Seguir viendo de ViewBox.
        if (seguir.isNotEmpty()) {
            Spacer(Modifier.height(26.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(15.dp).clip(RoundedCornerShape(4.5.dp)).background(AzulViewBox),
                    contentAlignment = Alignment.Center
                ) { Texto("V", 8.sp, FontWeight.Bold) }
                Spacer(Modifier.width(7.dp))
                Texto("Seguir viendo", 13.sp, FontWeight.SemiBold)
                Spacer(Modifier.width(7.dp))
                Texto("desde ViewBox", 10.sp, color = BlancoTenue)
            }
            Spacer(Modifier.height(9.dp))
            LazyRow(
                horizontalArrangement = Arrangement.spacedBy(20.dp),
                contentPadding = PaddingValues(horizontal = 6.dp, vertical = 6.dp)
            ) {
                itemsIndexed(seguir, key = { i, s -> "${s.enlace.hashCode()}-$i" }) { _, item ->
                    TarjetaContinuar(item, { alBrillo(AzulViewBox); alImagenFondo(item.imagen) }, { alReanudar(item) }, alAbrirViewBox)
                }
            }
        }

        Spacer(Modifier.weight(1f))

        // Apps favoritas.
        Texto("Tus apps", 13.sp, FontWeight.SemiBold)
        Spacer(Modifier.height(9.dp))
        // La fila tiene margen de sobra arriba y a los lados para que el brillo del icono enfocado se vea entero;
        // se sube y se corre a la izquierda lo mismo para que los iconos sigan en su sitio.
        LazyRow(
            modifier = Modifier
                .offset(x = (-30).dp, y = (-36).dp)
                .fillMaxWidth()
                .height(164.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
            contentPadding = PaddingValues(start = 40.dp, end = 40.dp, top = 36.dp, bottom = 6.dp)
        ) {
            itemsIndexed(favoritas, key = { _, a -> a.paquete }) { i, app ->
                TileApp(
                    app = app,
                    grande = true,
                    pedirFoco = if (i == 0) focoPrimeraApp else null,
                    alEnfocar = { alBrillo(app.color); alImagenFondo(null) },
                    alPulsar = { alAbrirApp(app) },
                    alMantener = alMantenerApp,
                    alMenu = alMantenerApp
                )
            }
            item(key = "todas") {
                TileTodas(alTodasLasApps, pedirFoco = if (favoritas.isEmpty()) focoPrimeraApp else null)
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            Texto("OK · abrir", 9.sp, color = BlancoTenue)
            Texto("Mantén OK · ordenar, quitar u ocultar apps", 9.sp, color = BlancoTenue)
        }
    }
}

@Composable
fun BotonRedondo(alPulsar: () -> Unit, icono: @Composable (Color) -> Unit) {
    var foco by remember { mutableStateOf(false) }
    Box(
        Modifier
            .size(34.dp)
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it })
            .clip(CircleShape)
            .background(if (foco) Blanco else Cristal)
            .border(0.5.dp, BordeCristal, CircleShape),
        contentAlignment = Alignment.Center
    ) { icono(if (foco) Color(0xFF0A0D18) else Blanco) }
}

@Composable
private fun TarjetaContinuar(
    item: Continuar,
    alEnfocar: () -> Unit,
    alPulsar: () -> Unit,
    alMantener: () -> Unit
) {
    var foco by remember { mutableStateOf(false) }
    val escala by animateFloatAsState(if (foco) 1.05f else 1f, label = "tarjeta")
    Column(
        Modifier
            .width(190.dp)
            .mando(alPulsar = alPulsar, alMantener = alMantener, alEnfocar = { foco = it; if (it) alEnfocar() })
    ) {
        Box(
            Modifier
                .scale(escala)
                .fillMaxWidth()
                .height(107.dp)
                .shadow(if (foco) 18.dp else 6.dp, RoundedCornerShape(11.dp))
                .clip(RoundedCornerShape(11.dp))
                .background(Brush.linearGradient(listOf(Color(0xFF2B3A7A), Color(0xFF0E1430))))
                .border(if (foco) 1.5.dp else 0.dp, if (foco) Blanco else Color.Transparent, RoundedCornerShape(11.dp))
        ) {
            if (item.imagen != null) {
                AsyncImage(
                    model = item.imagen,
                    contentDescription = item.titulo,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            val progreso = item.progreso
            if (progreso != null) {
                Box(
                    Modifier
                        .align(Alignment.BottomCenter)
                        .padding(start = 8.dp, end = 8.dp, bottom = 7.dp)
                        .fillMaxWidth()
                        .height(3.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(Color(0x40FFFFFF))
                ) {
                    Box(Modifier.fillMaxWidth(progreso).fillMaxHeight().background(Blanco))
                }
            } else {
                Box(
                    Modifier
                        .padding(7.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color(0xB305070D))
                        .padding(horizontal = 6.dp, vertical = 3.dp)
                ) { Texto("Siguiente", 8.sp, FontWeight.SemiBold) }
            }
        }
        Spacer(Modifier.height(8.dp))
        Texto(item.titulo, 11.sp, FontWeight.SemiBold)
        Spacer(Modifier.height(2.dp))
        Texto(item.detalle, 9.sp, color = BlancoSuave)
    }
}

/**
 * Icono de app en círculo, sin placa ni sombra detrás. Al seleccionarlo crece, le sale un aro blanco
 * separado del icono y un brillo suave de su color. «grande» es la fila de inicio; la pequeña, la pantalla de apps.
 */
@Composable
fun TileApp(
    app: AppTV,
    grande: Boolean,
    pedirFoco: FocusRequester? = null,
    marcada: Boolean = false,
    alEnfocar: () -> Unit = {},
    alPulsar: () -> Unit,
    alMantener: (() -> Unit)? = null,
    alMenu: (() -> Unit)? = null,
    alTecla: ((androidx.compose.ui.input.key.Key) -> Boolean)? = null
) {
    var foco by remember { mutableStateOf(false) }
    val lado = if (grande) 76.dp else 62.dp
    val escala by animateFloatAsState(if (foco) 1.18f else 1f, label = "app")
    val aro = when {
        marcada -> AzulViewBox
        foco -> Blanco
        else -> Color.Transparent
    }
    Column(
        Modifier
            .width(lado + 34.dp)
            .mando(
                alPulsar = alPulsar,
                alMantener = alMantener,
                alMenu = alMenu,
                alTecla = alTecla,
                alEnfocar = { foco = it; if (it) alEnfocar() },
                pedirFoco = pedirFoco
            ),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Box(Modifier.size(lado + 22.dp), contentAlignment = Alignment.Center) {
            Box(
                Modifier
                    .size(lado)
                    .scale(escala)
                    .drawBehind {
                        val r = size.minDimension / 2f
                        if (foco) {
                            drawCircle(
                                Brush.radialGradient(listOf(app.color.copy(alpha = 0.5f), Color.Transparent), center, r * 1.8f),
                                radius = r * 1.8f
                            )
                        }
                        if (aro != Color.Transparent) {
                            drawCircle(aro, radius = r + 4.5.dp.toPx(), style = Stroke(width = 2.dp.toPx()))
                        }
                    }
                    .alpha(if (foco || marcada) 1f else 0.85f)
                    .clip(CircleShape)
                    .background(Color(0xFF1B2140))
            ) {
                Image(
                    bitmap = app.icono,
                    contentDescription = app.nombre,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
        }
        Spacer(Modifier.height(4.dp))
        Texto(
            app.nombre, if (grande) 10.sp else 9.sp,
            if (foco) FontWeight.SemiBold else FontWeight.Medium,
            color = if (foco) Blanco else BlancoTenue
        )
    }
}

@Composable
private fun TileTodas(alPulsar: () -> Unit, pedirFoco: FocusRequester?) {
    var foco by remember { mutableStateOf(false) }
    val lado = 76.dp
    val escala by animateFloatAsState(if (foco) 1.18f else 1f, label = "todas")
    Column(
        Modifier
            .width(lado + 34.dp)
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it }, pedirFoco = pedirFoco),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Box(Modifier.size(lado + 22.dp), contentAlignment = Alignment.Center) {
            Box(
                Modifier
                    .size(lado)
                    .scale(escala)
                    .drawBehind {
                        if (foco) {
                            drawCircle(
                                Blanco,
                                radius = size.minDimension / 2f + 4.5.dp.toPx(),
                                style = Stroke(width = 2.dp.toPx())
                            )
                        }
                    }
                    .clip(CircleShape)
                    .background(if (foco) CristalFoco else Cristal)
                    .border(1.dp, Color(0x38FFFFFF), CircleShape),
                contentAlignment = Alignment.Center
            ) { IconoCuadricula(if (foco) Blanco else BlancoSuave, 22.dp) }
        }
        Spacer(Modifier.height(4.dp))
        Texto("Todas", 10.sp, if (foco) FontWeight.SemiBold else FontWeight.Medium, color = if (foco) Blanco else BlancoTenue)
    }
}

/** Botón claramente de ViewBox: su logo y «Buscar en ViewBox», para no confundirlo con buscar en el TV Box. */
@Composable
private fun BotonBuscarViewBox(alPulsar: () -> Unit) {
    var foco by remember { mutableStateOf(false) }
    val forma = RoundedCornerShape(17.dp)
    Row(
        Modifier
            .height(34.dp)
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it })
            .clip(forma)
            .background(if (foco) Blanco else Cristal)
            .border(0.5.dp, BordeCristal, forma)
            .padding(start = 6.dp, end = 14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.size(22.dp).clip(CircleShape).background(AzulViewBox),
            contentAlignment = Alignment.Center
        ) { Texto("V", 11.sp, FontWeight.Bold) }
        Spacer(Modifier.width(8.dp))
        IconoLupa(if (foco) Color(0xFF0A0D18) else Blanco, 12.dp)
        Spacer(Modifier.width(6.dp))
        Texto("Buscar en ViewBox", 11.sp, FontWeight.SemiBold, color = if (foco) Color(0xFF0A0D18) else Blanco)
    }
}
