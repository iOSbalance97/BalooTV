package com.nuvio.app.features.trakt

internal expect object TraktSettingsStorage {
    fun loadPayload(): String?
    fun savePayload(payload: String)
    fun loadPendingWatchProgressSourcePayload(profileId: Int): String?
    fun savePendingWatchProgressSourcePayload(profileId: Int, payload: String)
    fun clearPendingWatchProgressSourcePayload(profileId: Int)
    /** ViewBox: Client ID de Trakt propio del perfil activo (vacío o null: el que viene con la app). */
    fun loadCustomClientId(): String?
    fun saveCustomClientId(value: String)
}
