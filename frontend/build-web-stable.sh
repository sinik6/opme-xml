#!/usr/bin/env bash
# Build estável Flutter Web para WSL2 — evita OOM/swap thrashing
# Uso: ./build-web-stable.sh [--wasm] [--watch]

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

WASM=false
WATCH=false

for arg in "$@"; do
    case $arg in
        --wasm) WASM=true ;;
        --watch) WATCH=true ;;
        *) echo "Uso: $0 [--wasm] [--watch]"; exit 1 ;;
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

echo "✅ Build concluído em build/web/"