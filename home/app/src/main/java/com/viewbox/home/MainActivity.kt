package com.viewbox.home

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class MainActivity : ComponentActivity() {

    companion object {
        const val EXTRA_INICIO = "volver_al_inicio"
    }

    /** Sube cada vez que se vuelve a ViewBox Home: recarga apps y «Seguir viendo» y pone el cursor en las apps. */
    private val vueltas = mutableIntStateOf(0)

    /** Sube cuando se pulsa el botón de inicio estando ya en ViewBox Home: vuelve a la pantalla principal. */
    private val botonInicio = mutableIntStateOf(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { App(vueltas.intValue, botonInicio.intValue) }
    }

    override fun onResume() {
        super.onResume()
        vueltas.intValue++
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        botonInicio.intValue++
    }
}

private enum class Pantalla { INICIO, APPS, AJUSTES }

private val ESPANOL = Locale("es", "ES")

@Composable
private fun App(vueltas: Int, botonInicio: Int) {
    val context = LocalContext.current
    val prefs = remember { Preferencias(context) }

    var todas by remember { mutableStateOf<List<AppTV>>(emptyList()) }
    var favoritasPaq by remember { mutableStateOf(prefs.favoritas) }
    var ocultasPaq by remember { mutableStateOf(prefs.ocultas) }
    var fondoDinamico by remember { mutableStateOf(prefs.fondoDinamico) }
    var sustituirGoogleTv by remember { mutableStateOf(prefs.sustituirGoogleTv) }
    var seguir by remember { mutableStateOf<List<Continuar>>(emptyList()) }
    var botonInicioActivo by remember { mutableStateOf(true) }
    var pantalla by remember { mutableStateOf(Pantalla.INICIO) }
    var moviendo by remember { mutableStateOf<String?>(null) }
    var brillo by remember { mutableStateOf(AzulViewBox) }
    var ahora by remember { mutableLongStateOf(System.currentTimeMillis()) }
    var imagenFondo by remember { mutableStateOf<String?>(null) }
    var panelRapido by remember { mutableStateOf(false) }
    var salvapantallas by remember { mutableStateOf(false) }
    var salvapantallasMin by remember { mutableIntStateOf(prefs.salvapantallasMin) }
    var ultimaTecla by remember { mutableLongStateOf(System.currentTimeMillis()) }
    val foco = remember { FocusRequester() }

    // Al volver a ViewBox Home: apps instaladas y «Seguir viendo» al día.
    LaunchedEffect(vueltas) {
        val (apps, continuar) = withContext(Dispatchers.IO) {
            Apps.cargar(context) to SeguirViendo.cargar(context)
        }
        Apps.prepararPrimeraVez(prefs, apps)
        Apps.ocultarNoDeseadas(prefs, apps)
        favoritasPaq = prefs.favoritas
        ocultasPaq = prefs.ocultas
        todas = apps
        seguir = continuar
        botonInicioActivo = Apps.botonInicioActivado(context)
    }
    LaunchedEffect(botonInicio) {
        if (botonInicio > 0) {
            pantalla = Pantalla.INICIO
            moviendo = null
            panelRapido = false
            salvapantallas = false
        }
    }
    LaunchedEffect(vueltas) {
        ultimaTecla = System.currentTimeMillis()
        salvapantallas = false
    }
    // Salvapantallas: tras unos minutos sin tocar el mando en la pantalla de inicio.
    LaunchedEffect(ultimaTecla, salvapantallasMin, pantalla, panelRapido) {
        if (salvapantallasMin <= 0 || pantalla != Pantalla.INICIO || panelRapido) return@LaunchedEffect
        delay(salvapantallasMin * 60_000L)
        salvapantallas = true
    }
    LaunchedEffect(Unit) {
        while (true) {
            ahora = System.currentTimeMillis()
            delay(5_000)
        }
    }
    // El cursor siempre empieza en la primera app (o en el primer elemento de la pantalla abierta).
    LaunchedEffect(pantalla, vueltas, botonInicio, todas.isNotEmpty(), panelRapido, salvapantallas) {
        if (panelRapido || salvapantallas) return@LaunchedEffect
        delay(80)
        runCatching { foco.requestFocus() }
    }

    val porPaquete = todas.associateBy { it.paquete }
    val favoritas = favoritasPaq.mapNotNull { porPaquete[it] }.filter { it.paquete !in ocultasPaq }
    val otras = todas.filter { it.paquete !in ocultasPaq && it.paquete !in favoritasPaq }
    val ocultas = todas.filter { it.paquete in ocultasPaq }

    fun guardarFavoritas(lista: List<String>) {
        val limpia = lista.distinct()
        favoritasPaq = limpia
        prefs.favoritas = limpia
    }

    fun guardarOcultas(conjunto: Set<String>) {
        ocultasPaq = conjunto
        prefs.ocultas = conjunto
    }

    fun mover(app: AppTV, paso: Int) {
        val visibles = favoritas.map { it.paquete }.toMutableList()
        val i = visibles.indexOf(app.paquete)
        val j = i + paso
        if (i < 0 || j < 0 || j >= visibles.size) return
        visibles[i] = visibles[j].also { visibles[j] = visibles[i] }
        guardarFavoritas(visibles + favoritasPaq.filter { it !in visibles })
    }

    BackHandler {
        when {
            salvapantallas -> salvapantallas = false
            moviendo != null -> moviendo = null
            pantalla != Pantalla.INICIO -> pantalla = Pantalla.INICIO
            else -> Unit // Es la pantalla de inicio: «Atrás» no lleva a ningún sitio.
        }
    }

    val fecha = Date(ahora)
    val hora = SimpleDateFormat("HH:mm", ESPANOL).format(fecha)
    val dia = SimpleDateFormat("EEEE, d 'de' MMMM", ESPANOL).format(fecha).replaceFirstChar { it.uppercase(ESPANOL) }
    val momento = momentoDe(Calendar.getInstance().apply { timeInMillis = ahora }.get(Calendar.HOUR_OF_DAY))

    Box(
        Modifier
            .fillMaxSize()
            .onPreviewKeyEvent { e ->
                ultimaTecla = System.currentTimeMillis()
                if (salvapantallas) {
                    // Cualquier botón quita el salvapantallas y no hace nada más.
                    if (e.type == KeyEventType.KeyUp) salvapantallas = false
                    true
                } else {
                    false
                }
            }
    ) {
        Fondo(
            fondoDinamico,
            momento,
            if (pantalla == Pantalla.INICIO) brillo else Color(0xFF26305E),
            if (pantalla == Pantalla.INICIO) imagenFondo else null
        )

        when (pantalla) {
            Pantalla.INICIO -> PantallaInicio(
                hora = hora,
                momento = momento,
                fecha = dia,
                favoritas = favoritas,
                seguir = seguir,
                botonInicioActivo = botonInicioActivo,
                focoPrimeraApp = foco,
                alBrillo = { brillo = it },
                alAbrirApp = { Apps.abrir(context, it.paquete) },
                alMantenerApp = { pantalla = Pantalla.APPS },
                alReanudar = { SeguirViendo.reanudar(context, it) },
                alAbrirViewBox = { Apps.abrir(context, PAQUETE_VIEWBOX) },
                alTodasLasApps = { pantalla = Pantalla.APPS },
                alAjustes = { pantalla = Pantalla.AJUSTES },
                hayViewBox = PAQUETE_VIEWBOX in porPaquete,
                alBuscarEnViewBox = { Apps.buscarEnViewBox(context) },
                alPanelRapido = { panelRapido = true },
                alImagenFondo = { imagenFondo = it }
            )

            Pantalla.APPS -> PantallaApps(
                favoritas = favoritas,
                otras = otras,
                moviendo = moviendo,
                focoInicial = foco,
                alAbrir = { Apps.abrir(context, it.paquete) },
                alEmpezarMover = { moviendo = it.paquete },
                alMover = { app, paso -> mover(app, paso) },
                alTerminarMover = { moviendo = null },
                alQuitar = { app -> guardarFavoritas(favoritasPaq - app.paquete) },
                alAnadir = { app -> guardarFavoritas(favoritasPaq + app.paquete) },
                alOcultar = { app ->
                    prefs.mostradas = prefs.mostradas - app.paquete
                    guardarOcultas(ocultasPaq + app.paquete)
                    guardarFavoritas(favoritasPaq - app.paquete)
                }
            )

            Pantalla.AJUSTES -> PantallaAjustes(
                fondoDinamico = fondoDinamico,
                botonInicioActivo = botonInicioActivo,
                sustituirGoogleTv = sustituirGoogleTv,
                ocultas = ocultas,
                focoInicial = foco,
                salvapantallasMin = salvapantallasMin,
                alCambiarSalvapantallas = {
                    salvapantallasMin = when (salvapantallasMin) {
                        3 -> 10
                        10 -> 0
                        else -> 3
                    }
                    prefs.salvapantallasMin = salvapantallasMin
                },
                alCambiarFondo = {
                    fondoDinamico = !fondoDinamico
                    prefs.fondoDinamico = fondoDinamico
                },
                alAbrirAccesibilidad = { Apps.abrirAccesibilidad(context) },
                alCambiarSustituir = {
                    sustituirGoogleTv = !sustituirGoogleTv
                    prefs.sustituirGoogleTv = sustituirGoogleTv
                },
                alAjustesSistema = { Apps.abrirAjustesDelSistema(context) },
                alMostrar = { app ->
                    prefs.mostradas = prefs.mostradas + app.paquete
                    guardarOcultas(ocultasPaq - app.paquete)
                },
                alLiberar = { app -> Apps.abrirInfoDelSistema(context, app.paquete) }
            )
        }

        if (panelRapido) {
            PanelRapido(ahora) { panelRapido = false }
        }
        if (salvapantallas) {
            Salvapantallas(hora, dia, seguir, fondoDinamico, momento)
        }
    }
}
