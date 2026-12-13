package com.nuvio.app.features.addons

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import com.nuvio.app.core.ui.NuvioPrimaryButton
import com.nuvio.app.core.ui.NuvioSurfaceCard
import kotlinx.coroutines.launch

/**
 * ViewBox: pasar las fuentes configuradas de un aparato a otro con un texto (el «código de configuración»).
 *
 * El código son los enlaces de las fuentes que has configurado tú (Torrentio, PeLis, AIOStreams…), uno por línea.
 * Las fuentes de serie sin configurar no van, porque ya vienen en todos los aparatos. Los enlaces llevan dentro tu
 * cuenta de debrid: el código es para tus aparatos, no para dárselo a otra persona.
 *
 * Se pega en otro iPhone desde Complementos, o en la tele desde «Administrar desde teléfono» (la página que abre su QR).
 */
object ViewBoxTraspaso {
    const val CABECERA = "ViewBox · mis fuentes"

    private val ENLACE = Regex("""(?:https?|stremio)://[^\s"'<>]+""", RegexOption.IGNORE_CASE)

    /** El mismo enlace escrito de formas distintas («stremio://», con o sin «/manifest.json») cuenta como uno. */
    fun base(url: String): String =
        url.trim().replaceFirst(Regex("^stremio://", RegexOption.IGNORE_CASE), "https://")
            .removeSuffix("/").removeSuffix("/manifest.json").trimEnd('/').lowercase()

    private fun esDeSerie(url: String): Boolean = VIEWBOX_DEFAULT_ADDONS.any { base(it) == base(url) }

    /** El código con tus fuentes configuradas, o null si no tienes ninguna aparte de las de serie. */
    fun codigo(): String? {
        val propias = AddonRepository.uiState.value.addons
            .map { it.manifestUrl }
            .filterNot(::esDeSerie)
            .distinctBy(::base)
        if (propias.isEmpty()) return null
        return (listOf(CABECERA) + propias).joinToString("\n")
    }

    /** Los enlaces de fuentes que hay en un texto pegado (sin las de serie y sin repetir). */
    fun enlaces(texto: String): List<String> =
        ENLACE.findAll(texto).map { it.value.trimEnd('.', ',', ';', ')') }
            .filterNot(::esDeSerie)
            .distinctBy(::base)
            .toList()

    data class Resumen(val nuevas: Int, val yaEstaban: Int, val fallos: Int)

    /** Añade al perfil las fuentes del texto. Las configuradas ocupan el sitio de la vacía de serie. */
    suspend fun importar(texto: String): Resumen {
        var nuevas = 0
        var yaEstaban = 0
        var fallos = 0
        for (url in enlaces(texto)) {
            if (AddonRepository.uiState.value.addons.any { base(it.manifestUrl) == base(url) }) {
                yaEstaban++
                continue
            }
            when (val resultado = AddonRepository.addAddon(url)) {
                is AddAddonResult.Success -> nuevas++
                is AddAddonResult.TrackingConsentRequired ->
                    if (AddonRepository.installWithTrackingConsent(resultado.manifest) is AddAddonResult.Success) {
                        nuevas++
                    } else {
                        fallos++
                    }
                is AddAddonResult.Error -> fallos++
            }
        }
        return Resumen(nuevas, yaEstaban, fallos)
    }
}

@Composable
internal fun ViewBoxTraspasoCard() {
    val portapapeles = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var mensaje by remember { mutableStateOf<String?>(null) }
    var ocupado by remember { mutableStateOf(false) }

    NuvioSurfaceCard {
        Text(
            text = "Configura tus fuentes en un aparato y pásalas a los demás. «Copiar» guarda tus fuentes configuradas " +
                "en el portapapeles; en el otro iPhone pulsa «Pegar», y en la tele pégalo en la página que abre el QR de " +
                "«Administrar desde teléfono». Lleva tu cuenta de debrid: úsalo solo en tus aparatos.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(modifier = Modifier.height(16.dp))
        NuvioPrimaryButton(
            text = "Copiar mis fuentes",
            enabled = !ocupado,
            onClick = {
                val codigo = ViewBoxTraspaso.codigo()
                mensaje = if (codigo == null) {
                    "Aún no tienes fuentes configuradas aparte de las de serie."
                } else {
                    portapapeles.setText(AnnotatedString(codigo))
                    val n = codigo.lines().size - 1
                    "Copiadas $n ${if (n == 1) "fuente" else "fuentes"}. Pégalas en el otro aparato."
                }
            },
        )
        Spacer(modifier = Modifier.height(12.dp))
        NuvioPrimaryButton(
            text = if (ocupado) "Añadiendo…" else "Pegar de otro aparato",
            enabled = !ocupado,
            onClick = {
                val texto = portapapeles.getText()?.text.orEmpty()
                if (ViewBoxTraspaso.enlaces(texto).isEmpty()) {
                    mensaje = "En el portapapeles no hay fuentes. Copia primero las del otro aparato."
                    return@NuvioPrimaryButton
                }
                ocupado = true
                mensaje = null
                scope.launch {
                    val r = ViewBoxTraspaso.importar(texto)
                    ocupado = false
                    mensaje = buildList {
                        if (r.nuevas > 0) add("${r.nuevas} ${if (r.nuevas == 1) "fuente añadida" else "fuentes añadidas"}")
                        if (r.yaEstaban > 0) add("${r.yaEstaban} ya las tenías")
                        if (r.fallos > 0) add("${r.fallos} no se pudieron añadir (revisa la conexión y vuelve a pegar)")
                    }.joinToString(" · ").ifBlank { "No había nada nuevo que añadir." }
                }
            },
        )
        mensaje?.let {
            Spacer(modifier = Modifier.height(12.dp))
            Text(text = it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface)
        }
    }
}
