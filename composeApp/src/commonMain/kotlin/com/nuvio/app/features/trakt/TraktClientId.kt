package com.nuvio.app.features.trakt

/**
 * ViewBox: qué Client ID de Trakt se usa. Si el perfil activo ha puesto uno propio en Ajustes, ese; si no, el que
 * viene dentro de la app. Así cada uno puede usar su propia aplicación de Trakt sin tocar la de los demás.
 */
internal object TraktClientId {

    fun propio(): String = runCatching { TraktSettingsStorage.loadCustomClientId() }.getOrNull()?.trim().orEmpty()

    fun actual(): String = propio().ifBlank { TraktConfig.CLIENT_ID }

    /** El secreto de la app solo vale con su propio Client ID; con uno propio no se manda ninguno. */
    fun secreto(): String = if (propio().isBlank()) TraktConfig.CLIENT_SECRET else ""

    fun vieneConLaApp(): Boolean = TraktConfig.CLIENT_ID.isNotBlank()

    fun guardar(valor: String) {
        TraktSettingsStorage.saveCustomClientId(valor.trim())
        TraktAuthRepository.refrescarCredenciales()
    }
}
