import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Callback mantido com mesma assinatura do stub para paridade de API.
typedef BrowserDownloadCapture = void Function(
  Uint8List bytes,
  String fileName,
  String? mimeType,
);

BrowserDownloadCapture? debugBrowserDownloadCapture;

/// Dispara download de bytes (`PDF`, `XLSX`, `CSV`) diretamente no navegador via Blob URL.
///
/// Compatível com Flutter 3.x Web (`dart2js` e `dart2wasm`) sem `dart:io`.
Future<void> triggerBrowserDownload({
  required Uint8List bytes,
  required String fileName,
  String? mimeType,
}) async {
  debugBrowserDownloadCapture?.call(bytes, fileName, mimeType);

  final resolvedType = mimeType ?? _defaultMimeType(fileName);
  final blobParts = <JSAny>[bytes.toJS].toJS;
  final blob = web.Blob(blobParts, web.BlobPropertyBag(type: resolvedType));
  final objectUrl = web.URL.createObjectURL(blob);

  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = objectUrl
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();

  Future<void>.delayed(const Duration(seconds: 1), () {
    web.URL.revokeObjectURL(objectUrl);
  });
}

String _defaultMimeType(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (lower.endsWith('.csv')) return 'text/csv;charset=utf-8';
  return 'application/octet-stream';
}
