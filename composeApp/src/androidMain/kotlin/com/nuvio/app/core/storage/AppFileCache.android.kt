package com.nuvio.app.core.storage

import android.content.Context
import java.io.File

internal actual object AppFileCache {
    private const val directoryName = "nuvio_file_cache"

    @Volatile
    private var root: File? = null

    // ViewBox: sus ajustes ("viewbox/…") van a una carpeta que Android no vacía, no a la caché.
    @Volatile
    private var persistente: File? = null

    fun initialize(context: Context) {
        root = context.cacheDir.resolve(directoryName)
        persistente = context.filesDir.resolve(directoryName)
    }

    private fun base(path: String): File? = if (path.startsWith("viewbox/")) persistente else root

    actual fun read(path: String): String? {
        // Si ya está en la carpeta persistente, manda (aunque esté vacío); si no, lo que hubiera en la caché antes.
        val archivo = base(path)?.resolve(path)?.takeIf { it.isFile } ?: root?.resolve(path) ?: return null
        return archivo.takeIf { it.isFile && it.length() > 0L }?.let { runCatching { it.readText() }.getOrNull() }
    }

    actual fun write(path: String, payload: String) {
        val target = base(path)?.resolve(path) ?: return
        val directory = target.parentFile ?: return
        directory.mkdirs()
        val temporary = directory.resolve(".${target.name}.tmp")
        temporary.writeText(payload)
        if (!temporary.renameTo(target)) {
            temporary.copyTo(target, overwrite = true)
            temporary.delete()
        }
    }
}
