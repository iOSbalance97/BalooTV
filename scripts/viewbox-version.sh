# ViewBox: la versión común de las tres apps y adónde se publica. Se carga con «source» desde cualquier carpeta.
raiz="$(git rev-parse --show-toplevel)"
VERSION="$(grep '^MARKETING_VERSION=' "$raiz/iosApp/Configuration/Version.xcconfig" | cut -d= -f2)"
if [ "${VARIANTE:-PRIV}" = "PUBLIC" ]; then
  REPO_DESTINO="${GITHUB_REPOSITORY}"
  ETIQUETA="viewbox-public-${VERSION}-${GITHUB_RUN_NUMBER}"
  TITULO="ViewBox ${VERSION} (PUBLIC)"
  NOTAS="ViewBox ${VERSION} para iPhone, móviles Android y teles Android. Sin ninguna clave dentro: al empezar, pega un código de configuración o pon tus claves de TMDB y Trakt en Ajustes.

- **iPhone y iPad:** ViewBox-PUBLIC-iPhone.ipa (SideStore o LiveContainer).
- **Móvil Android:** ViewBox-PUBLIC-Android.apk (casi todos); ViewBox-PUBLIC-Android-32bits.apk solo si el otro no se instala.
- **Tele Android / Google TV:** ViewBox-PUBLIC-TV.apk
- **Pantalla de inicio del TV Box:** ViewBox-Home.apk (instálala después de la de la tele)

Los archivos van apareciendo según terminan: el del iPhone es el último (unas dos horas)."
else
  REPO_DESTINO="iOSbalance97/ViewBox-privado"
  ETIQUETA="viewbox-${VERSION}-${GITHUB_RUN_NUMBER}"
  TITULO="ViewBox ${VERSION} PRIV (${GITHUB_RUN_NUMBER})"
  NOTAS="ViewBox ${VERSION} PRIV, con tus claves de Trakt y TMDB. Código ${GITHUB_SHA::7}.

- **iPhone y iPad:** ViewBox-PRIV-iPhone.ipa
- **Móvil Android:** ViewBox-PRIV-Android.apk (o -32bits si el otro no se instala)
- **Tele Android / Google TV:** ViewBox-PRIV-TV.apk
- **Pantalla de inicio del TV Box:** ViewBox-Home.apk (instálala después de la de la tele)

Los archivos van apareciendo según terminan: el del iPhone es el último (unas dos horas)."
fi
if [ "${APPS:-todas}" = "tele y Home" ]; then
  TITULO="${TITULO} · tele y Home"
  NOTAS="${NOTAS}

Esta compilación es solo de la tele y ViewBox Home: no lleva iPhone ni móvil Android."
elif [ "${APPS:-todas}" = "solo Home" ]; then
  TITULO="${TITULO} · solo Home"
  NOTAS="ViewBox Home (pantalla de inicio del TV Box), código ${GITHUB_SHA::7}. Esta compilación solo lleva ViewBox-Home.apk."
fi
export VERSION REPO_DESTINO ETIQUETA TITULO NOTAS
