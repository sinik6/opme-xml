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

// Recursos essenciais pré-cacheados no install (app-shell).
const PRECACHE_URLS = [
  './',
  './index.html',
  './main.dart.js',
  './flutter_bootstrap.js',
  './flutter.js',
  './manifest.json',
];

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

  // API e navegação nunca são cacheadas — sempre fresh (evita bundle/shell velho).
  if (request.url.includes('/api/') || request.mode === 'navigate') {
    event.respondWith(fetch(request));
    return;
  }

  // Assets (JS/WASM/CSS/fonts/imagens): cache-first com update em background.
  event.respondWith(
    caches.match(request).then((cached) => {
      const networkFetch = fetch(request).then((response) => {
        // Só cacheia respostas válidas da mesma origem.
        if (response && response.ok && request.url.startsWith(self.location.origin)) {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
        }
        return response;
      });
      return cached || networkFetch;
    }),
  );
});