import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/core/utils/web_download.dart';
import 'package:opme_frontend/features/relatorios/data/repositories/relatorio_repository_impl.dart';
import 'package:opme_frontend/features/relatorios/domain/entities/relatorio_exportacao.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';

export 'package:opme_frontend/features/relatorios/data/repositories/relatorio_repository_impl.dart'
    show relatorioRepositoryProvider;

/// Provider paginado com chave imutável por valor (`RelatorioFilterKey` — `EC-05`).
final relatoriosListProvider =
    FutureProvider.family<PaginatedRelatorios, RelatorioFilterKey>(
        (ref, key) async {
  final repository = ref.watch(relatorioRepositoryProvider);
  final result = await repository.listarRelatoriosPaginado(
    cursor: key.cursor,
    pageSize: key.pageSize,
    tipo: key.tipo != null ? RelatorioTipo.fromValue(key.tipo!) : null,
    formato:
        key.formato != null ? RelatorioFormato.fromValue(key.formato) : null,
    status: key.status != null
        ? RelatorioStatus.values.firstWhere(
            (s) => s.value == key.status,
            orElse: () => RelatorioStatus.pendente,
          )
        : null,
    unidadeId: key.unidadeId,
  );
  return result.fold((error) => throw Exception(error), (data) => data);
});

final relatorioDetailProvider =
    FutureProvider.family<RelatorioExportacao, String>((ref, id) async {
  final repository = ref.watch(relatorioRepositoryProvider);
  final result = await repository.obterRelatorio(id);
  return result.fold((error) => throw Exception(error), (data) => data);
});

final relatorioPreviewProvider =
    FutureProvider.family<RelatorioPreview, String>((ref, id) async {
  final repository = ref.watch(relatorioRepositoryProvider);
  final result = await repository.previewRelatorio(id);
  return result.fold((error) => throw Exception(error), (data) => data);
});

/// Provider de filtros salvos com chave imutável (`FiltroSalvoFilterKey` — zero loop infinito).
final filtrosSalvosProvider =
    FutureProvider.family<List<FiltroSalvo>, FiltroSalvoFilterKey>(
        (ref, key) async {
  final repository = ref.watch(relatorioRepositoryProvider);
  final result = await repository.listarFiltrosSalvos(
    cursor: key.cursor,
    pageSize: key.pageSize,
    endpoint: key.endpoint,
    compartilhado: key.compartilhado,
  );
  return result.fold((error) => throw Exception(error), (data) => data);
});

/// Lista de convênios ativos cacheada via Riverpod (nunca instanciada dentro de `build()`).
final conveniosRelatorioProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthenticated) return const [];
  final api = ref.watch(apiClientProvider);
  final res = await api.getConvenios(ativo: true, pageSize: 200);
  final raw = res['results'] as List? ?? const [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
});

/// Lista de motivos de glosa ativos para filtros avançados de relatórios.
final motivosGlosaRelatorioProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthenticated) return const [];
  final api = ref.watch(apiClientProvider);
  final res = await api.getMotivosGlosa(ativo: true, pageSize: 200);
  final raw = res['results'] as List? ?? const [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
});

class RelatoriosScreen extends ConsumerStatefulWidget {
  const RelatoriosScreen({super.key});

  @override
  ConsumerState<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends ConsumerState<RelatoriosScreen> {
  static const int _maxPollAttempts = 90;

  static const List<FilterChipOption> _tipoItemOptions = [
    FilterChipOption(
      value: 'opme',
      label: 'OPME',
      icon: Icons.medical_services_outlined,
    ),
    FilterChipOption(
      value: 'agregado_mat_med_opme',
      label: 'Agregado MAT/MED/OPME',
      icon: Icons.layers_outlined,
    ),
    FilterChipOption(
      value: 'medicamento',
      label: 'Medicamento',
      icon: Icons.medication_outlined,
    ),
    FilterChipOption(
      value: 'material_comum',
      label: 'Material Comum',
      icon: Icons.inventory_2_outlined,
    ),
    FilterChipOption(
      value: 'taxa_diaria',
      label: 'Taxa / Diária',
      icon: Icons.local_hospital_outlined,
    ),
    FilterChipOption(
      value: 'outro',
      label: 'Outro',
      icon: Icons.category_outlined,
    ),
  ];

  static const List<FilterChipOption> _statusGlosaOptions = [
    FilterChipOption(value: 'aplicada', label: 'Aplicada'),
    FilterChipOption(value: 'aceita', label: 'Aceita'),
    FilterChipOption(value: 'nao_aceita', label: 'Não Aceita'),
    FilterChipOption(value: 'em_recurso', label: 'Em Recurso'),
    FilterChipOption(value: 'recuperada_parcial', label: 'Recuperada Parcial'),
    FilterChipOption(value: 'recuperada_total', label: 'Recuperada Total'),
    FilterChipOption(value: 'encerrada', label: 'Encerrada'),
  ];

  static const List<FilterChipOption> _statusContaOptions = [
    FilterChipOption(value: 'importada', label: 'Importada'),
    FilterChipOption(value: 'processada', label: 'Processada'),
    FilterChipOption(value: 'com_glosa', label: 'Com Glosa'),
    FilterChipOption(value: 'em_recurso', label: 'Em Recurso'),
    FilterChipOption(value: 'paga', label: 'Paga'),
    FilterChipOption(value: 'encerrada', label: 'Encerrada'),
  ];

  static const FiltroSalvoFilterKey _savedFiltersKey = FiltroSalvoFilterKey(
    endpoint: 'relatorios',
  );

  RelatorioTipo _selectedTipo = RelatorioTipo.itensGlosados;
  RelatorioFormato _selectedFormato = RelatorioFormato.pdf;
  DateTime? _dataInicio;
  DateTime? _dataFim;
  int? _selectedUnidadeId;
  String? _selectedConvenioId;
  Set<String> _selectedStatusGlosa = <String>{};
  Set<String> _selectedStatusConta = <String>{};
  Set<String> _selectedTiposItem = <String>{};
  String? _selectedMotivoCodigo;

  bool _isGenerating = false;
  bool _isDownloading = false;
  bool _pollInFlight = false;
  int _pollAttempts = 0;
  RelatorioExportacao? _activeRelatorio;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    _selectedUnidadeId = ref.read(selectedUnidadeIdProvider);
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }

  bool _supportsConvenio(RelatorioTipo tipo) => true;

  bool _supportsStatusGlosa(RelatorioTipo tipo) {
    return tipo == RelatorioTipo.glosaMotivo ||
        tipo == RelatorioTipo.recuperacaoGlosa;
  }

  bool _supportsMotivoGlosa(RelatorioTipo tipo) {
    return tipo == RelatorioTipo.itensGlosados ||
        tipo == RelatorioTipo.glosaMotivo;
  }

  bool _supportsTipoItem(RelatorioTipo tipo) {
    return tipo == RelatorioTipo.itensGlosados ||
        tipo == RelatorioTipo.opmeProcedimento ||
        tipo == RelatorioTipo.itensClassificar;
  }

  bool _supportsStatusConta(RelatorioTipo tipo) {
    return tipo == RelatorioTipo.contasMedicas;
  }

  /// Monta o dicionário `filtros` 100% compatível com `FILTER_SCHEMAS` do backend.
  Map<String, dynamic> _buildFiltrosPayload(RelatorioTipo tipo) {
    final filtros = <String, dynamic>{};

    final inicioIso =
        _dataInicio != null ? DateFormatter.formatForApi(_dataInicio) : null;
    final fimIso =
        _dataFim != null ? DateFormatter.formatForApi(_dataFim) : null;

    if (inicioIso != null && inicioIso.isNotEmpty) {
      filtros['data_inicio'] = inicioIso;
      switch (tipo) {
        case RelatorioTipo.contasMedicas:
          filtros['data_atendimento__gte'] = inicioIso;
          break;
        case RelatorioTipo.itensGlosados:
        case RelatorioTipo.opmeProcedimento:
        case RelatorioTipo.itensClassificar:
          filtros['conta__data_atendimento__gte'] = inicioIso;
          break;
        case RelatorioTipo.glosaMotivo:
        case RelatorioTipo.glosaConvenioUnidade:
        case RelatorioTipo.recuperacaoGlosa:
          filtros['criado_em__gte'] = inicioIso;
          break;
        case RelatorioTipo.pagamentos:
          filtros['data_pagamento__gte'] = inicioIso;
          break;
        case RelatorioTipo.errosImportacao:
          filtros['arquivo__criado_em__gte'] = inicioIso;
          break;
      }
    }

    if (fimIso != null && fimIso.isNotEmpty) {
      filtros['data_fim'] = fimIso;
      switch (tipo) {
        case RelatorioTipo.contasMedicas:
          filtros['data_atendimento__lte'] = fimIso;
          break;
        case RelatorioTipo.itensGlosados:
        case RelatorioTipo.opmeProcedimento:
        case RelatorioTipo.itensClassificar:
          filtros['conta__data_atendimento__lte'] = fimIso;
          break;
        case RelatorioTipo.glosaMotivo:
        case RelatorioTipo.glosaConvenioUnidade:
        case RelatorioTipo.recuperacaoGlosa:
          filtros['criado_em__lte'] = fimIso;
          break;
        case RelatorioTipo.pagamentos:
          filtros['data_pagamento__lte'] = fimIso;
          break;
        case RelatorioTipo.errosImportacao:
          filtros['arquivo__criado_em__lte'] = fimIso;
          break;
      }
    }

    if (_selectedConvenioId != null &&
        _selectedConvenioId!.trim().isNotEmpty &&
        _supportsConvenio(tipo)) {
      final convVal =
          int.tryParse(_selectedConvenioId!.trim()) ?? _selectedConvenioId!;
      switch (tipo) {
        case RelatorioTipo.contasMedicas:
          filtros['convenio_id'] = convVal;
          break;
        case RelatorioTipo.glosaConvenioUnidade:
        case RelatorioTipo.recuperacaoGlosa:
          filtros['item__conta__convenio_id'] = convVal;
          break;
        case RelatorioTipo.errosImportacao:
          filtros['arquivo__convenio_id'] = convVal;
          break;
        case RelatorioTipo.itensGlosados:
        case RelatorioTipo.opmeProcedimento:
        case RelatorioTipo.glosaMotivo:
        case RelatorioTipo.pagamentos:
        case RelatorioTipo.itensClassificar:
          filtros['conta__convenio_id'] = convVal;
          break;
      }
    }

    // `tipo_item` SEMPRE como List<String> de valores TipoItem válidos (`INV-03`)
    if (_supportsTipoItem(tipo) && _selectedTiposItem.isNotEmpty) {
      final validTipos = _selectedTiposItem
          .where((v) => _tipoItemOptions.any((opt) => opt.value == v))
          .toList();
      if (validTipos.isNotEmpty) {
        filtros['tipo_item'] = validTipos;
      }
    }

    // `status` SEMPRE como List<String> de StatusGlosa
    if (_supportsStatusGlosa(tipo) && _selectedStatusGlosa.isNotEmpty) {
      filtros['status'] = _selectedStatusGlosa.toList();
    }

    // `status_conta` SEMPRE como List<String>
    if (_supportsStatusConta(tipo) && _selectedStatusConta.isNotEmpty) {
      filtros['status_conta'] = _selectedStatusConta.toList();
    }

    // `motivo_glosa` / `motivo__codigo` SEMPRE como List<String>
    if (_supportsMotivoGlosa(tipo) &&
        _selectedMotivoCodigo != null &&
        _selectedMotivoCodigo!.trim().isNotEmpty) {
      final code = _selectedMotivoCodigo!.trim();
      if (tipo == RelatorioTipo.glosaMotivo) {
        filtros['motivo__codigo'] = <String>[code];
      } else {
        filtros['motivo_glosa'] = <String>[code];
      }
    }

    return filtros;
  }

  void _startPolling(RelatorioExportacao initialRelatorio) {
    _pollingTimer?.cancel();
    _pollInFlight = false;
    _pollAttempts = 0;

    if (initialRelatorio.isConcluido) {
      setState(() {
        _isGenerating = false;
        _activeRelatorio = initialRelatorio;
      });
      ref.invalidate(relatoriosListProvider);
      _showCompletionSnackBar(initialRelatorio);
      return;
    }

    if (initialRelatorio.isErro) {
      setState(() {
        _isGenerating = false;
        _activeRelatorio = initialRelatorio;
      });
      _showErrorSnackBar(
        initialRelatorio.erroMensagem ?? 'Falha ao processar relatório.',
      );
      return;
    }

    _pollingTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_pollInFlight) return;

      _pollAttempts++;
      if (_pollAttempts > _maxPollAttempts) {
        timer.cancel();
        if (mounted) {
          setState(() => _isGenerating = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'A geração continua em segundo plano. Acompanhe e baixe pelo Histórico de Relatórios.',
              ),
            ),
          );
        }
        return;
      }

      _pollInFlight = true;
      try {
        final repository = ref.read(relatorioRepositoryProvider);
        final result = await repository.obterRelatorio(initialRelatorio.id);
        if (!mounted) return;

        result.fold(
          (error) {
            timer.cancel();
            setState(() => _isGenerating = false);
            _showErrorSnackBar('Erro ao consultar progresso: $error');
          },
          (updated) {
            setState(() => _activeRelatorio = updated);
            if (updated.isConcluido) {
              timer.cancel();
              setState(() => _isGenerating = false);
              ref.invalidate(relatoriosListProvider);
              _showCompletionSnackBar(updated);
            } else if (updated.isErro) {
              timer.cancel();
              setState(() => _isGenerating = false);
              _showErrorSnackBar(
                updated.erroMensagem ?? 'Erro durante geração do relatório.',
              );
            }
          },
        );
      } finally {
        _pollInFlight = false;
      }
    });
  }

  void _showCompletionSnackBar(RelatorioExportacao relatorio) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Relatório "${relatorio.tipoDisplay}" (${relatorio.formato.toUpperCase()}) concluído com ${NumberFormatter.formatInteger(relatorio.totalRegistros)} registro(s)!',
        ),
        action: SnackBarAction(
          label: 'Baixar .${relatorio.extensaoArquivo}',
          onPressed: () => _downloadRelatorio(relatorio),
        ),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Future<void> _generateReport(List<UnidadeOption> unidades) async {
    final effectiveUnidadeId = _selectedUnidadeId ??
        ref.read(selectedUnidadeIdProvider) ??
        (unidades.isNotEmpty ? unidades.first.id : null);

    if (effectiveUnidadeId == null) {
      _showErrorSnackBar(
        'Selecione uma unidade hospitalar antes de solicitar a exportação.',
      );
      return;
    }

    if (_dataInicio != null &&
        _dataFim != null &&
        _dataFim!.isBefore(_dataInicio!)) {
      _showErrorSnackBar(
        'A data final não pode ser anterior à data inicial.',
      );
      return;
    }

    final filtros = _buildFiltrosPayload(_selectedTipo);

    setState(() {
      _isGenerating = true;
      _activeRelatorio = null;
    });

    final repository = ref.read(relatorioRepositoryProvider);
    final result = await repository.criarRelatorio(
      tipo: _selectedTipo,
      formato: _selectedFormato,
      filtros: filtros,
      unidadeId: effectiveUnidadeId.toString(),
    );

    if (!mounted) return;

    result.fold(
      (error) {
        setState(() => _isGenerating = false);
        _showErrorSnackBar('Não foi possível criar relatório: $error');
      },
      (relatorio) {
        setState(() => _activeRelatorio = relatorio);
        _startPolling(relatorio);
      },
    );
  }

  Future<void> _downloadRelatorio(RelatorioExportacao relatorio) async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);
    try {
      final repository = ref.read(relatorioRepositoryProvider);
      final result = await repository.downloadRelatorioArquivo(relatorio);
      if (!mounted) return;

      await result.fold(
        (error) async {
          _showErrorSnackBar('Falha no download: $error');
        },
        (file) async {
          await triggerBrowserDownload(
            bytes: file.bytes,
            fileName: file.fileName,
            mimeType: file.mimeType,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Download iniciado: ${file.fileName}'),
              ),
            );
          }
        },
      );
    } finally {
      if (mounted) {
        setState(() => _isDownloading = false);
      }
    }
  }

  Future<void> _saveCurrentFilters(List<UnidadeOption> unidades) async {
    final effectiveUnidadeId = _selectedUnidadeId ??
        ref.read(selectedUnidadeIdProvider) ??
        (unidades.isNotEmpty ? unidades.first.id : null);

    if (effectiveUnidadeId == null) {
      _showErrorSnackBar('Selecione uma unidade antes de salvar o filtro.');
      return;
    }

    final dialogData = await _showSaveFilterDialog();
    if (dialogData == null || dialogData.$1.isEmpty) return;

    final repository = ref.read(relatorioRepositoryProvider);
    final result = await repository.criarFiltroSalvo(
      nome: dialogData.$1,
      endpoint: 'relatorios',
      parametros: <String, dynamic>{
        'tipo': _selectedTipo.value,
        'formato': _selectedFormato.value,
        'unidade_id': effectiveUnidadeId.toString(),
        'ui_state': <String, dynamic>{
          if (_dataInicio != null)
            'data_inicio': DateFormatter.formatForApi(_dataInicio),
          if (_dataFim != null)
            'data_fim': DateFormatter.formatForApi(_dataFim),
          if (_selectedConvenioId != null) 'convenio_id': _selectedConvenioId,
          if (_selectedTiposItem.isNotEmpty)
            'tipo_item': _selectedTiposItem.toList(),
          if (_selectedStatusGlosa.isNotEmpty)
            'status_glosa': _selectedStatusGlosa.toList(),
          if (_selectedStatusConta.isNotEmpty)
            'status_conta': _selectedStatusConta.toList(),
          if (_selectedMotivoCodigo != null)
            'motivo_codigo': _selectedMotivoCodigo,
        },
        'filtros': _buildFiltrosPayload(_selectedTipo),
      },
      descricao:
          '${_selectedTipo.label} (${_selectedFormato.value.toUpperCase()})',
      compartilhado: dialogData.$2,
    );

    if (!mounted) return;
    result.fold(
      (error) => _showErrorSnackBar('Erro ao salvar filtro: $error'),
      (_) {
        ref.invalidate(filtrosSalvosProvider(_savedFiltersKey));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Filtro salvo com sucesso!')),
        );
      },
    );
  }

  Future<(String, bool)?> _showSaveFilterDialog() async {
    var nomeText = '';
    var compartilhar = false;
    return showDialog<(String, bool)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Salvar Configuração de Relatório'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nome do filtro *',
                    hintText: 'Ex.: OPME Glosado · Mensal',
                    prefixIcon: Icon(Icons.bookmark_add_outlined),
                  ),
                  onChanged: (v) => nomeText = v.trim(),
                ),
                const SizedBox(height: AppSpacingMd),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: compartilhar,
                  onChanged: (v) => setModalState(() => compartilhar = v),
                  title: const Text('Compartilhar com a equipe'),
                  subtitle: const Text(
                    'Permite que outros analistas utilizem este atalho',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: () {
                if (nomeText.isEmpty) return;
                Navigator.pop(ctx, (nomeText, compartilhar));
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteSavedFilter(FiltroSalvo filtro) async {
    final repository = ref.read(relatorioRepositoryProvider);
    final result = await repository.deletarFiltroSalvo(filtro.id);
    if (!mounted) return;
    result.fold(
      (err) => _showErrorSnackBar('Erro ao remover filtro: $err'),
      (_) {
        ref.invalidate(filtrosSalvosProvider(_savedFiltersKey));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Filtro "${filtro.nome}" removido.')),
        );
      },
    );
  }

  void _applySavedFilter(FiltroSalvo filtro) {
    final params = filtro.parametros;
    final uiState = params['ui_state'] is Map
        ? Map<String, dynamic>.from(params['ui_state'] as Map)
        : (params['filtros'] is Map
            ? Map<String, dynamic>.from(params['filtros'] as Map)
            : <String, dynamic>{});

    setState(() {
      final rawTipo = params['tipo']?.toString();
      if (rawTipo != null && rawTipo.isNotEmpty) {
        _selectedTipo =
            RelatorioTipo.fromValue(rawTipo) ?? RelatorioTipo.itensGlosados;
      }
      _selectedFormato =
          RelatorioFormato.fromValue(params['formato']?.toString());

      final rawUid = params['unidade_id'];
      if (rawUid != null) {
        _selectedUnidadeId = int.tryParse(rawUid.toString());
      }

      _dataInicio = DateFormatter.parse(uiState['data_inicio']?.toString());
      _dataFim = DateFormatter.parse(uiState['data_fim']?.toString());
      _selectedConvenioId = uiState['convenio_id']?.toString();
      _selectedMotivoCodigo = uiState['motivo_codigo']?.toString();

      final rawTipos = uiState['tipo_item'];
      if (rawTipos is List) {
        _selectedTiposItem = rawTipos
            .map((e) => e.toString())
            .where((v) => _tipoItemOptions.any((opt) => opt.value == v))
            .toSet();
      } else if (rawTipos is String &&
          _tipoItemOptions.any((opt) => opt.value == rawTipos)) {
        _selectedTiposItem = {rawTipos};
      } else {
        _selectedTiposItem = <String>{};
      }

      final rawStatusGlosa = uiState['status_glosa'] ?? uiState['status'];
      if (rawStatusGlosa is List) {
        _selectedStatusGlosa =
            rawStatusGlosa.map((e) => e.toString()).toSet();
      } else if (rawStatusGlosa is String && rawStatusGlosa.isNotEmpty) {
        _selectedStatusGlosa = {rawStatusGlosa};
      } else {
        _selectedStatusGlosa = <String>{};
      }

      final rawStatusConta = uiState['status_conta'];
      if (rawStatusConta is List) {
        _selectedStatusConta =
            rawStatusConta.map((e) => e.toString()).toSet();
      } else {
        _selectedStatusConta = <String>{};
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Filtro "${filtro.nome}" aplicado.')),
    );
  }

  void _clearFilters() {
    setState(() {
      _dataInicio = null;
      _dataFim = null;
      _selectedConvenioId = null;
      _selectedStatusGlosa = <String>{};
      _selectedStatusConta = <String>{};
      _selectedTiposItem = <String>{};
      _selectedMotivoCodigo = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final authState = ref.watch(authProvider);
    final podeEditar = authState.podeEditar;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (next != null && next != _selectedUnidadeId) {
        setState(() => _selectedUnidadeId = next);
      }
    });

    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);
    final conveniosAsync = ref.watch(conveniosRelatorioProvider);
    final motivosAsync = ref.watch(motivosGlosaRelatorioProvider);
    final filtrosSalvosAsync =
        ref.watch(filtrosSalvosProvider(_savedFiltersKey));

    final unidades = unidadesAsync.valueOrNull ?? const <UnidadeOption>[];
    final convenios =
        conveniosAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final motivos = motivosAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final filtrosSalvos = filtrosSalvosAsync.valueOrNull ?? const <FiltroSalvo>[];

    final effectiveUnidadeId = _selectedUnidadeId ??
        ref.watch(selectedUnidadeIdProvider) ??
        (unidades.isNotEmpty ? unidades.first.id : null);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Barra Superior Contextual
            FadeSlideIn(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacingMd,
                runSpacing: AppSpacingSm,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Central de Relatórios & Exportações',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Geração assíncrona auditável em PDF executivo, Excel (.xlsx) e CSV UTF-8.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Limpar Critérios'),
                      ),
                      const SizedBox(width: AppSpacingSm),
                      FilledButton.tonalIcon(
                        onPressed: () => context.go('/relatorios/historico'),
                        icon: const Icon(Icons.history_rounded, size: 18),
                        label: const Text('Histórico de Exportações'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (!podeEditar) ...[
              const SizedBox(height: AppSpacingMd),
              Container(
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: context.appColors.infoContainer,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(
                    color: context.appColors.info.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      color: context.appColors.info,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Seu perfil (${authState.user?.perfilDisplay ?? "Consulta"}) possui acesso somente leitura. Consulte e baixe exportações existentes no Histórico de Exportações.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: context.appColors.onInfoContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: AppSpacingLg),

            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 980;
                final configColumn = _buildConfiguratorColumn(
                  context,
                  unidades: unidades,
                  effectiveUnidadeId: effectiveUnidadeId,
                  convenios: convenios,
                  motivos: motivos,
                  filtrosSalvos: filtrosSalvos,
                  podeEditar: podeEditar,
                  isLoadingUnidades: unidadesAsync.isLoading,
                );
                final summaryColumn = _buildSummaryAndStatusColumn(
                  context,
                  unidades: unidades,
                  effectiveUnidadeId: effectiveUnidadeId,
                  convenios: convenios,
                  podeEditar: podeEditar,
                );

                if (!isWide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      configColumn,
                      const SizedBox(height: AppSpacingLg),
                      summaryColumn,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: configColumn),
                    const SizedBox(width: AppSpacingLg),
                    Expanded(flex: 4, child: summaryColumn),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfiguratorColumn(
    BuildContext context, {
    required List<UnidadeOption> unidades,
    required int? effectiveUnidadeId,
    required List<Map<String, dynamic>> convenios,
    required List<Map<String, dynamic>> motivos,
    required List<FiltroSalvo> filtrosSalvos,
    required bool podeEditar,
    required bool isLoadingUnidades,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Atalhos de Filtros Salvos
        if (filtrosSalvos.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bookmarks_outlined, size: 18, color: cs.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Filtros Salvos',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacingSm + 2),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: filtrosSalvos.map((filtro) {
                      return InputChip(
                        avatar: Icon(
                          filtro.compartilhado
                              ? Icons.groups_outlined
                              : Icons.bookmark_border_rounded,
                          size: 16,
                        ),
                        label: Text(filtro.nome),
                        tooltip: filtro.descricao,
                        onPressed: () => _applySavedFilter(filtro),
                        onDeleted: podeEditar
                            ? () => _deleteSavedFilter(filtro)
                            : null,
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacingMd),
        ],

        // 2. Seleção dos 9 Tipos de Relatório
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '1. Modelo de Relatório',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Escolha um dos 9 relatórios oficiais de auditoria hospitalar.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacingMd),
                LayoutBuilder(
                  builder: (ctx, box) {
                    final cols = box.maxWidth >= 680
                        ? 3
                        : (box.maxWidth >= 440 ? 2 : 1);
                    const spacing = AppSpacingSm + 4;
                    final cardWidth =
                        (box.maxWidth - (spacing * (cols - 1))) / cols;

                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: RelatorioTipo.values.map((tipo) {
                        final selected = _selectedTipo == tipo;
                        return SizedBox(
                          width: cardWidth,
                          child: HoverScaleCard(
                            padding: const EdgeInsets.all(12),
                            highlightColor: cs.primary,
                            onTap: () {
                              setState(() {
                                _selectedTipo = tipo;
                              });
                            },
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? cs.primary
                                        : cs.primaryContainer
                                            .withValues(alpha: 0.55),
                                    borderRadius:
                                        BorderRadius.circular(AppRadiusMd),
                                  ),
                                  child: Icon(
                                    _iconForTipo(tipo),
                                    size: 18,
                                    color: selected
                                        ? cs.onPrimary
                                        : cs.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tipo.label,
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          color: selected
                                              ? cs.primary
                                              : cs.onSurface,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _getTipoDescricao(tipo),
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 11.5,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: AppSpacingMd),

        // 3. Formato de Exportação (PDF / XLSX / CSV)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '2. Formato de Exportação',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                Wrap(
                  spacing: AppSpacingMd,
                  runSpacing: AppSpacingSm,
                  children: [
                    RelatorioFormato.pdf,
                    RelatorioFormato.xlsx,
                    RelatorioFormato.csv,
                  ].map((fmt) {
                    final selected = _selectedFormato == fmt;
                    final color = _colorForFormato(fmt, context);
                    return ChoiceChip(
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedFormato = fmt),
                      avatar: Icon(
                        _iconForFormato(fmt),
                        size: 18,
                        color: selected ? color : cs.onSurfaceVariant,
                      ),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Text(
                          '${fmt.value.toUpperCase()} — ${fmt.descricao}',
                          style: TextStyle(
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: AppSpacingMd),

        // 4. Escopo, Período e Filtros Específicos do Schema
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '3. Escopo & Filtros do Relatório',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacingMd),

                if (isLoadingUnidades)
                  const SkeletonCard(height: 76)
                else
                  Wrap(
                    spacing: AppSpacingMd,
                    runSpacing: AppSpacingMd,
                    children: [
                      SizedBox(
                        width: 300,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Unidade Hospitalar *',
                            prefixIcon: Icon(Icons.local_hospital_outlined),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              isExpanded: true,
                              isDense: true,
                              value: unidades
                                      .any((u) => u.id == effectiveUnidadeId)
                                  ? effectiveUnidadeId
                                  : null,
                              hint: const Text('Selecione a unidade'),
                              items: unidades
                                  .map(
                                    (u) => DropdownMenuItem<int>(
                                      value: u.id,
                                      child: Text(
                                        u.nome,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                setState(() => _selectedUnidadeId = val);
                              },
                            ),
                          ),
                        ),
                      ),
                      if (_supportsConvenio(_selectedTipo))
                        SizedBox(
                          width: 300,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Convênio / Operadora',
                              prefixIcon:
                                  Icon(Icons.health_and_safety_outlined),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String?>(
                                isExpanded: true,
                                isDense: true,
                                value: convenios.any((c) =>
                                        c['id']?.toString() ==
                                        _selectedConvenioId)
                                    ? _selectedConvenioId
                                    : null,
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('Todos os convênios'),
                                  ),
                                  ...convenios.map(
                                    (c) => DropdownMenuItem<String?>(
                                      value: c['id']?.toString(),
                                      child: Text(
                                        c['nome']?.toString() ?? 'Convênio',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (val) {
                                  setState(() => _selectedConvenioId = val);
                                },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),

                const SizedBox(height: AppSpacingMd),

                // Período
                Wrap(
                  spacing: AppSpacingMd,
                  runSpacing: AppSpacingMd,
                  children: [
                    SizedBox(
                      width: 240,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dataInicio ?? DateTime.now(),
                            firstDate: DateTime(2018),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setState(() => _dataInicio = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Data Inicial',
                            prefixIcon:
                                const Icon(Icons.calendar_today_outlined),
                            suffixIcon: _dataInicio != null
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () =>
                                        setState(() => _dataInicio = null),
                                  )
                                : null,
                          ),
                          child: Text(
                            _dataInicio != null
                                ? DateFormatter.format(_dataInicio)
                                : 'Sem limite inicial',
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dataFim ?? DateTime.now(),
                            firstDate: DateTime(2018),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setState(() => _dataFim = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Data Final',
                            prefixIcon: const Icon(Icons.event_outlined),
                            suffixIcon: _dataFim != null
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () =>
                                        setState(() => _dataFim = null),
                                  )
                                : null,
                          ),
                          child: Text(
                            _dataFim != null
                                ? DateFormatter.format(_dataFim)
                                : 'Até hoje',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Filtros Dinâmicos específicos do FILTER_SCHEMA
                if (_supportsStatusGlosa(_selectedTipo)) ...[
                  const SizedBox(height: AppSpacingLg),
                  FilterChipGroup(
                    label: 'Status da Glosa',
                    multiSelect: true,
                    options: _statusGlosaOptions,
                    selectedValues: _selectedStatusGlosa,
                    onChanged: (values) =>
                        setState(() => _selectedStatusGlosa = values),
                  ),
                ],

                if (_supportsStatusConta(_selectedTipo)) ...[
                  const SizedBox(height: AppSpacingLg),
                  FilterChipGroup(
                    label: 'Status da Conta Médica',
                    multiSelect: true,
                    options: _statusContaOptions,
                    selectedValues: _selectedStatusConta,
                    onChanged: (values) =>
                        setState(() => _selectedStatusConta = values),
                  ),
                ],

                if (_supportsTipoItem(_selectedTipo)) ...[
                  const SizedBox(height: AppSpacingLg),
                  FilterChipGroup(
                    label: 'Classificação do Item (TipoItem)',
                    multiSelect: true,
                    options: _tipoItemOptions,
                    selectedValues: _selectedTiposItem,
                    onChanged: (values) =>
                        setState(() => _selectedTiposItem = values),
                  ),
                ],

                if (_supportsMotivoGlosa(_selectedTipo) &&
                    motivos.isNotEmpty) ...[
                  const SizedBox(height: AppSpacingLg),
                  SizedBox(
                    width: 440,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Motivo de Glosa ANS/TISS (opcional)',
                        prefixIcon: Icon(Icons.gavel_outlined),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String?>(
                          isExpanded: true,
                          isDense: true,
                          value: motivos.any((m) =>
                                  m['codigo']?.toString() ==
                                  _selectedMotivoCodigo)
                              ? _selectedMotivoCodigo
                              : null,
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Todos os motivos de glosa'),
                            ),
                            ...motivos.map(
                              (m) => DropdownMenuItem<String?>(
                                value: m['codigo']?.toString(),
                                child: Text(
                                  '${m['codigo']} — ${m['descricao']}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (val) =>
                              setState(() => _selectedMotivoCodigo = val),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryAndStatusColumn(
    BuildContext context, {
    required List<UnidadeOption> unidades,
    required int? effectiveUnidadeId,
    required List<Map<String, dynamic>> convenios,
    required bool podeEditar,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final unidadeNome = unidades
            .where((u) => u.id == effectiveUnidadeId)
            .map((u) => u.nome)
            .firstOrNull ??
        'Não selecionada';
    final convenioNome = _selectedConvenioId == null
        ? 'Todos'
        : (convenios
                .where((c) => c['id']?.toString() == _selectedConvenioId)
                .map((c) => c['nome']?.toString() ?? '')
                .firstOrNull ??
            _selectedConvenioId!);

    final periodoLabel = (_dataInicio == null && _dataFim == null)
        ? 'Todo o período disponível'
        : '${_dataInicio != null ? DateFormatter.format(_dataInicio) : "Início"} até ${_dataFim != null ? DateFormatter.format(_dataFim) : "Hoje"}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                  ),
                  child: Icon(
                    _iconForTipo(_selectedTipo),
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Resumo da Solicitação',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        _selectedTipo.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            const Divider(),
            const SizedBox(height: AppSpacingMd),
            _SummaryMetaRow(
              label: 'Formato',
              value:
                  '${_selectedFormato.value.toUpperCase()} (.${_selectedFormato.extension})',
              mono: true,
            ),
            _SummaryMetaRow(label: 'Unidade', value: unidadeNome),
            _SummaryMetaRow(label: 'Convênio', value: convenioNome),
            _SummaryMetaRow(label: 'Período', value: periodoLabel),
            if (_supportsTipoItem(_selectedTipo) &&
                _selectedTiposItem.isNotEmpty)
              _SummaryMetaRow(
                label: 'Tipos de Item',
                value: _selectedTiposItem
                    .map(TipoItemChip.formatTipo)
                    .join(', '),
              ),
            if (_supportsStatusGlosa(_selectedTipo) &&
                _selectedStatusGlosa.isNotEmpty)
              _SummaryMetaRow(
                label: 'Status Glosa',
                value: _selectedStatusGlosa
                    .map(GlosaStatusChips.formatStatus)
                    .join(', '),
              ),
            if (_supportsMotivoGlosa(_selectedTipo) &&
                _selectedMotivoCodigo != null)
              _SummaryMetaRow(
                label: 'Motivo ANS',
                value: _selectedMotivoCodigo!,
                mono: true,
              ),

            const SizedBox(height: AppSpacingLg),

            if (_activeRelatorio != null) ...[
              _buildActiveJobCard(context, _activeRelatorio!),
              const SizedBox(height: AppSpacingLg),
            ],

            if (podeEditar) ...[
              FilledButton.icon(
                onPressed:
                    _isGenerating ? null : () => _generateReport(unidades),
                icon: _isGenerating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.rocket_launch_rounded, size: 18),
                label: Text(
                  _isGenerating
                      ? 'Processando exportação...'
                      : 'Gerar Relatório (.${_selectedFormato.extension})',
                ),
              ),
              const SizedBox(height: AppSpacingSm + 2),
              OutlinedButton.icon(
                onPressed:
                    _isGenerating ? null : () => _saveCurrentFilters(unidades),
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('Salvar Filtro Atual'),
              ),
            ],

            const SizedBox(height: AppSpacingMd),
            Text(
              'Limite de segurança: até 50.000 registros por exportação em streaming assíncrono Celery.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveJobCard(
    BuildContext context,
    RelatorioExportacao relatorio,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final (Color badgeColor, String badgeText, bool pulse) =
        switch (relatorio.status) {
      'concluido' => (appColors.success, 'Concluído', false),
      'erro' => (cs.error, 'Falhou', false),
      'processando' => (appColors.warning, 'Processando', true),
      _ => (appColors.info, 'Na Fila', true),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacingMd),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Exportação Recente',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              StatusPulseBadge(
                label: badgeText,
                color: badgeColor,
                pulse: pulse,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${relatorio.tipoDisplay} · ${relatorio.formato.toUpperCase()}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (relatorio.isProcessando || relatorio.isPendente) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadiusFull),
              child: const LinearProgressIndicator(minHeight: 5),
            ),
          ],
          if (relatorio.totalRegistros > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Registros processados: ${NumberFormatter.formatInteger(relatorio.totalRegistros)}',
              style: AppTypography.monetarySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
          if (relatorio.isErro && relatorio.erroMensagem != null) ...[
            const SizedBox(height: 6),
            Text(
              relatorio.erroMensagem!,
              style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
            ),
          ],
          if (relatorio.isConcluido) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _isDownloading
                    ? null
                    : () => _downloadRelatorio(relatorio),
                icon: _isDownloading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text('Baixar Arquivo (.${relatorio.extensaoArquivo})'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  IconData _iconForTipo(RelatorioTipo tipo) {
    switch (tipo) {
      case RelatorioTipo.contasMedicas:
        return Icons.receipt_long_outlined;
      case RelatorioTipo.itensGlosados:
        return Icons.gavel_rounded;
      case RelatorioTipo.opmeProcedimento:
        return Icons.medical_services_outlined;
      case RelatorioTipo.glosaMotivo:
        return Icons.pie_chart_outline_rounded;
      case RelatorioTipo.glosaConvenioUnidade:
        return Icons.domain_outlined;
      case RelatorioTipo.recuperacaoGlosa:
        return Icons.trending_up_rounded;
      case RelatorioTipo.pagamentos:
        return Icons.payments_outlined;
      case RelatorioTipo.itensClassificar:
        return Icons.auto_awesome_mosaic_outlined;
      case RelatorioTipo.errosImportacao:
        return Icons.report_problem_outlined;
    }
  }

  IconData _iconForFormato(RelatorioFormato formato) {
    switch (formato) {
      case RelatorioFormato.pdf:
        return Icons.picture_as_pdf_outlined;
      case RelatorioFormato.xlsx:
        return Icons.table_view_outlined;
      case RelatorioFormato.csv:
        return Icons.grid_on_rounded;
    }
  }

  Color _colorForFormato(RelatorioFormato formato, BuildContext context) {
    switch (formato) {
      case RelatorioFormato.pdf:
        return AppColors.error;
      case RelatorioFormato.xlsx:
        return context.appColors.success;
      case RelatorioFormato.csv:
        return context.appColors.info;
    }
  }

  String _getTipoDescricao(RelatorioTipo tipo) {
    switch (tipo) {
      case RelatorioTipo.contasMedicas:
        return 'Apresentado, glosado, recuperado, pago e saldo por conta';
      case RelatorioTipo.itensGlosados:
        return 'Detalhamento linha a linha de itens glosados e motivos';
      case RelatorioTipo.opmeProcedimento:
        return 'Consumo e glosa de OPME agrupados por procedimento TUSS';
      case RelatorioTipo.glosaMotivo:
        return 'Ranking financeiro por código de glosa ANS/TISS';
      case RelatorioTipo.glosaConvenioUnidade:
        return 'Matriz comparativa entre unidades hospitalares e operadoras';
      case RelatorioTipo.recuperacaoGlosa:
        return 'Performance de recursos: aplicada, recuperada e perda líquida';
      case RelatorioTipo.pagamentos:
        return 'Conciliação de lotes recebidos por conta e convênio';
      case RelatorioTipo.itensClassificar:
        return 'Auditoria de itens pendentes na fila de classificação';
      case RelatorioTipo.errosImportacao:
        return 'Inconsistências estruturais registradas nos arquivos TISS/XLSX';
    }
  }
}

class _SummaryMetaRow extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;

  const _SummaryMetaRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: mono
                  ? AppTypography.code.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
