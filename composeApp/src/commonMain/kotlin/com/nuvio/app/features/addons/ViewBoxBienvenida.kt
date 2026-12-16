package com.nuvio.app.features.addons

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.nuvio.app.core.storage.AppFileCache
import com.nuvio.app.core.ui.NuvioPrimaryButton
import kotlinx.coroutines.launch
import nuvio.composeapp.generated.resources.Res
import nuvio.composeapp.generated.resources.viewbox_cubo
import org.jetbrains.compose.resources.painterResource

/** ViewBox: la bienvenida sale una sola vez, en una instalación nueva, antes de crear el primer perfil. */
object ViewBoxBienvenida {
    private const val RUTA = "viewbox/bienvenida_hecha.txt"

    fun hecha(): Boolean = runCatching { AppFileCache.read(RUTA) }.getOrNull()?.isNotBlank() == true

    fun marcarHecha() {
        runCatching { AppFileCache.write(RUTA, "1") }
    }
}

/**
 * «¿Ya tienes ViewBox en otro aparato?»: pegando el código de configuración se crean los perfiles con sus fuentes,
 * claves y ajustes, y se salta el resto de la configuración inicial. Si no, se empieza desde cero creando el perfil.
 */
@Composable
fun ViewBoxBienvenidaScreen(
    onTerminar: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val portapapeles = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var mensaje by remember { mutableStateOf<String?>(null) }
    var ocupado by remember { mutableStateOf(false) }
    var aplicado by remember { mutableStateOf(false) }

    Column(
        modifier = modifier.verticalScroll(rememberScrollState()).padding(horizontal = 28.dp, vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Spacer(modifier = Modifier.height(48.dp))
        Image(
            painter = painterResource(Res.drawable.viewbox_cubo),
            contentDescription = null,
            contentScale = ContentScale.Fit,
            modifier = Modifier.size(140.dp),
        )
        Spacer(modifier = Modifier.height(20.dp))
        Text(
            text = "Bienvenido a ViewBox",
            style = MaterialTheme.typography.headlineSmall,
            color = MaterialTheme.colorScheme.onSurface,
            textAlign = TextAlign.Center,
        )
        Spacer(modifier = Modifier.height(12.dp))
        Text(
            text = "¿Ya tienes ViewBox configurado en otro aparato? En él, ve a Ajustes › Configurar otro dispositivo y pulsa «Copiar mi configuración». " +
                "Luego vuelve aquí y pulsa «Pegar»: se crean tus perfiles con sus fuentes, claves y ajustes.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.widthIn(max = 460.dp),
        )
        // En un móvil Android: lo que se ha detectado y la calidad que se ha puesto (se cambia en Ajustes › Reproducción).
        com.nuvio.app.features.castellano.ViewBoxAparato.recomendacion?.let { r ->
            Spacer(modifier = Modifier.height(12.dp))
            Text(
                text = "Este móvil: " + com.nuvio.app.features.castellano.ViewBoxAparato.describir(r) +
                    " Puedes cambiarlo en Ajustes › Reproducción.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 460.dp),
            )
        }
        Spacer(modifier = Modifier.height(28.dp))
        Column(modifier = Modifier.widthIn(max = 420.dp).fillMaxWidth()) {
            if (!aplicado) {
                NuvioPrimaryButton(
                    text = if (ocupado) "Aplicando…" else "Pegar configuración",
                    enabled = !ocupado,
                    onClick = {
                        val configuracion = ViewBoxTraspaso.leer(portapapeles.getText()?.text.orEmpty())
                        if (configuracion == null || configuracion.perfiles.all { it.nombre.isBlank() }) {
                            mensaje = "No hay ninguna configuración copiada. Cópiala primero en el otro aparato."
                            return@NuvioPrimaryButton
                        }
                        ocupado = true
                        mensaje = null
                        scope.launch {
                            val resumen = runCatching { ViewBoxTraspaso.importar(configuracion) }.getOrNull()
                            ocupado = false
                            if (resumen != null && resumen.perfiles > 0) {
                                aplicado = true
                                mensaje = ViewBoxTraspaso.describir(resumen) +
                                    ". Al entrar, conecta Trakt en cada perfil desde Ajustes."
                            } else {
                                mensaje = "No se pudo aplicar. Vuelve a copiarla e inténtalo otra vez."
                            }
                        }
                    },
                )
            } else {
                NuvioPrimaryButton(text = "Continuar", onClick = onTerminar)
            }
            mensaje?.let {
                Spacer(modifier = Modifier.height(14.dp))
                Text(
                    text = it,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            if (!aplicado) {
                Spacer(modifier = Modifier.height(8.dp))
                TextButton(onClick = onTerminar, enabled = !ocupado, modifier = Modifier.fillMaxWidth()) {
                    Text("Empezar desde cero")
                }
                // ViewBox: Xperience no viene dentro; aquí se avisa y se lleva a su web.
                Spacer(modifier = Modifier.height(20.dp))
                ViewBoxXperienceAviso()
            }
        }
    }
}
