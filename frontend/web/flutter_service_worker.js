/*!
 * flutter_service_worker.js — estratégia offline-first customizada.
 *
 * O Flutter 3.50 passou a gerar um service worker que se auto-desregistra
 * (template do SDK), o que desabilita o cache de aplicação. Este arquivo
 * restaura o comportamento offline-first: pré-cache do app-shell e cache-first
 * para os assets, com invalidação byte-a-byte via versão de build.
 *
 * SPEC: .specs/otimizacoes-desempenho-web/SPEC.md (Etapa 1 — cache)
 * PII: NONE — nenhum dado pessoal é processado/cacheado.
 */
'use strict';

// Versão do build (substituída pelo build-web-stable.sh a partir de
// ${FLUTTER_SW_VERSION}). Qualquer mudança força uma nova instalação do SW.
const VERSION = '${FLUTTER_SW_VERSION}';
const CACHE_NAME = `opme-web-${VERSION}`;

// App-shell pré-cacheado no install. A lista é GERADA pelo build-web-stable.sh a
// partir de build/web (somente os arquivos que o build realmente usa: wasm+skwasm
// ou dart2js+canvaskit), evitando baixar o fallback não utilizado.
const PRECACHE_URLS = /*PRECACHE_URLS*/[];

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(PRECACHE_URLS)),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      // Remove caches de versões anteriores.
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter((key) => key.startsWith('opme-web-') && key !== CACHE_NAME)
          .map((key) => caches.delete(key)),
      );
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;

  // Somente GET.
  if (request.method !== 'GET') return;

  // API: nunca cacheada — sempre fresh.
  if (request.url.includes('/api/')) {
    event.respondWith(fetch(request));
    return;
  }

  // Navegação: network-first (shell sempre atual); offline cai no index.html
  // pré-cacheado, permitindo abrir o app sem rede.
  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request).catch(() => caches.match('./index.html').then((r) => r || caches.match('./'))),
    );
    return;
  }

  // Assets: cache-first PURO. O cache é versionado por build (CACHE_NAME), então
  // um hit nunca está obsoleto — não há revalidação em background (que re-baixava
  // ~2,6 MB a cada visita). Misses são buscados e guardados (mesma origem apenas).
  event.respondWith(
    caches.match(request).then((cached) => {
      if (cached) return cached;
      return fetch(request).then((response) => {
        if (response && response.ok && request.url.startsWith(self.location.origin)) {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
        }
        return response;
      });
    }),
  );
});
