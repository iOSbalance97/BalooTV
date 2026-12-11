# ViewBox

**Nuvio con prioridad al castellano de España.** App de vídeo para iPhone y iPad (y Android) basada en
[Nuvio](https://github.com/NuvioMedia/NuvioMobile), con el motor de fuentes de [BalooTV](https://github.com/balootvapp/balootv):

- Elige sola la fuente en **castellano** y, dentro, la de **máxima calidad** (4K, HDR, Dolby Vision, mejor audio).
- Aparta el latino y lo que no es del título pedido; el anime va en japonés con subtítulos en castellano.
- En el reproductor, elige la pista de audio de España aunque la latina también diga «spa».
- Todo lo demás es Nuvio: perfiles, temas, catálogos, Trakt, Simkl, MDBList, descargas, servicios, el reproductor MPV con Dolby Vision…

No es oficial ni está afiliada a Nuvio. No trae contenido: reproduce lo que conecta cada usuario.

## Compilar (sin Mac)

Cada cambio en `main` compila la IPA con GitHub Actions y la publica en **Releases** (sin firmar, para SideStore o
LiveContainer). Para Trakt, guarda tu Client ID como secreto `TRAKT_CLIENT_ID` del repositorio y añade
`viewbox://auth/trakt` a las Redirect URI de tu app de Trakt.

## Licencia y créditos

GPL-3.0, como Nuvio. Nuvio © sus autores (versión de partida en `.nuvio-upstream`); motor de castellano de BalooTV
(GPL-3.0). Usa TMDB, Trakt, Simkl, MDBList e IntroDB, que no respaldan ni certifican esta app.
