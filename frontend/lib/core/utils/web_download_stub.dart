import 'dart:typed_data';

/// Callback opcional para inspeção determinística em testes VM (`flutter test`).
typedef BrowserDownloadCapture = void Function(
  Uint8List bytes,
  String fileName,
  String? mimeType,
);

BrowserDownloadCapture? debugBrowserDownloadCapture;

/// Implementação stub segura (sem `dart:io`) para ambiente de testes VM.
Future<void> triggerBrowserDownload({
  required Uint8List bytes,
  required String fileName,
  String? mimeType,
}) async {
  debugBrowserDownloadCapture?.call(bytes, fileName, mimeType);
}
