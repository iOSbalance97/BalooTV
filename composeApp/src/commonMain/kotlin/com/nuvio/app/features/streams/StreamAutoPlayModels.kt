package com.nuvio.app.features.streams

enum class StreamAutoPlayMode {
    /** ViewBox: castellano de España y, dentro, la máxima calidad. */
    CASTELLANO,
    MANUAL,
    FIRST_STREAM,
    REGEX_MATCH,
}

enum class StreamAutoPlaySource {
    ALL_SOURCES,
    INSTALLED_ADDONS_ONLY,
    ENABLED_PLUGINS_ONLY,
}
