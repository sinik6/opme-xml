#!/usr/bin/env bash
# Gate de desempenho (Etapa 4 / EC-05): roda Lighthouse RUNS vezes contra a URL,
# calcula a mediana das métricas e falha se algum threshold não for atingido.
# Uso: scripts/lighthouse-check.sh [URL]
# Env: CHROME_PATH, RUNS (default 1 local; 3 no CI), PERF_MIN, A11Y_MIN, BP_MIN,
#      SEO_MIN, TBT_MAX, LCP_MAX
set -euo pipefail

URL="${1:-http://localhost:8080/}"
RUNS="${RUNS:-1}"
PERF_MIN="${PERF_MIN:-0.85}"; A11Y_MIN="${A11Y_MIN:-0.95}"
BP_MIN="${BP_MIN:-0.80}";     SEO_MIN="${SEO_MIN:-0.95}"
TBT_MAX="${TBT_MAX:-300}";    LCP_MAX="${LCP_MAX:-2500}"
PORT="${LH_PORT:-9333}"
OUT="${LH_OUT:-/tmp/lighthouse-report.json}"

CHROME="${CHROME_PATH:-$(ls -d "$HOME"/.agent-browser/browsers/chrome-*/chrome 2>/dev/null | sort -V | tail -1 || true)}"
[ -z "$CHROME" ] && CHROME="$(command -v google-chrome || command -v chromium || true)"
[ -x "$CHROME" ] || { echo "Chrome não encontrado (defina CHROME_PATH)"; exit 2; }

PROFILE="$(mktemp -d)"
RUN_DIR="$(mktemp -d)"
"$CHROME" --headless=new --no-sandbox --remote-debugging-port="$PORT" \
  --user-data-dir="$PROFILE" about:blank >/dev/null 2>&1 &
CPID=$!
trap 'kill $CPID 2>/dev/null || true; wait $CPID 2>/dev/null || true; rm -rf "$PROFILE" "$RUN_DIR" 2>/dev/null || true' EXIT
sleep 3

FILES=()
for i in $(seq 1 "$RUNS"); do
  F="$RUN_DIR/run_${i}.json"
  npx --yes lighthouse "$URL" --port="$PORT" \
    --only-categories=performance,accessibility,best-practices,seo \
    --output=json --output-path="$F" --quiet
  FILES+=("$F")
done
cp "${FILES[$((RUNS-1))]}" "$OUT"

python3 - "$PERF_MIN" "$A11Y_MIN" "$BP_MIN" "$SEO_MIN" "$TBT_MAX" "$LCP_MAX" "${FILES[@]}" <<'PY'
import json, statistics, sys
perf_m, a11y_m, bp_m, seo_m, tbt_m, lcp_m = (float(x) for x in sys.argv[1:7])
reports = [json.load(open(p)) for p in sys.argv[7:]]

def med(fn):
    return statistics.median(fn(r) for r in reports)

perf = med(lambda r: r['categories']['performance']['score'] or 0)
a11y = med(lambda r: r['categories']['accessibility']['score'] or 0)
bp   = med(lambda r: r['categories']['best-practices']['score'] or 0)
seo  = med(lambda r: r['categories']['seo']['score'] or 0)
tbt  = med(lambda r: r['audits']['total-blocking-time']['numericValue'])
lcp  = med(lambda r: r['audits']['largest-contentful-paint']['numericValue'])

print(f"Lighthouse median ({len(reports)} run(s)):")
fail = False
for name, val, lim in [('performance', perf, perf_m), ('accessibility', a11y, a11y_m),
                       ('best-practices', bp, bp_m), ('seo', seo, seo_m)]:
    ok = val >= lim; fail |= not ok
    print(f"{'OK  ' if ok else 'FAIL'} {name}: {val:.2f} (min {lim:.2f})")
for name, val, lim in [('TBT', tbt, tbt_m), ('LCP', lcp, lcp_m)]:
    ok = val <= lim; fail |= not ok
    print(f"{'OK  ' if ok else 'FAIL'} {name}: {val:.0f} ms (max {lim:.0f})")
sys.exit(1 if fail else 0)
PY
