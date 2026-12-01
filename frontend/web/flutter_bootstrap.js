{{flutter_js}}
{{flutter_build_config}}

// Engine (CanvasKit/skwasm) servida do próprio servidor: sem dependência do CDN
// gstatic.com, funciona offline/rede restrita e é cacheável pelo service worker.
// O SW offline-first é registrado em index.html (o loader do Flutter 3.50 só
// registra SW com `serviceWorkerUrl`, caminho deprecated).
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: "canvaskit/",
  },
});
