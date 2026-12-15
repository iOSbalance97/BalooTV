package com.viewbox.home

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent

/**
 * Google TV no deja elegir otra pantalla de inicio. Este servicio de accesibilidad:
 *  - cambia el botón de inicio del mando para que abra ViewBox Home,
 *  - abre ViewBox Home al encender el TV Box,
 *  - y, si está activado en Ajustes, la abre cuando aparece la pantalla de Google TV al salir de una app.
 * No lee el contenido de la pantalla: solo mira el botón de inicio y qué app se abre.
 */
class BotonInicioService : AccessibilityService() {

    companion object {
        /** El servicio activo (si está activado en Accesibilidad). */
        @Volatile
        var instancia: BotonInicioService? = null
            private set

        /** Hora (System.currentTimeMillis) a la que se apagará el TV Box, o 0 si no hay temporizador. */
        @Volatile
        var finApagado: Long = 0L
            private set
    }

    private val manejador = Handler(Looper.getMainLooper())
    private val apagar = Runnable {
        finApagado = 0L
        dormir()
    }

    /** Programa el apagado dentro de [minutos]; 0 lo cancela. */
    fun apagarEn(minutos: Int) {
        manejador.removeCallbacks(apagar)
        if (minutos <= 0) {
            finApagado = 0L
            return
        }
        finApagado = System.currentTimeMillis() + minutos * 60_000L
        manejador.postDelayed(apagar, minutos * 60_000L)
    }

    fun apagarAhora() {
        manejador.removeCallbacks(apagar)
        finApagado = 0L
        dormir()
    }

    /** Pone el TV Box en reposo (y la tele se apaga con él si tiene HDMI-CEC). */
    private fun dormir() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }
    }

    private val pantallasGoogleTv = setOf(
        "com.google.android.apps.tv.launcherx",
        "com.google.android.tvlauncher",
        "com.android.tv.launcher"
    )
    private var ultimaApertura = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        instancia = this
        serviceInfo = serviceInfo?.apply {
            flags = flags or AccessibilityServiceInfo.FLAG_REQUEST_FILTER_KEY_EVENTS
        }
        // Recién encendido el TV Box: que lo primero que se vea sea ViewBox Home.
        if (SystemClock.elapsedRealtime() < 5 * 60_000L) abrirInicio()
    }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_HOME) return false
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) abrirInicio()
        return true
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val paquete = event.packageName?.toString() ?: return
        if (paquete in pantallasGoogleTv && Preferencias(this).sustituirGoogleTv) abrirInicio()
    }

    override fun onInterrupt() = Unit

    override fun onDestroy() {
        manejador.removeCallbacks(apagar)
        finApagado = 0L
        if (instancia === this) instancia = null
        super.onDestroy()
    }

    private fun abrirInicio() {
        val ahora = SystemClock.elapsedRealtime()
        if (ahora - ultimaApertura < 700) return
        ultimaApertura = ahora
        val intent = Intent(this, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        ).putExtra(MainActivity.EXTRA_INICIO, true)
        runCatching { startActivity(intent) }
    }
}
