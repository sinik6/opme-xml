#!/usr/bin/env bash
# Build estável Flutter Web para WSL2 — evita OOM/swap thrashing
# Uso: ./build-web-stable.sh [--js] [--watch]
# Padrão: dart2wasm (skwasm) com fallback automático para dart2js/canvaskit
# (o flutter_bootstrap.js emite os dois builds; o browser escolhe o compatível).

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

WASM=true
WATCH=false

for arg in "$@"; do
    case $arg in
        --wasm) WASM=true ;;
        --js) WASM=false ;;
        --watch) WATCH=true ;;
        *) echo "Uso: $0 [--wasm|--js] [--watch]"; exit 1 ;;
    esac
done

# Mata processos dart órfãos de builds anteriores
echo "🧹 Limpando processos dart órfãos..."
pkill -f dart 2>/dev/null || true
sleep 1

# Limita heap do Dart VM (~4 GB) e desliga source-maps pesados
export DART_VM_OPTIONS="--old_gen_heap_size=4096"

# Flags base
FLUTTER_FLAGS=(build web --no-source-maps --dart-define=FLUTTER_WEB_USE_SKIA=true)

if $WASM; then
    FLUTTER_FLAGS+=(--wasm)
    echo "🔨 Build de PRODUÇÃO (Wasm) — usa mais RAM, aguarde..."
else
    echo "🔨 Build de TESTE (dart2js) — otimizado para velocidade..."
fi

if $WATCH; then
    FLUTTER_FLAGS+=(--watch)
    echo "👀 Modo watch ativado — recomenda-se rodar 'flutter clean' manual periodicamente"
fi

# Executa o build.
# NÃO usa `flutter clean`: ele apaga build/web e o bind mount do container nginx
# fica com inode obsoleto (403 até reiniciar). Limpa-se só o CONTEÚDO do diretório.
mkdir -p build/web
find build/web -mindepth 1 -delete 2>/dev/null || true
flutter "${FLUTTER_FLAGS[@]}"

# Valida que o build emitiu o alvo esperado (wasm por padrão).
if $WASM && ! grep -q '"compileTarget":"dart2wasm"' build/web/flutter_bootstrap.js; then
  echo "❌ Build wasm solicitado, mas buildConfig não contém dart2wasm"; exit 1
fi

# SEC-01: remove artefatos desnecessários/símbolos de debug do bundle público
rm -f build/web/assets/NOTICES build/web/canvaskit/*.symbols build/web/flutter.js.map

# SEC-03: pré-compressão gzip nível 9 para nginx gzip_static (zero CPU em runtime)
find build/web -type f \( -name '*.wasm' -o -name '*.js' -o -name '*.mjs' -o -name '*.css' -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.svg' \) \
  ! -name 'flutter_service_worker.js' -exec gzip -9 -k -f {} +
echo "✅ Assets pré-comprimidos (gzip -9) e NOTICES/*.symbols removidos"

# Restaura o service worker offline-first (o Flutter 3.50 gera um stub que se
# auto-desregistra). Versão = hash do conteúdo do bundle (invalida a cada deploy)
# e lista de pré-cache gerada a partir dos arquivos realmente usados.
SW_SRC="$PROJECT_DIR/web/flutter_service_worker.js"
SW_DST="$PROJECT_DIR/build/web/flutter_service_worker.js"
if [ -f "$SW_SRC" ]; then
  cd build/web
  SW_VERSION="$(cat main.dart.wasm main.dart.js flutter_bootstrap.js "$SW_SRC" 2>/dev/null | sha256sum | cut -c1-12)"
  if $WASM; then
    ENGINE="canvaskit/skwasm.js canvaskit/skwasm.wasm main.dart.wasm main.dart.mjs"
  else
    ENGINE="canvaskit/canvaskit.js canvaskit/canvaskit.wasm main.dart.js"
  fi
  PRECACHE="$(python3 - $ENGINE <<'PY'
import json, os, sys
files = ['./', 'index.html', 'flutter_bootstrap.js', 'flutter.js', 'manifest.json',
         'favicon.png', 'assets/AssetManifest.bin.json', 'assets/FontManifest.json'] + sys.argv[1:]
for root, _, names in [w for d in ('assets/fonts', 'assets/assets/fonts') for w in os.walk(d)]:
    files += [os.path.join(root, n) for n in sorted(names)]
files = [f if f == './' else './' + f for f in files if f == './' or os.path.exists(f)]
print(json.dumps(files))
PY
)"
  cd "$PROJECT_DIR"
  sed -e "s/\${FLUTTER_SW_VERSION}/${SW_VERSION}/g" \
      -e "s|/\*PRECACHE_URLS\*/\[\]|${PRECACHE}|" "$SW_SRC" > "$SW_DST"
  echo "✅ Service worker offline-first instalado (versão ${SW_VERSION})"
else
  echo "⚠️  web/flutter_service_worker.js não encontrado; mantendo SW do build."
fi

echo "✅ Build concluído em build/web/"
