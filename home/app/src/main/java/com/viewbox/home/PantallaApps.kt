package com.viewbox.home

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

private class Opcion(val texto: String, val accion: () -> Unit)

/** Todas las apps: tus favoritas (las de inicio, en su orden) y el resto. */
@Composable
fun PantallaApps(
    favoritas: List<AppTV>,
    otras: List<AppTV>,
    moviendo: String?,
    focoInicial: FocusRequester,
    alAbrir: (AppTV) -> Unit,
    alEmpezarMover: (AppTV) -> Unit,
    alMover: (AppTV, Int) -> Unit,
    alTerminarMover: () -> Unit,
    alQuitar: (AppTV) -> Unit,
    alAnadir: (AppTV) -> Unit,
    alOcultar: (AppTV) -> Unit
) {
    // Panel de opciones de una app (se abre manteniendo OK).
    var opcionesDe by remember { mutableStateOf<Pair<AppTV, Boolean>?>(null) }
    val focoTiles = remember { mutableMapOf<String, FocusRequester>() }
    fun focoDe(paquete: String) = focoTiles.getOrPut(paquete) { FocusRequester() }
    var volverA by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(volverA) {
        val paquete = volverA ?: return@LaunchedEffect
        delay(60)
        runCatching { focoDe(paquete).requestFocus() }
        volverA = null
    }

    Box(Modifier.fillMaxSize()) {
        LazyVerticalGrid(
            columns = GridCells.Fixed(7),
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 60.dp, end = 60.dp, top = 32.dp, bottom = 40.dp),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            item(span = { GridItemSpan(maxLineSpan) }, key = "cabecera") {
                Column {
                    Texto("Tus apps", 30.sp, FontWeight.SemiBold, espaciado = (-0.5).sp)
                    Spacer(Modifier.height(5.dp))
                    Texto(
                        if (moviendo != null) "Muévela con ← y →. OK o Atrás para dejarla ahí."
                        else "OK · abrir   ·   Mantén OK · mover, añadir a inicio, quitar u ocultar",
                        12.sp, color = BlancoSuave
                    )
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }, key = "titulo-favoritas") {
                Texto(
                    "EN INICIO · ${favoritas.size}", 10.sp, FontWeight.SemiBold, BlancoTenue, espaciado = 1.sp,
                    modifier = Modifier.padding(top = 8.dp)
                )
            }
            itemsIndexed(favoritas, key = { _, a -> "f-" + a.paquete }) { i, app ->
                Celda {
                    TileApp(
                        app = app,
                        grande = false,
                        marcada = moviendo == app.paquete,
                        pedirFoco = if (i == 0) focoInicial else focoDe(app.paquete),
                        alPulsar = { if (moviendo != null) alTerminarMover() else alAbrir(app) },
                        alMantener = { if (moviendo == null) opcionesDe = app to true },
                        alMenu = { if (moviendo == null) opcionesDe = app to true },
                        alTecla = { tecla ->
                            if (moviendo != app.paquete) false
                            else when (tecla) {
                                Key.DirectionLeft -> { alMover(app, -1); true }
                                Key.DirectionRight -> { alMover(app, 1); true }
                                Key.DirectionUp, Key.DirectionDown -> true
                                else -> false
                            }
                        }
                    )
                }
            }
            if (otras.isNotEmpty()) {
                item(span = { GridItemSpan(maxLineSpan) }, key = "titulo-otras") {
                    Texto(
                        "OTRAS APPS", 10.sp, FontWeight.SemiBold, BlancoTenue, espaciado = 1.sp,
                        modifier = Modifier.padding(top = 14.dp)
                    )
                }
                itemsIndexed(otras, key = { _, a -> "o-" + a.paquete }) { i, app ->
                    Celda {
                        TileApp(
                            app = app,
                            grande = false,
                            pedirFoco = if (i == 0 && favoritas.isEmpty()) focoInicial else focoDe(app.paquete),
                            alPulsar = { alAbrir(app) },
                            alMantener = { opcionesDe = app to false },
                            alMenu = { opcionesDe = app to false }
                        )
                    }
                }
            }
        }

        val abierto = opcionesDe
        if (abierto != null) {
            val (app, enInicio) = abierto
            fun cerrar(volver: Boolean) {
                opcionesDe = null
                if (volver) volverA = app.paquete
            }
            val opciones = buildList {
                if (enInicio) {
                    add(Opcion("Mover") { cerrar(true); alEmpezarMover(app) })
                    add(Opcion("Quitar de inicio") { cerrar(false); alQuitar(app) })
                } else {
                    add(Opcion("Añadir a inicio") { cerrar(false); alAnadir(app) })
                }
                add(Opcion("Ocultar") { cerrar(false); alOcultar(app) })
                add(Opcion("Cancelar") { cerrar(true) })
            }
            PanelOpciones(app, opciones) { cerrar(true) }
        }
    }
}

@Composable
private fun PanelOpciones(app: AppTV, opciones: List<Opcion>, alCerrar: () -> Unit) {
    val primera = remember { FocusRequester() }
    var enfocada by remember { mutableStateOf(0) }
    BackHandler { alCerrar() }
    LaunchedEffect(app.paquete) {
        delay(60)
        runCatching { primera.requestFocus() }
    }
    Box(
        Modifier.fillMaxSize().background(Color(0xB305070D)),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                // El cursor no sale del panel mientras está abierto.
                .onPreviewKeyEvent { e ->
                    if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    when (e.key) {
                        Key.DirectionLeft, Key.DirectionRight -> true
                        Key.DirectionUp -> enfocada == 0
                        Key.DirectionDown -> enfocada == opciones.lastIndex
                        else -> false
                    }
                }
                .width(300.dp)
                .clip(RoundedCornerShape(22.dp))
                .background(Color(0xF0111628))
                .border(0.5.dp, BordeCristal, RoundedCornerShape(22.dp))
                .padding(20.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Image(app.icono, app.nombre, Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)))
                Spacer(Modifier.width(12.dp))
                Texto(app.nombre, 15.sp, FontWeight.SemiBold)
            }
            Spacer(Modifier.height(14.dp))
            opciones.forEachIndexed { i, opcion ->
                FilaOpcion(opcion.texto, if (i == 0) primera else null, { enfocada = i }, opcion.accion)
                if (i < opciones.lastIndex) Spacer(Modifier.height(6.dp))
            }
        }
    }
}

@Composable
private fun FilaOpcion(texto: String, pedirFoco: FocusRequester?, alEnfocar: () -> Unit, alPulsar: () -> Unit) {
    var foco by remember { mutableStateOf(false) }
    Box(
        Modifier
            .fillMaxWidth()
            .mando(alPulsar = alPulsar, alEnfocar = { foco = it; if (it) alEnfocar() }, pedirFoco = pedirFoco)
            .clip(RoundedCornerShape(12.dp))
            .background(if (foco) Blanco else Color(0x0FFFFFFF))
            .padding(horizontal = 16.dp, vertical = 10.dp)
    ) {
        Texto(texto, 13.sp, FontWeight.Medium, color = if (foco) Color(0xFF0A0D18) else Blanco)
    }
}

@Composable
private fun Celda(contenido: @Composable () -> Unit) {
    Box(Modifier.padding(vertical = 8.dp), contentAlignment = Alignment.Center) { contenido() }
}
