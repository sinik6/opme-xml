import 'package:flutter/foundation.dart';

const Object _relatorioUnset = Object();

class RelatorioExportacao {
  final String id;
  final String tipo;
  final String tipoDisplay;
  final String formato;
  final String formatoDisplay;
  final Map<String, dynamic> filtros;
  final int? unidade;
  final String? unidadeNome;
  final String? arquivo;
  final String status;
  final String? erroMensagem;
  final int totalRegistros;
  final int solicitadoPor;
  final String? solicitadoPorNome;
  final DateTime criadoEm;
  final DateTime? concluidoEm;

  const RelatorioExportacao({
    required this.id,
    required this.tipo,
    required this.tipoDisplay,
    required this.formato,
    required this.formatoDisplay,
    required this.filtros,
    this.unidade,
    this.unidadeNome,
    this.arquivo,
    required this.status,
    this.erroMensagem,
    required this.totalRegistros,
    required this.solicitadoPor,
    this.solicitadoPorNome,
    required this.criadoEm,
    this.concluidoEm,
  });

  factory RelatorioExportacao.fromJson(Map<String, dynamic> json) {
    final rawTipo = json['tipo']?.toString() ?? 'contas_medicas';
    final rawFormato = json['formato']?.toString().toLowerCase() ?? 'pdf';
    final rawUnidade = json['unidade'];
    final parsedUnidade = rawUnidade is int
        ? rawUnidade
        : (rawUnidade != null ? int.tryParse(rawUnidade.toString()) : null);
    final rawSolicitado = json['solicitado_por'];
    final parsedSolicitado = rawSolicitado is int
        ? rawSolicitado
        : (int.tryParse(rawSolicitado?.toString() ?? '') ?? 0);
    final rawTotal = json['total_registros'];
    final parsedTotal = rawTotal is int
        ? rawTotal
        : (int.tryParse(rawTotal?.toString() ?? '') ?? 0);

    return RelatorioExportacao(
      id: json['id']?.toString() ?? '',
      tipo: rawTipo,
      tipoDisplay: json['tipo_display']?.toString() ??
          (RelatorioTipo.fromValue(rawTipo)?.label ?? rawTipo),
      formato: rawFormato,
      formatoDisplay:
          json['formato_display']?.toString() ?? rawFormato.toUpperCase(),
      filtros: json['filtros'] is Map
          ? Map<String, dynamic>.from(json['filtros'] as Map)
          : <String, dynamic>{},
      unidade: parsedUnidade,
      unidadeNome: json['unidade_nome']?.toString(),
      arquivo: json['arquivo']?.toString(),
      status: json['status']?.toString() ?? 'pendente',
      erroMensagem: json['erro_mensagem']?.toString(),
      totalRegistros: parsedTotal,
      solicitadoPor: parsedSolicitado,
      solicitadoPorNome: json['solicitado_por_nome']?.toString(),
      criadoEm: DateTime.tryParse(json['criado_em']?.toString() ?? '') ??
          DateTime.now().toUtc(),
      concluidoEm: json['concluido_em'] != null
          ? DateTime.tryParse(json['concluido_em'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tipo': tipo,
      'tipo_display': tipoDisplay,
      'formato': formato,
      'formato_display': formatoDisplay,
      'filtros': filtros,
      'unidade': unidade,
      'unidade_nome': unidadeNome,
      'arquivo': arquivo,
      'status': status,
      'erro_mensagem': erroMensagem,
      'total_registros': totalRegistros,
      'solicitado_por': solicitadoPor,
      'solicitado_por_nome': solicitadoPorNome,
      'criado_em': criadoEm.toIso8601String(),
      'concluido_em': concluidoEm?.toIso8601String(),
    };
  }

  RelatorioExportacao copyWith({
    String? id,
    String? tipo,
    String? tipoDisplay,
    String? formato,
    String? formatoDisplay,
    Map<String, dynamic>? filtros,
    Object? unidade = _relatorioUnset,
    Object? unidadeNome = _relatorioUnset,
    Object? arquivo = _relatorioUnset,
    String? status,
    Object? erroMensagem = _relatorioUnset,
    int? totalRegistros,
    int? solicitadoPor,
    Object? solicitadoPorNome = _relatorioUnset,
    DateTime? criadoEm,
    Object? concluidoEm = _relatorioUnset,
  }) {
    return RelatorioExportacao(
      id: id ?? this.id,
      tipo: tipo ?? this.tipo,
      tipoDisplay: tipoDisplay ?? this.tipoDisplay,
      formato: formato ?? this.formato,
      formatoDisplay: formatoDisplay ?? this.formatoDisplay,
      filtros: filtros ?? this.filtros,
      unidade:
          identical(unidade, _relatorioUnset) ? this.unidade : unidade as int?,
      unidadeNome: identical(unidadeNome, _relatorioUnset)
          ? this.unidadeNome
          : unidadeNome as String?,
      arquivo: identical(arquivo, _relatorioUnset)
          ? this.arquivo
          : arquivo as String?,
      status: status ?? this.status,
      erroMensagem: identical(erroMensagem, _relatorioUnset)
          ? this.erroMensagem
          : erroMensagem as String?,
      totalRegistros: totalRegistros ?? this.totalRegistros,
      solicitadoPor: solicitadoPor ?? this.solicitadoPor,
      solicitadoPorNome: identical(solicitadoPorNome, _relatorioUnset)
          ? this.solicitadoPorNome
          : solicitadoPorNome as String?,
      criadoEm: criadoEm ?? this.criadoEm,
      concluidoEm: identical(concluidoEm, _relatorioUnset)
          ? this.concluidoEm
          : concluidoEm as DateTime?,
    );
  }

  bool get isConcluido => status == 'concluido';
  bool get isProcessando => status == 'processando';
  bool get isErro => status == 'erro';
  bool get isPendente => status == 'pendente';

  /// Extensão canônica do relatório (`pdf`, `xlsx` ou `csv`).
  String get extensaoArquivo {
    switch (formato.toLowerCase()) {
      case 'xlsx':
        return 'xlsx';
      case 'csv':
        return 'csv';
      default:
        return 'pdf';
    }
  }

  /// Nome de arquivo sugerido com extensão fiel ao formato exportado.
  String get nomeArquivoSugerido => 'relatorio_${tipo}_$id.$extensaoArquivo';

  /// Caminho relativo protegido para mídia (sem `http://localhost:8000` hardcoded).
  String get arquivoUrl {
    if (arquivo == null || arquivo!.trim().isEmpty) return '';
    final raw = arquivo!.trim();
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final uri = Uri.tryParse(raw);
      if (uri != null && uri.path.contains('/media/')) {
        final idx = uri.path.indexOf('/media/');
        final rel = uri.path.substring(idx + '/media/'.length);
        return '/api/v1/media/$rel';
      }
      return raw;
    }
    final mediaIdx = raw.indexOf('/media/');
    if (mediaIdx >= 0) {
      final rel = raw.substring(mediaIdx + '/media/'.length);
      return '/api/v1/media/$rel';
    }
    final clean = raw.startsWith('/') ? raw.substring(1) : raw;
    return '/api/v1/media/$clean';
  }
}

class RelatorioPreview {
  final List<Map<String, dynamic>> preview;
  final int totalEstimado;

  const RelatorioPreview({
    required this.preview,
    required this.totalEstimado,
  });

  factory RelatorioPreview.fromJson(Map<String, dynamic> json) {
    final rawTotal = json['total_estimado'];
    final parsedTotal = rawTotal is int
        ? rawTotal
        : (int.tryParse(rawTotal?.toString() ?? '') ?? 0);
    return RelatorioPreview(
      preview: (json['preview'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      totalEstimado: parsedTotal,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'preview': preview,
      'total_estimado': totalEstimado,
    };
  }
}

class FiltroSalvo {
  final String id;
  final String nome;
  final String? descricao;
  final String endpoint;
  final Map<String, dynamic> parametros;
  final int usuario;
  final String? usuarioNome;
  final bool compartilhado;
  final DateTime criadoEm;
  final DateTime atualizadoEm;

  const FiltroSalvo({
    required this.id,
    required this.nome,
    this.descricao,
    required this.endpoint,
    required this.parametros,
    required this.usuario,
    this.usuarioNome,
    required this.compartilhado,
    required this.criadoEm,
    required this.atualizadoEm,
  });

  factory FiltroSalvo.fromJson(Map<String, dynamic> json) {
    final rawUsuario = json['usuario'];
    final parsedUsuario = rawUsuario is int
        ? rawUsuario
        : (int.tryParse(rawUsuario?.toString() ?? '') ?? 0);
    return FiltroSalvo(
      id: json['id']?.toString() ?? '',
      nome: json['nome']?.toString() ?? '',
      descricao: json['descricao']?.toString(),
      endpoint: json['endpoint']?.toString() ?? '',
      parametros: json['parametros'] is Map
          ? Map<String, dynamic>.from(json['parametros'] as Map)
          : <String, dynamic>{},
      usuario: parsedUsuario,
      usuarioNome: json['usuario_nome']?.toString(),
      compartilhado: json['compartilhado'] == true,
      criadoEm: DateTime.tryParse(json['criado_em']?.toString() ?? '') ??
          DateTime.now().toUtc(),
      atualizadoEm:
          DateTime.tryParse(json['atualizado_em']?.toString() ?? '') ??
              DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'nome': nome,
      'descricao': descricao,
      'endpoint': endpoint,
      'parametros': parametros,
      'usuario': usuario,
      'usuario_nome': usuarioNome,
      'compartilhado': compartilhado,
      'criado_em': criadoEm.toIso8601String(),
      'atualizado_em': atualizadoEm.toIso8601String(),
    };
  }
}

enum RelatorioStatus {
  pendente('pendente', 'Pendente'),
  processando('processando', 'Processando'),
  concluido('concluido', 'Concluído'),
  erro('erro', 'Erro');

  const RelatorioStatus(this.value, this.label);
  final String value;
  final String label;
}

enum RelatorioTipo {
  contasMedicas('contas_medicas', 'Contas Médicas'),
  itensGlosados('itens_glosados', 'Itens Glosados'),
  opmeProcedimento('opme_procedimento', 'OPME por Procedimento'),
  glosaMotivo('glosa_motivo', 'Glosa por Motivo'),
  glosaConvenioUnidade('glosa_convenio_unidade', 'Glosa por Convênio/Unidade'),
  recuperacaoGlosa('recuperacao_glosa', 'Recuperação de Glosa'),
  pagamentos('pagamentos', 'Pagamentos'),
  itensClassificar('itens_classificar', 'Itens a Classificar'),
  errosImportacao('erros_importacao', 'Erros de Importação');

  const RelatorioTipo(this.value, this.label);
  final String value;
  final String label;

  static RelatorioTipo? fromValue(String value) {
    return RelatorioTipo.values.firstWhere(
      (e) => e.value == value,
      orElse: () => RelatorioTipo.contasMedicas,
    );
  }
}

enum RelatorioFormato {
  xlsx('xlsx', 'Planilha Excel (.xlsx)', 'xlsx'),
  csv('csv', 'Valores Separados (.csv)', 'csv'),
  pdf('pdf', 'Documento Executivo (.pdf)', 'pdf');

  const RelatorioFormato(this.value, this.descricao, this.extension);
  final String value;
  final String descricao;
  final String extension;

  static RelatorioFormato fromValue(String? raw) {
    final normalized = (raw ?? 'pdf').trim().toLowerCase();
    return RelatorioFormato.values.firstWhere(
      (f) => f.value == normalized,
      orElse: () => RelatorioFormato.pdf,
    );
  }
}

/// Chave imutável com igualdade por valor (`==` / `hashCode`) para `FutureProvider.family`
/// (`SPEC.md` 3.3 / `EC-05` — elimina loops infinitos de requisição causados por `Map` literal).
@immutable
class RelatorioFilterKey {
  final String? tipo;
  final String? formato;
  final String? status;
  final int? unidadeId;
  final String? cursor;
  final int pageSize;

  const RelatorioFilterKey({
    this.tipo,
    this.formato,
    this.status,
    this.unidadeId,
    this.cursor,
    this.pageSize = 50,
  });

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RelatorioFilterKey &&
            other.tipo == tipo &&
            other.formato == formato &&
            other.status == status &&
            other.unidadeId == unidadeId &&
            other.cursor == cursor &&
            other.pageSize == pageSize);
  }

  @override
  int get hashCode => Object.hash(
        tipo,
        formato,
        status,
        unidadeId,
        cursor,
        pageSize,
      );
}

/// Chave imutável para busca reativa de `FiltroSalvo` sem rebuild infinito.
@immutable
class FiltroSalvoFilterKey {
  final String? endpoint;
  final bool? compartilhado;
  final String? cursor;
  final int pageSize;

  const FiltroSalvoFilterKey({
    this.endpoint,
    this.compartilhado,
    this.cursor,
    this.pageSize = 50,
  });

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FiltroSalvoFilterKey &&
            other.endpoint == endpoint &&
            other.compartilhado == compartilhado &&
            other.cursor == cursor &&
            other.pageSize == pageSize);
  }

  @override
  int get hashCode => Object.hash(endpoint, compartilhado, cursor, pageSize);
}

/// Envelope tipado de paginação por cursor para o histórico de relatórios.
@immutable
class PaginatedRelatorios {
  final List<RelatorioExportacao> items;
  final String? nextCursor;
  final int? totalCount;

  const PaginatedRelatorios({
    required this.items,
    this.nextCursor,
    this.totalCount,
  });

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}
