#!/usr/bin/env bash
# Gate de desempenho (Etapa 4): roda Lighthouse contra a URL e falha se os
# thresholds não forem atingidos.
# Uso: scripts/lighthouse-check.sh [URL] ; env: CHROME_PATH, PERF_MIN, A11Y_MIN, BP_MIN, SEO_MIN, TBT_MAX
#
# Lança o Chrome headless por conta própria e conecta o Lighthouse via
# --port (evita o chrome-launcher falhar em WSL e o ERR_ABORTED em perfil frio).
set -euo pipefail

URL="${1:-http://localhost:8080/}"
PERF_MIN="${PERF_MIN:-0.85}"; A11Y_MIN="${A11Y_MIN:-0.95}"
BP_MIN="${BP_MIN:-0.80}";     SEO_MIN="${SEO_MIN:-0.95}"
TBT_MAX="${TBT_MAX:-300}"
PORT="${LH_PORT:-9333}"
OUT="${LH_OUT:-/tmp/lighthouse-report.json}"

CHROME="${CHROME_PATH:-$(ls -d "$HOME"/.agent-browser/browsers/chrome-*/chrome 2>/dev/null | sort -V | tail -1 || true)}"
[ -z "$CHROME" ] && CHROME="$(command -v google-chrome || command -v chromium || true)"
[ -x "$CHROME" ] || { echo "Chrome não encontrado (defina CHROME_PATH)"; exit 2; }

PROFILE="$(mktemp -d)"
"$CHROME" --headless=new --no-sandbox --remote-debugging-port="$PORT" \
  --user-data-dir="$PROFILE" about:blank >/dev/null 2>&1 &
CPID=$!
trap 'kill $CPID 2>/dev/null || true; wait $CPID 2>/dev/null || true; rm -rf "$PROFILE" 2>/dev/null || true' EXIT
sleep 3

npx --yes lighthouse "$URL" --port="$PORT" \
  --only-categories=performance,accessibility,best-practices,seo \
  --output=json --output-path="$OUT" --quiet

python3 - "$OUT" "$PERF_MIN" "$A11Y_MIN" "$BP_MIN" "$SEO_MIN" "$TBT_MAX" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
perf, a11y, bp, seo, tbt = (float(x) for x in sys.argv[2:7])
cats = {k: v['score'] or 0 for k, v in d['categories'].items()}
t = d['audits']['total-blocking-time']['numericValue']
rows = [('performance', cats['performance'], perf), ('accessibility', cats['accessibility'], a11y),
        ('best-practices', cats['best-practices'], bp), ('seo', cats['seo'], seo)]
fail = False
for n, v, m in rows:
    ok = v >= m; fail |= not ok
    print(f"{'OK  ' if ok else 'FAIL'} {n}: {v:.2f} (min {m:.2f})")
ok = t <= tbt; fail |= not ok
print(f"{'OK  ' if ok else 'FAIL'} TBT: {t:.0f} ms (max {tbt:.0f})")
sys.exit(1 if fail else 0)
PY
