package com.nuvio.app.features.party

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put

internal data class PartyIdentity(
    val deviceId: String,
    val displayName: String,
    val avatarUrl: String?,
    val avatarColor: String?,
    val profileIndex: Int?,
)

/**
 * ViewBox: las llamadas de la sesión «Ver juntos» van al aparato anfitrión por la wifi de casa ([JuntosRed]), no
 * al servidor de Nuvio. Mismos nombres y parámetros, así el resto de la sesión no cambia.
 */
internal object PartyApi {
    val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        encodeDefaults = true
    }

    suspend fun create(identity: PartyIdentity, media: PartyMedia, playback: PartyPlayback?): PartySnapshot =
        JuntosRed.crear(identity, media, playback)

    suspend fun join(code: String, identity: PartyIdentity): PartySnapshot =
        call("watch_party_join", buildJsonObject {
            put("p_code", code)
            putIdentity(identity)
        })

    // Enlazar perfiles entre aparatos era cosa del servidor de Nuvio: en ViewBox no hay.
    @Suppress("UNUSED_PARAMETER")
    suspend fun linkProfile(deviceId: String, profileIndex: Int, memberId: String?): PartySnapshot =
        PartySnapshot(error = "unavailable")

    suspend fun preview(code: String): PartyPreview {
        val body = JuntosRed.rpc("watch_party_preview", buildJsonObject { put("p_code", code) })
        return json.decodeFromString(PartyPreview.serializer(), body)
    }

    suspend fun heartbeat(partyId: String, deviceId: String): PartySnapshot =
        call("watch_party_heartbeat", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
        })

    suspend fun update(partyId: String, deviceId: String, media: PartyMedia?, playback: PartyPlayback?): PartySnapshot =
        call("watch_party_update", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
            media?.let { put("p_media", json.encodeToJsonElement(it)) }
            playback?.let { put("p_playback", json.encodeToJsonElement(it)) }
        })

    suspend fun leave(partyId: String, deviceId: String): PartySnapshot =
        call("watch_party_leave", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
        })

    suspend fun end(partyId: String, deviceId: String): PartySnapshot =
        call("watch_party_end", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
        })

    suspend fun setHostOnly(partyId: String, deviceId: String, hostOnly: Boolean): PartySnapshot =
        call("watch_party_set_host_only", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
            put("p_host_only", hostOnly)
        })

    suspend fun removeMember(partyId: String, deviceId: String, memberId: String): PartySnapshot =
        call("watch_party_remove_member", buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
            put("p_member_id", memberId)
        })

    suspend fun sendMessage(partyId: String, deviceId: String, body: String, clientId: String): PartyChatSendResult {
        val params = buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
            put("p_body", body)
            put("p_client_id", clientId)
        }
        val response = JuntosRed.rpc("watch_party_send_message", params)
        return json.decodeFromString(PartyChatSendResult.serializer(), response)
    }

    suspend fun listMessages(partyId: String, deviceId: String, after: Long?): PartyChatHistory {
        val params = buildJsonObject {
            put("p_party_id", partyId)
            put("p_device_id", deviceId)
            after?.let { put("p_after", it) }
        }
        val response = JuntosRed.rpc("watch_party_list_messages", params)
        return json.decodeFromString(PartyChatHistory.serializer(), response)
    }

    suspend fun clock(): Long =
        JuntosRed.rpc("watch_party_clock", JsonObject(emptyMap())).trim().toLong()

    suspend fun enabled(): Boolean = true

    private suspend fun call(function: String, params: JsonObject): PartySnapshot {
        val body = JuntosRed.rpc(function, params)
        return json.decodeFromString(PartySnapshot.serializer(), body)
    }

    private fun JsonObjectBuilder.putIdentity(identity: PartyIdentity) {
        put("p_device_id", identity.deviceId)
        put("p_display_name", identity.displayName)
        put("p_avatar_url", identity.avatarUrl)
        put("p_avatar_color", identity.avatarColor)
    }
}
