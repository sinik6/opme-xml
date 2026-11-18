import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/utils/web_download.dart';
import 'package:opme_frontend/features/relatorios/domain/entities/relatorio_exportacao.dart';
import 'package:opme_frontend/features/relatorios/domain/repositories/relatorio_repository.dart';

final relatorioRepositoryProvider = Provider<RelatorioRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return RelatorioRepositoryImpl(apiClient);
});

class RelatorioRepositoryImpl implements RelatorioRepository {
  final ApiClient _apiClient;

  RelatorioRepositoryImpl(this._apiClient);

  @override
  Future<Either<String, RelatorioExportacao>> criarRelatorio({
    required RelatorioTipo tipo,
    required RelatorioFormato formato,
    required Map<String, dynamic> filtros,
    required String unidadeId,
  }) async {
    try {
      final response = await _apiClient.createRelatorio(
        tipo: tipo.value,
        formato: formato.value,
        filtros: filtros,
        unidadeId: unidadeId,
      );
      return Right(RelatorioExportacao.fromJson(response));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, List<RelatorioExportacao>>> listarRelatorios({
    int page = 1,
    int pageSize = 50,
    String? cursor,
    RelatorioTipo? tipo,
    RelatorioFormato? formato,
    RelatorioStatus? status,
    String? unidadeId,
  }) async {
    final res = await listarRelatoriosPaginado(
      cursor: cursor,
      pageSize: pageSize,
      tipo: tipo,
      formato: formato,
      status: status,
      unidadeId: unidadeId,
    );
    return res.map((paginated) => paginated.items);
  }

  @override
  Future<Either<String, PaginatedRelatorios>> listarRelatoriosPaginado({
    String? cursor,
    int pageSize = 50,
    RelatorioTipo? tipo,
    RelatorioFormato? formato,
    RelatorioStatus? status,
    Object? unidadeId,
  }) async {
    try {
      final response = await _apiClient.getRelatorios(
        cursor: cursor,
        pageSize: pageSize,
        tipo: tipo?.value,
        formato: formato?.value,
        status: status?.value,
        unidadeId: unidadeId,
      );
      final rawList = response['results'] as List? ?? const [];
      final results = rawList
          .whereType<Map>()
          .map((json) => RelatorioExportacao.fromJson(
                Map<String, dynamic>.from(json),
              ))
          .toList();
      final nextCursor = response['next_cursor'] as String? ??
          ApiClient.extractCursor(response['next']);
      final rawCount = response['count'];
      final parsedCount = rawCount is int
          ? rawCount
          : (rawCount != null ? int.tryParse(rawCount.toString()) : null);
      return Right(
        PaginatedRelatorios(
          items: results,
          nextCursor: nextCursor,
          totalCount: parsedCount,
        ),
      );
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, RelatorioExportacao>> obterRelatorio(String id) async {
    try {
      final response = await _apiClient.getRelatorio(id);
      return Right(RelatorioExportacao.fromJson(response));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, RelatorioPreview>> previewRelatorio(String id) async {
    try {
      final response = await _apiClient.getRelatorioPreview(id);
      return Right(RelatorioPreview.fromJson(response));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, Uint8List>> downloadRelatorio(String id) async {
    try {
      final response = await _apiClient.downloadRelatorio(id);
      final rawBytes = response.data ?? const <int>[];
      return Right(Uint8List.fromList(rawBytes));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, RelatorioDownloadFile>> downloadRelatorioArquivo(
    RelatorioExportacao relatorio,
  ) async {
    try {
      final response = await _apiClient.downloadRelatorio(relatorio.id);
      final rawBytes = response.data ?? const <int>[];
      final bytes = Uint8List.fromList(rawBytes);

      final fallbackName = relatorio.nomeArquivoSugerido;
      var fileName = extractDownloadFileName(
        response.headers.map,
        fallback: fallbackName,
      );
      final expectedExt = '.${relatorio.extensaoArquivo}';
      if (!fileName.toLowerCase().endsWith(expectedExt)) {
        // Caso o header venha sem extensão coerente, garante extensão correta (.pdf/.xlsx/.csv)
        final dotIdx = fileName.lastIndexOf('.');
        final stem = dotIdx > 0 ? fileName.substring(0, dotIdx) : fileName;
        fileName = '$stem$expectedExt';
      }

      final headerContentType = response.headers.value('content-type');
      final mimeType = (headerContentType != null &&
              headerContentType.trim().isNotEmpty &&
              !headerContentType.contains('octet-stream'))
          ? headerContentType.trim()
          : inferDownloadMimeType(fileName);

      return Right(
        RelatorioDownloadFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
        ),
      );
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, List<FiltroSalvo>>> listarFiltrosSalvos({
    int page = 1,
    int pageSize = 50,
    String? cursor,
    String? endpoint,
    bool? compartilhado,
  }) async {
    try {
      final response = await _apiClient.getFiltrosSalvos(
        cursor: cursor,
        page: page,
        pageSize: pageSize,
        endpoint: endpoint,
        compartilhado: compartilhado,
      );
      final rawList = response['results'] as List? ?? const [];
      final results = rawList
          .whereType<Map>()
          .map((json) => FiltroSalvo.fromJson(Map<String, dynamic>.from(json)))
          .toList();
      return Right(results);
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, FiltroSalvo>> criarFiltroSalvo({
    required String nome,
    required String endpoint,
    required Map<String, dynamic> parametros,
    String? descricao,
    bool compartilhado = false,
  }) async {
    try {
      final response = await _apiClient.createFiltroSalvo(
        nome: nome,
        endpoint: endpoint,
        parametros: parametros,
        descricao: descricao,
        compartilhado: compartilhado,
      );
      return Right(FiltroSalvo.fromJson(response));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, FiltroSalvo>> atualizarFiltroSalvo({
    required String id,
    required Map<String, dynamic> data,
  }) async {
    try {
      final response = await _apiClient.updateFiltroSalvo(id, data);
      return Right(FiltroSalvo.fromJson(response));
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  @override
  Future<Either<String, void>> deletarFiltroSalvo(String id) async {
    try {
      await _apiClient.deleteFiltroSalvo(id);
      return const Right(null);
    } on DioException catch (e) {
      return Left(_handleError(e));
    } catch (e) {
      return Left('Erro inesperado: $e');
    }
  }

  String _handleError(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      final error = data['error'];
      if (error is Map) {
        final message = error['message']?.toString().trim() ?? '';
        final details = error['details'];
        final detailSummary = _formatErrorDetails(details);
        if (detailSummary.isNotEmpty) {
          if (message.isNotEmpty &&
              message != 'Erro na requisição' &&
              message != 'Erro de validação' &&
              !detailSummary.contains(message)) {
            return '$message: $detailSummary';
          }
          return detailSummary;
        }
        if (message.isNotEmpty) {
          return message;
        }
      }
    }
    return ApiClient.extractErrorMessage(
      e,
      fallback: 'Erro de comunicação ao processar relatório.',
    );
  }

  String _formatErrorDetails(dynamic details) {
    if (details == null) return '';
    if (details is String) return details.trim();
    if (details is List) {
      final items = details
          .map((item) => item?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      return items.join('; ');
    }
    if (details is Map) {
      final parts = <String>[];
      for (final entry in details.entries) {
        final key = entry.key.toString().trim();
        final rawVal = entry.value;
        String valText;
        if (rawVal is List) {
          valText = rawVal
              .map((v) => v?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .join(', ');
        } else if (rawVal is Map) {
          valText = _formatErrorDetails(rawVal);
        } else {
          valText = rawVal?.toString().trim() ?? '';
        }
        if (valText.isEmpty) continue;
        if (key == 'non_field_errors' || key == 'detail') {
          parts.add(valText);
        } else {
          parts.add('$key: $valText');
        }
      }
      return parts.join('; ');
    }
    return '';
  }
}
