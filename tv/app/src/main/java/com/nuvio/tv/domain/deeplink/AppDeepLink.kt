package com.nuvio.tv.domain.deeplink

sealed interface AppDeepLink {
    data class Meta(
        val type: String,
        val id: String
    ) : AppDeepLink

    data class AddonInstall(
        val manifestUrl: String
    ) : AppDeepLink

    data class Party(
        val code: String
    ) : AppDeepLink

    /** Abre la búsqueda de ViewBox (la usa el botón «Buscar en ViewBox» de ViewBox Home). */
    data object Search : AppDeepLink
}
