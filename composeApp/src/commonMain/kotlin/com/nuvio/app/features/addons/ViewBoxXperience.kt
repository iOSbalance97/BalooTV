package com.nuvio.app.features.addons

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nuvio.app.core.ui.NuvioPrimaryButton
import com.nuvio.app.core.ui.NuvioSurfaceCard
import kotlinx.coroutines.launch

/**
 * ViewBox: Xperience es un catálogo adicional que no puede venir dentro de ViewBox (cada persona tiene su propio
 * enlace). Aquí se explica cómo configurarlo y se añade pegando el enlace que da su web. La tarjeta desaparece en
 * cuanto el perfil tiene una fuente de Xperience.
 */
internal object ViewBoxXperience {
    const val WEB = "https://xperience-app.com/"
    const val TEXTO = "Xperience es un catálogo adicional que no se ha podido incluir en ViewBox. Si lo quieres, " +
        "tendrás que configurarlo tú aparte:"
    const val PASOS = "1. Pulsa «Crear mi configuración» y móntala en su web.\n" +
        "2. Copia el enlace que te da (termina en /manifest.json).\n" +
        "3. Vuelve aquí y pulsa «Pegar mi enlace».\n" +
        "Para los streams, Xperience pide su suscripción y tu propia cuenta de debrid."

    fun esXperience(url: String): Boolean = url.contains("xperience-app.com", ignoreCase = true)

    /** El enlace de Xperience del texto copiado, si lo hay. */
    fun enlaceDe(texto: String): String? =
        Regex("""https?://[^\s"'<>]*xperience-app\.com/[^\s"'<>]+""", RegexOption.IGNORE_CASE)
            .find(texto)?.value?.trimEnd('.', ',', ';', ')')
}

/** En Fuentes: explicación, «Crear mi configuración» y «Pegar mi enlace». */
@Composable
internal fun ViewBoxXperienceCard() {
    val estado by AddonRepository.uiState.collectAsStateWithLifecycle()
    if (estado.addons.any { ViewBoxXperience.esXperience(it.manifestUrl) }) return
    val web = LocalUriHandler.current
    val portapapeles = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var mensaje by remember { mutableStateOf<String?>(null) }
    var ocupado by remember { mutableStateOf(false) }

    NuvioSurfaceCard {
        Text(text = ViewBoxXperience.TEXTO, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface)
        Spacer(modifier = Modifier.height(8.dp))
        Text(text = ViewBoxXperience.PASOS, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(modifier = Modifier.height(16.dp))
        NuvioPrimaryButton(
            text = "Crear mi configuración",
            onClick = { runCatching { web.openUri(ViewBoxXperience.WEB) } },
        )
        Spacer(modifier = Modifier.height(12.dp))
        NuvioPrimaryButton(
            text = if (ocupado) "Añadiendo…" else "Pegar mi enlace",
            enabled = !ocupado,
            onClick = {
                val enlace = ViewBoxXperience.enlaceDe(portapapeles.getText()?.text.orEmpty())
                if (enlace == null) {
                    mensaje = "No hay ningún enlace de Xperience copiado. Cópialo en su web y vuelve a pulsar."
                    return@NuvioPrimaryButton
                }
                ocupado = true
                mensaje = null
                scope.launch {
                    val resultado = runCatching { AddonRepository.addAddon(enlace) }.getOrNull()
                    ocupado = false
                    mensaje = when (resultado) {
                        is AddAddonResult.Success -> "Xperience añadido. Sus catálogos ya salen en Inicio."
                        is AddAddonResult.TrackingConsentRequired -> "Xperience pide permiso para el seguimiento: acéptalo en la lista de fuentes."
                        is AddAddonResult.Error -> "No se pudo añadir: ${resultado.message}"
                        null -> "No se pudo añadir. Comprueba el enlace y vuelve a intentarlo."
                    }
                }
            },
        )
        mensaje?.let {
            Spacer(modifier = Modifier.height(12.dp))
            Text(text = it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface)
        }
    }
}

/** En la bienvenida: el aviso y el acceso a su web; el enlace se pega luego en Fuentes. */
@Composable
internal fun ViewBoxXperienceAviso() {
    val web = LocalUriHandler.current
    Text(
        text = ViewBoxXperience.TEXTO + " créalo en su web y luego pega tu enlace en Ajustes › Fuentes.",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth(),
    )
    TextButton(onClick = { runCatching { web.openUri(ViewBoxXperience.WEB) } }, modifier = Modifier.fillMaxWidth()) {
        Text("Configurar Xperience")
    }
}
