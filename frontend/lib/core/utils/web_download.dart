import 'dart:typed_data';

import 'web_download_stub.dart'
    if (dart.library.html) 'web_download_web.dart'
    if (dart.library.js_interop) 'web_download_web.dart' as impl;

export 'web_download_stub.dart'
    if (dart.library.html) 'web_download_web.dart'
    if (dart.library.js_interop) 'web_download_web.dart';

/// Infere o MIME type apropriado pela extensão do arquivo.
String inferDownloadMimeType(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.pdf')) {
    return 'application/pdf';
  }
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (lower.endsWith('.csv')) {
    return 'text/csv;charset=utf-8';
  }
  if (lower.endsWith('.xml')) {
    return 'application/xml';
  }
  if (lower.endsWith('.json')) {
    return 'application/json';
  }
  return 'application/octet-stream';
}

/// Extrai o nome de arquivo do header `Content-Disposition` caso presente.
String extractDownloadFileName(
  Map<String, List<String>> headers, {
  required String fallback,
}) {
  final dispositionList =
      headers['content-disposition'] ?? headers['Content-Disposition'];
  if (dispositionList == null || dispositionList.isEmpty) {
    return fallback;
  }
  final raw = dispositionList.first;
  final utf8Match = RegExp(r"filename\*=UTF-8''([^;\s]+)", caseSensitive: false)
      .firstMatch(raw);
  if (utf8Match != null) {
    return Uri.decodeFull(utf8Match.group(1)!);
  }
  final basicMatch =
      RegExp(r'filename="?([^";]+)"?', caseSensitive: false).firstMatch(raw);
  if (basicMatch != null) {
    return basicMatch.group(1)!.trim();
  }
  return fallback;
}

/// Atalho conveniente para disparar download browser-safe (`PDF`, `XLSX`, `CSV`) sem `dart:io`.
Future<void> downloadBytesInBrowser(
  Uint8List bytes,
  String fileName, {
  String? mimeType,
}) {
  return impl.triggerBrowserDownload(
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType ?? inferDownloadMimeType(fileName),
  );
}
