package com.nuvio.app.features.party

import android.os.Build
import java.net.Inet4Address
import java.net.NetworkInterface

/** La IPv4 de la wifi (o del cable) de este móvil: primero wlan/eth, luego cualquier dirección local. */
internal actual fun juntosIpLocal(): String? = runCatching {
    val interfaces = NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
        .filter { it.isUp && !it.isLoopback && !it.isVirtual }
    val ordenadas = interfaces.sortedBy { i ->
        val n = i.name.lowercase()
        when {
            n.startsWith("wlan") -> 0
            n.startsWith("eth") -> 1
            n.startsWith("ap") || n.startsWith("swlan") -> 2
            else -> 3
        }
    }
    ordenadas.asSequence()
        .flatMap { it.inetAddresses.toList().asSequence() }
        .filterIsInstance<Inet4Address>()
        .firstOrNull { !it.isLoopbackAddress && it.isSiteLocalAddress }
        ?.hostAddress
}.getOrNull()

internal actual fun juntosNombreAparato(): String =
    listOfNotNull(Build.MANUFACTURER?.replaceFirstChar { it.uppercase() }, Build.MODEL)
        .joinToString(" ").ifBlank { "Android" }
