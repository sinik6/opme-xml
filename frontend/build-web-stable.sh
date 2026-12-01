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

# Executa o build
flutter clean
flutter "${FLUTTER_FLAGS[@]}"

# Restaura o service worker offline-first (o Flutter 3.50 gera um stub que se
# auto-desregistra). Lê a versão de build do flutter_bootstrap.js gerado e injeta
# no SW customizado, garantindo invalidação byte-a-byte a cada deploy.
SW_SRC="$PROJECT_DIR/web/flutter_service_worker.js"
SW_DST="$PROJECT_DIR/build/web/flutter_service_worker.js"
if [ -f "$SW_SRC" ]; then
  SW_VERSION="$(grep -oE 'serviceWorkerVersion: ?"[0-9]+"' "$PROJECT_DIR/build/web/flutter_bootstrap.js" | head -1 | grep -oE '[0-9]+' || echo 'build')"
  sed "s/\${FLUTTER_SW_VERSION}/${SW_VERSION}/g" "$SW_SRC" > "$SW_DST"
  echo "✅ Service worker offline-first instalado (versão ${SW_VERSION})"
else
  echo "⚠️  web/flutter_service_worker.js não encontrado; mantendo SW do build."
fi

echo "✅ Build concluído em build/web/"