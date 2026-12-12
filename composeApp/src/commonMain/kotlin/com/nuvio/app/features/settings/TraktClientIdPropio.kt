package com.nuvio.app.features.settings

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.nuvio.app.features.trakt.TraktClientId

/**
 * ViewBox: para usar una aplicación de Trakt propia en este perfil (la de tu padre, la de un amigo) en lugar de la
 * que viene con la app. Vacío: se usa la de la app.
 */
@Composable
internal fun TraktClientIdPropio(modifier: Modifier = Modifier) {
    var abierto by remember { mutableStateOf(false) }
    var guardado by remember { mutableStateOf(TraktClientId.propio()) }
    var borrador by remember { mutableStateOf(guardado) }
    val conLaApp = TraktClientId.vieneConLaApp()

    Column(
        modifier = modifier
            .clip(RoundedCornerShape(20.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .clickable { abierto = !abierto }
                .padding(horizontal = 18.dp, vertical = 14.dp),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = "Usar mi propia aplicación de Trakt",
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                Text(
                    text = when {
                        guardado.isNotBlank() -> "Usando tu Client ID en este perfil"
                        conLaApp -> "Usando la de ViewBox"
                        else -> "Esta versión no trae ninguna: pon la tuya"
                    },
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Text(
                text = if (abierto) "▲" else "▼",
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        AnimatedVisibility(visible = abierto) {
            Column(
                modifier = Modifier.padding(start = 18.dp, end = 18.dp, bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(
                    text = "Crea tu aplicación en trakt.tv/oauth/applications/new con la dirección de vuelta " +
                        "viewbox://auth/trakt y pega aquí su Client ID. Solo cambia este perfil. Si cambias de " +
                        "aplicación estando conectado, desconecta y vuelve a conectar Trakt.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                OutlinedTextField(
                    value = borrador,
                    onValueChange = { borrador = it.trim() },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    label = { Text("Client ID de Trakt") },
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.75f),
                        unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.42f),
                        focusedContainerColor = MaterialTheme.colorScheme.surface,
                        unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                    ),
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Button(
                        onClick = {
                            TraktClientId.guardar(borrador)
                            guardado = borrador
                        },
                        enabled = borrador != guardado,
                    ) {
                        Text("Guardar")
                    }
                    if (guardado.isNotBlank() && conLaApp) {
                        TextButton(
                            onClick = {
                                TraktClientId.guardar("")
                                guardado = ""
                                borrador = ""
                            },
                        ) {
                            Text("Volver a la de ViewBox")
                        }
                    }
                }
            }
        }
    }
}
