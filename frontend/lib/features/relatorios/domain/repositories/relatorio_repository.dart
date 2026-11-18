import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:opme_frontend/features/relatorios/domain/entities/relatorio_exportacao.dart';

class RelatorioDownloadFile {
  final Uint8List bytes;
  final String fileName;
  final String mimeType;

  const RelatorioDownloadFile({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });
}

abstract class RelatorioRepository {
  Future<Either<String, RelatorioExportacao>> criarRelatorio({
    required RelatorioTipo tipo,
    required RelatorioFormato formato,
    required Map<String, dynamic> filtros,
    required String unidadeId,
  });

  Future<Either<String, List<RelatorioExportacao>>> listarRelatorios({
    int page = 1,
    int pageSize = 50,
    String? cursor,
    RelatorioTipo? tipo,
    RelatorioFormato? formato,
    RelatorioStatus? status,
    String? unidadeId,
  });

  Future<Either<String, PaginatedRelatorios>> listarRelatoriosPaginado({
    String? cursor,
    int pageSize = 50,
    RelatorioTipo? tipo,
    RelatorioFormato? formato,
    RelatorioStatus? status,
    Object? unidadeId,
  });

  Future<Either<String, RelatorioExportacao>> obterRelatorio(String id);

  Future<Either<String, RelatorioPreview>> previewRelatorio(String id);

  Future<Either<String, Uint8List>> downloadRelatorio(String id);

  Future<Either<String, RelatorioDownloadFile>> downloadRelatorioArquivo(
    RelatorioExportacao relatorio,
  );

  Future<Either<String, List<FiltroSalvo>>> listarFiltrosSalvos({
    int page = 1,
    int pageSize = 50,
    String? cursor,
    String? endpoint,
    bool? compartilhado,
  });

  Future<Either<String, FiltroSalvo>> criarFiltroSalvo({
    required String nome,
    required String endpoint,
    required Map<String, dynamic> parametros,
    String? descricao,
    bool compartilhado = false,
  });

  Future<Either<String, FiltroSalvo>> atualizarFiltroSalvo({
    required String id,
    required Map<String, dynamic> data,
  });

  Future<Either<String, void>> deletarFiltroSalvo(String id);
}
