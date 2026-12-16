package com.viewbox.home

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ResolveInfo
import android.net.Uri
import android.provider.Settings
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.content.edit
import androidx.core.graphics.drawable.toBitmap
import androidx.palette.graphics.Palette

const val PAQUETE_VIEWBOX = "com.viewbox.tv"

/** Una app instalada en el TV Box. */
data class AppTV(
    val paquete: String,
    val nombre: String,
    val icono: ImageBitmap,
    val color: Color
)

/** Favoritas que se ponen la primera vez, en este orden, si están instaladas. */
private val FAVORITAS_INICIALES = listOf(
    PAQUETE_VIEWBOX,
    "org.xbmc.kodi",
    "com.netflix.ninja",
    "com.disney.disneyplus",
    "com.google.android.youtube.tv",
    "com.amazon.amazonvideo.livingroom"
)

/** Apps que se ocultan solas la primera vez (se pueden volver a mostrar en Ajustes). */
private fun ocultarDeEntrada(nombre: String): Boolean {
    // Sin espacios, signos ni mayúsculas: «Xiaomi TV+», «Xiaomi TV», «YouTube Music»…
    val limpio = nombre.lowercase().filter { it.isLetterOrDigit() }
    return "xiaomitv" in limpio || "youtubemusic" in limpio
}

/** Lo que ViewBox Home guarda en el TV Box. */
class Preferencias(context: Context) {
    private val prefs = context.getSharedPreferences("viewbox_home", Context.MODE_PRIVATE)

    var inicializado: Boolean
        get() = prefs.getBoolean("inicializado", false)
        set(v) = prefs.edit { putBoolean("inicializado", v) }

    var favoritas: List<String>
        get() = prefs.getString("favoritas", "").orEmpty().split('|').filter { it.isNotBlank() }
        set(v) = prefs.edit { putString("favoritas", v.joinToString("|")) }

    var ocultas: Set<String>
        get() = prefs.getStringSet("ocultas", emptySet()).orEmpty().toSet()
        set(v) = prefs.edit { putStringSet("ocultas", v.toSet()) }

    /** Apps que el usuario ha vuelto a mostrar a mano: no se ocultan solas otra vez. */
    var mostradas: Set<String>
        get() = prefs.getStringSet("mostradas", emptySet()).orEmpty().toSet()
        set(v) = prefs.edit { putStringSet("mostradas", v.toSet()) }

    var fondoDinamico: Boolean
        get() = prefs.getBoolean("fondo_dinamico", true)
        set(v) = prefs.edit { putBoolean("fondo_dinamico", v) }

    /** Minutos sin tocar el mando en el inicio hasta que sale el salvapantallas; 0 = nunca. */
    var salvapantallasMin: Int
        get() = prefs.getInt("salvapantallas_min", 3)
        set(v) = prefs.edit { putInt("salvapantallas_min", v) }

    /** Si al volver de una app aparece la pantalla de Google TV, se cambia por ViewBox Home. */
    var sustituirGoogleTv: Boolean
        get() = prefs.getBoolean("sustituir_google_tv", true)
        set(v) = prefs.edit { putBoolean("sustituir_google_tv", v) }
}

object Apps {

    /** Todas las apps que se pueden abrir en la tele, sin ViewBox Home. */
    fun cargar(context: Context): List<AppTV> {
        val pm = context.packageManager
        val encontradas = LinkedHashMap<String, ResolveInfo>()
        for (categoria in listOf(Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER)) {
            val intent = Intent(Intent.ACTION_MAIN).addCategory(categoria)
            runCatching { pm.queryIntentActivities(intent, 0) }.getOrDefault(emptyList()).forEach { ri ->
                val paquete = ri.activityInfo?.packageName ?: return@forEach
                if (paquete != context.packageName) encontradas.putIfAbsent(paquete, ri)
            }
        }
        val tam = (context.resources.displayMetrics.density * 96).toInt().coerceAtLeast(96)
        return encontradas.values.mapNotNull { ri ->
            runCatching {
                val nombre = ri.loadLabel(pm).toString()
                val bitmap = ri.loadIcon(pm).toBitmap(tam, tam)
                val color = runCatching {
                    val muestra = Palette.from(bitmap).maximumColorCount(12).generate()
                    Color(muestra.getVibrantColor(muestra.getDominantColor(0xFF5B6CFF.toInt())))
                }.getOrDefault(AzulViewBox)
                AppTV(ri.activityInfo.packageName, nombre, bitmap.asImageBitmap(), color)
            }.getOrNull()
        }.sortedBy { it.nombre.lowercase() }
    }

    /** La primera vez: favoritas y apps ocultas por defecto. */
    fun prepararPrimeraVez(prefs: Preferencias, apps: List<AppTV>) {
        if (prefs.inicializado) return
        val ocultas = apps.filter { ocultarDeEntrada(it.nombre) }.map { it.paquete }.toSet()
        val instaladas = apps.map { it.paquete }.toSet()
        val favoritas = FAVORITAS_INICIALES.filter { it in instaladas }.toMutableList()
        for (app in apps) {
            if (favoritas.size >= 6) break
            if (app.paquete !in favoritas && app.paquete !in ocultas) favoritas += app.paquete
        }
        prefs.ocultas = ocultas
        prefs.favoritas = favoritas
        prefs.inicializado = true
    }

    /** Cada vez que se cargan las apps: Xiaomi TV y YouTube Music se ocultan solas, salvo que las hayas vuelto a mostrar. */
    fun ocultarNoDeseadas(prefs: Preferencias, apps: List<AppTV>) {
        val mostradas = prefs.mostradas
        val nuevas = apps.filter { ocultarDeEntrada(it.nombre) && it.paquete !in mostradas }.map { it.paquete }.toSet()
        if (nuevas.isEmpty() || prefs.ocultas.containsAll(nuevas)) return
        prefs.ocultas = prefs.ocultas + nuevas
        prefs.favoritas = prefs.favoritas.filter { it !in nuevas }
    }

    fun abrir(context: Context, paquete: String) {
        val pm = context.packageManager
        val intent = pm.getLeanbackLaunchIntentForPackage(paquete) ?: pm.getLaunchIntentForPackage(paquete) ?: return
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    /** Pantalla del sistema de esa app: ahí están «Desinstalar actualizaciones», «Borrar datos» e «Inhabilitar». */
    fun abrirInfoDelSistema(context: Context, paquete: String) {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$paquete"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    /** Abre la búsqueda de ViewBox (no la del TV Box). */
    fun buscarEnViewBox(context: Context) {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("nuvio://search"))
            .setPackage(PAQUETE_VIEWBOX)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }.onFailure { abrir(context, PAQUETE_VIEWBOX) }
    }

    fun abrirAjuste(context: Context, accion: String) {
        runCatching { context.startActivity(Intent(accion).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            .onFailure { abrirAjustesDelSistema(context) }
    }

    fun abrirAjustesDelSistema(context: Context) {
        runCatching { context.startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    fun abrirAccesibilidad(context: Context) {
        runCatching {
            context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    fun botonInicioActivado(context: Context): Boolean {
        val activos = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
        val nuestro = ComponentName(context, BotonInicioService::class.java)
        return activos.split(':').any { ComponentName.unflattenFromString(it) == nuestro }
    }
}
