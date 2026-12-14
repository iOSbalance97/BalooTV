#!/usr/bin/env bash
# ViewBox: sube archivos a la versión (release) común de esta compilación. Las tres apps (iPhone, móviles Android
# y tele) se compilan en paralelo y cada una añade lo suyo a la misma versión: la primera que termina la crea.
# Uso: viewbox-publicar.sh <repositorio> <etiqueta> <título> <notas> <archivo>...
set -euo pipefail
repo="$1"; etiqueta="$2"; titulo="$3"; notas="$4"; shift 4
for intento in 1 2 3 4 5; do
  if gh release view "$etiqueta" --repo "$repo" >/dev/null 2>&1; then
    break
  fi
  if gh release create "$etiqueta" --repo "$repo" --title "$titulo" --notes "$notas" --latest; then
    break
  fi
  # Otra compilación la estaba creando a la vez: se espera un poco y se vuelve a mirar.
  sleep $((intento * 5))
done
gh release upload "$etiqueta" "$@" --repo "$repo" --clobber
echo "Subido a $repo · $etiqueta: $*"
