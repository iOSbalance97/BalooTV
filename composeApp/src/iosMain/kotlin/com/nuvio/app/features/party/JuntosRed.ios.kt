package com.nuvio.app.features.party

import kotlinx.cinterop.ByteVar
import kotlinx.cinterop.CPointerVar
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.pointed
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.toKString
import kotlinx.cinterop.value
import platform.UIKit.UIDevice
import platform.posix.AF_INET
import platform.posix.INET_ADDRSTRLEN
import platform.darwin.freeifaddrs
import platform.darwin.getifaddrs
import platform.darwin.ifaddrs
import platform.darwin.inet_ntop
import platform.posix.sockaddr_in

/** La IPv4 de la wifi del iPhone (en0); si no hay, la de cualquier otra interfaz local que no sea la interna. */
@OptIn(ExperimentalForeignApi::class)
internal actual fun juntosIpLocal(): String? = memScoped {
    val lista = alloc<CPointerVar<ifaddrs>>()
    if (getifaddrs(lista.ptr) != 0) return@memScoped null
    var wifi: String? = null
    var otra: String? = null
    try {
        var actual = lista.value
        while (actual != null) {
            val ifa = actual.pointed
            val direccion = ifa.ifa_addr
            if (direccion != null && direccion.pointed.sa_family.toInt() == AF_INET) {
                val nombre = ifa.ifa_name?.toKString().orEmpty()
                val sin = direccion.reinterpret<sockaddr_in>().pointed
                val texto = allocArray<ByteVar>(INET_ADDRSTRLEN)
                inet_ntop(AF_INET, sin.sin_addr.ptr, texto, INET_ADDRSTRLEN.toUInt())
                val ip = texto.toKString()
                when {
                    ip.startsWith("127.") || ip.startsWith("169.254.") -> Unit
                    nombre == "en0" -> wifi = ip
                    otra == null && (nombre.startsWith("en") || nombre.startsWith("bridge")) -> otra = ip
                }
            }
            actual = ifa.ifa_next
        }
    } finally {
        freeifaddrs(lista.value)
    }
    wifi ?: otra
}

internal actual fun juntosNombreAparato(): String = UIDevice.currentDevice.name.ifBlank { "iPhone" }
