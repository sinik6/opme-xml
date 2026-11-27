import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Detalhe executivo de Importação com polling em tempo real e 4 abas reais (`SPEC.md` 3.2, 3.3, `CONST-007`).
class ImportacaoDetalheScreen extends ConsumerStatefulWidget {
  final String importacaoId;

  const ImportacaoDetalheScreen({
    super.key,
    required this.importacaoId,
  });

  @override
  ConsumerState<ImportacaoDetalheScreen> createState() =>
      _ImportacaoDetalheScreenState();
}

class _ImportacaoDetalheScreenState
    extends ConsumerState<ImportacaoDetalheScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  Map<String, dynamic>? _importacao;
  Map<String, dynamic>? _conferencia;
  bool _isInitialLoading = true;
  String? _errorMessage;

  // Polling automático (2s) enquanto status for 'recebido' ou 'processando'
  Timer? _pollTimer;
  bool _pollInFlight = false;

  // Aba 3: Erros de Linha paginados por cursor
  List<Map<String, dynamic>> _erros = const [];
  bool _errosLoading = false;
  bool _errosHasMore = false;
  String? _errosNextCursor;

  // Aba 4: Contas & Itens Importados paginados por cursor
  List<Map<String, dynamic>> _contasImportacao = const [];
  String? _selectedContaFilterId;
  String? _selectedTipoItemFilter;
  bool _onlyDuplicidades = false;
  final TextEditingController _itemSearchController = TextEditingController();
  Timer? _itemSearchDebounce;

  List<Map<String, dynamic>> _itensImportados = const [];
  bool _itensLoading = false;
  bool _itensHasMore = false;
  String? _itensNextCursor;
  int _activeContaCursorIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    Future.microtask(() => _loadAllData(initial: true));
  }

  @override
  void dispose() {
    _stopPolling();
    _itemSearchDebounce?.cancel();
    _itemSearchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  bool _shouldPoll(String? status) {
    final s = (status ?? '').trim().toLowerCase();
    return s == 'recebido' || s == 'processando' || s == 'validando';
  }

  void _syncPollingForStatus(String? status) {
    if (_shouldPoll(status)) {
      _pollTimer ??= Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pollStatus(),
      );
    } else {
      _stopPolling();
    }
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _pollStatus() async {
    if (_pollInFlight || !mounted) return;
    _pollInFlight = true;
    try {
      final api = ref.read(apiClientProvider);
      final prevStatus = _importacao?['status']?.toString();
      final impRes = await api.getImportacao(widget.importacaoId);
      if (!mounted) return;

      final confMap = impRes['conferencia'] is Map
          ? Map<String, dynamic>.from(impRes['conferencia'] as Map)
          : _conferencia;
      final newStatus = impRes['status']?.toString();

      setState(() {
        _importacao = impRes;
        _conferencia = confMap;
      });

      _syncPollingForStatus(newStatus);

      // Ao concluir o processamento em background, carrega erros e itens automaticamente
      if (_shouldPoll(prevStatus) && !_shouldPoll(newStatus)) {
        await Future.wait([
          _loadErros(append: false),
          _loadContasEItens(),
        ]);
      }
    } catch (_) {
      // Falha transitória durante polling silencioso não interrompe tela.
    } finally {
      _pollInFlight = false;
    }
  }

  Future<void> _loadAllData({bool initial = false}) async {
    if (!mounted) return;
    setState(() {
      if (initial) _isInitialLoading = true;
      _errorMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final impRes = await api.getImportacao(widget.importacaoId);

      // Usa `conferencia` já embutida em `ArquivoImportacaoSerializer` (zero chamada duplicada!)
      Map<String, dynamic> confRes;
      if (impRes['conferencia'] is Map) {
        confRes = Map<String, dynamic>.from(impRes['conferencia'] as Map);
      } else {
        confRes = await api.getImportacaoConferencia(widget.importacaoId);
      }

      if (!mounted) return;
      final status = impRes['status']?.toString();

      setState(() {
        _importacao = impRes;
        _conferencia = confRes;
        _isInitialLoading = false;
      });

      _syncPollingForStatus(status);

      await Future.wait([
        _loadErros(append: false),
        _loadContasEItens(),
      ]);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitialLoading = false;
        _errorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar os detalhes desta importação.',
        );
      });
    }
  }

  Future<void> _loadErros({bool append = false}) async {
    if (!mounted) return;
    if (append && (_errosLoading || !_errosHasMore || _errosNextCursor == null)) {
      return;
    }

    setState(() => _errosLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getImportacaoErros(
        widget.importacaoId,
        cursor: append ? _errosNextCursor : null,
        pageSize: 50,
      );
      if (!mounted) return;

      final raw = res['results'] as List? ?? const [];
      final rows = raw
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = res['next_cursor'] as String?;

      setState(() {
        _erros = append ? [..._erros, ...rows] : rows;
        _errosNextCursor = nextCursor;
        _errosHasMore = nextCursor != null && nextCursor.isNotEmpty;
        _errosLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errosLoading = false);
    }
  }

  Future<void> _loadContasEItens() async {
    if (!mounted) return;
    setState(() => _itensLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      // Carrega todas as contas geradas/vinculadas a esta importação (até 200 por página)
      final contasAcc = <Map<String, dynamic>>[];
      String? contaCursor;
      do {
        final contasRes = await api.getContas(
          arquivoImportacaoId: widget.importacaoId,
          cursor: contaCursor,
          pageSize: 200,
        );
        final raw = contasRes['results'] as List? ?? const [];
        contasAcc.addAll(
          raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
        );
        contaCursor = contasRes['next_cursor'] as String?;
      } while (contaCursor != null &&
          contaCursor.isNotEmpty &&
          contasAcc.length < 400);

      if (!mounted) return;
      setState(() {
        _contasImportacao = contasAcc;
        if (_selectedContaFilterId != null &&
            !_contasImportacao
                .any((c) => c['id']?.toString() == _selectedContaFilterId)) {
          _selectedContaFilterId = null;
        }
      });

      await _loadItensImportados(append: false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _itensLoading = false);
    }
  }

  List<String> _effectiveContaIds() {
    if (_selectedContaFilterId != null && _selectedContaFilterId!.isNotEmpty) {
      return [_selectedContaFilterId!];
    }
    return _contasImportacao
        .map((c) => c['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
  }

  Future<void> _loadItensImportados({bool append = false}) async {
    if (!mounted) return;
    final contaIds = _effectiveContaIds();
    if (contaIds.isEmpty) {
      setState(() {
        _itensImportados = const [];
        _itensHasMore = false;
        _itensNextCursor = null;
        _itensLoading = false;
      });
      return;
    }

    if (append && !_itensHasMore) return;

    setState(() => _itensLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      if (!append) {
        _activeContaCursorIndex = 0;
        _itensNextCursor = null;
      }

      final collected = <Map<String, dynamic>>[];
      String? nextCursor = _itensNextCursor;
      var idx = _activeContaCursorIndex;

      while (idx < contaIds.length && collected.length < 50) {
        final cid = contaIds[idx];
        final res = await api.getItensConta(
          contaId: cid,
          cursor: nextCursor,
          pageSize: 50,
          tipoItem: _selectedTipoItemFilter,
          possivelDuplicidade: _onlyDuplicidades ? true : null,
          search: _itemSearchController.text.trim(),
          ordering: 'linha_origem',
        );

        final raw = res['results'] as List? ?? const [];
        final contaMap = _contasImportacao.firstWhere(
          (c) => c['id']?.toString() == cid,
          orElse: () => const <String, dynamic>{},
        );
        for (final item in raw.whereType<Map>()) {
          final map = Map<String, dynamic>.from(item);
          map['_conta_numero'] = contaMap['numero_conta']?.toString() ?? '';
          map['_conta_guia'] = contaMap['numero_guia']?.toString() ?? '';
          collected.add(map);
        }

        final returnedCursor = res['next_cursor'] as String?;
        if (returnedCursor != null && returnedCursor.isNotEmpty) {
          nextCursor = returnedCursor;
          break;
        } else {
          nextCursor = null;
          idx++;
        }
      }

      if (!mounted) return;
      final hasMore = (nextCursor != null && nextCursor.isNotEmpty) ||
          idx < contaIds.length;

      setState(() {
        _activeContaCursorIndex = idx;
        _itensNextCursor = nextCursor;
        _itensHasMore = hasMore;
        _itensImportados =
            append ? [..._itensImportados, ...collected] : collected;
        _itensLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _itensLoading = false);
    }
  }

  String _formatBytes(dynamic rawBytes) {
    final bytes = rawBytes is int
        ? rawBytes
        : int.tryParse(rawBytes?.toString() ?? '0') ?? 0;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_isInitialLoading && _importacao == null) {
      return Material(
        color: theme.scaffoldBackgroundColor,
        child: const Padding(
          padding: EdgeInsets.all(AppSpacingLg),
          child: Column(
            children: [
              SkeletonCard(height: 120),
              SizedBox(height: AppSpacingMd),
              Expanded(child: SkeletonTable(rows: 6, columns: 5)),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null && _importacao == null) {
      return Material(
        color: theme.scaffoldBackgroundColor,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingXl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 52, color: cs.error),
                const SizedBox(height: AppSpacingMd),
                Text(
                  _errorMessage!,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacingLg),
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.go('/importacoes'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Voltar para Importações'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _loadAllData(initial: true),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final imp = _importacao ?? const <String, dynamic>{};
    final conf = _conferencia ?? const <String, dynamic>{};
    final status = imp['status']?.toString() ?? '';
    final isPolling = _shouldPoll(status);
    final progresso =
        CurrencyFormatter.toDecimal(imp['progresso_percentual']).toDouble();
    final linhasErro =
        int.tryParse(imp['linhas_erro']?.toString() ?? '0') ?? 0;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabeçalho fixo do lote + progresso animado + abas
          Container(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(
              AppSpacingLg,
              AppSpacingMd,
              AppSpacingLg,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacingMd,
                  runSpacing: AppSpacingSm,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton.outlined(
                          tooltip: 'Voltar para lista de importações',
                          onPressed: () => context.go('/importacoes'),
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                imp['nome_original']?.toString() ??
                                    'Lote de Importação',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${imp['unidade_nome'] ?? '—'} · ${imp['tipo_arquivo_display'] ?? (imp['tipo_arquivo']?.toString().toUpperCase() ?? '')}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (isPolling)
                          StatusPulseBadge(
                            label:
                                'Atualizando em tempo real (${NumberFormatter.formatPercent(progresso, decimalDigits: 1)})',
                            color: context.appColors.warning,
                            pulse: true,
                          )
                        else
                          _buildStatusBadge(status),
                        IconButton.outlined(
                          tooltip: 'Recarregar dados agora',
                          onPressed: () => _loadAllData(initial: false),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Barra de progresso animada
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                    begin: 0,
                    end: (progresso / 100.0).clamp(0.0, 1.0),
                  ),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  builder: (context, animVal, _) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadiusFull),
                      child: LinearProgressIndicator(
                        value: isPolling && progresso == 0 ? null : animVal,
                        minHeight: 6,
                        backgroundColor: cs.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          status == 'falhou'
                              ? cs.error
                              : (status == 'concluido_com_erros'
                                  ? context.appColors.warning
                                  : context.appColors.success),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabs: [
                    const Tab(
                      icon: Icon(Icons.analytics_outlined, size: 18),
                      text: 'Resumo & Qualidade',
                    ),
                    const Tab(
                      icon: Icon(Icons.balance_rounded, size: 18),
                      text: 'Conferência Matemática',
                    ),
                    Tab(
                      icon: Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: linhasErro > 0 ? cs.error : null,
                      ),
                      text: 'Erros de Linha ($linhasErro)',
                    ),
                    Tab(
                      icon: const Icon(Icons.list_alt_rounded, size: 18),
                      text:
                          'Itens Importados (${imp['linhas_ok'] ?? _itensImportados.length})',
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Conteúdo das 4 abas
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildResumoQualidadeTab(context, imp, conf),
                _buildConferenciaTab(context, imp, conf),
                _buildErrosTab(context),
                _buildItensImportadosTab(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    if (status.trim().toLowerCase() == 'falhou') {
      return StatusChip(
        label: 'Falhou',
        backgroundColor: AppColors.error.withValues(alpha: 0.14),
        textColor: AppColors.error,
        icon: Icons.error_outline_rounded,
      );
    }
    return ImportacaoStatusChips.build(status);
  }

  // ---------------------------------------------------------------------------
  // ABA 1: Resumo & Qualidade
  // ---------------------------------------------------------------------------
  Widget _buildResumoQualidadeTab(
    BuildContext context,
    Map<String, dynamic> imp,
    Map<String, dynamic> conf,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final divCodOp =
        int.tryParse(imp['divergencias_codigo_operadora']?.toString() ?? '0') ??
            0;
    final divRrg =
        int.tryParse(imp['divergencias_rrg_soma']?.toString() ?? '0') ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1100
                  ? 3
                  : constraints.maxWidth >= 680
                      ? 2
                      : 1;
              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: cols,
                crossAxisSpacing: AppSpacingMd,
                mainAxisSpacing: AppSpacingMd,
                childAspectRatio: cols == 1 ? 2.6 : 2.15,
                children: [
                  AnimatedKpiCard(
                    title: 'Valor Processado',
                    formattedValue: CurrencyFormatter.format(
                      imp['soma_valor_processado'],
                    ),
                    subtitle:
                        '${NumberFormatter.formatInteger(imp['linhas_ok'] ?? 0)} de ${NumberFormatter.formatInteger(imp['total_linhas'] ?? 0)} linhas OK',
                    icon: Icons.account_balance_wallet_outlined,
                    accentColor: cs.primary,
                  ),
                  AnimatedKpiCard(
                    title: 'Valor Liberado',
                    formattedValue: CurrencyFormatter.format(
                      imp['soma_valor_liberado'],
                    ),
                    subtitle: 'Aprovado pela operadora no demonstrativo',
                    icon: Icons.check_circle_outline_rounded,
                    accentColor: cs.secondary,
                  ),
                  AnimatedKpiCard(
                    title: 'Valor Glosado',
                    formattedValue: CurrencyFormatter.format(
                      imp['soma_valor_glosa'],
                    ),
                    subtitle: 'Total retido para auditoria de glosa',
                    icon: Icons.gavel_rounded,
                    accentColor: AppColors.statusGlosaAplicada,
                  ),
                  AnimatedKpiCard(
                    title: 'Agregado MAT/MED/OPME',
                    formattedValue:
                        '${NumberFormatter.formatInteger(imp['linhas_agregado_opme'] ?? 0)} itens',
                    subtitle:
                        'Glosa OPME: ${CurrencyFormatter.format(imp['valor_agregado_opme_glosa'])}',
                    icon: Icons.layers_outlined,
                    accentColor: cs.tertiary,
                  ),
                  AnimatedKpiCard(
                    title: 'Possíveis Duplicidades',
                    formattedValue: NumberFormatter.formatInteger(
                      imp['linhas_possivel_duplicidade'] ?? 0,
                    ),
                    subtitle: 'Preservadas integralmente (zero descarte)',
                    icon: Icons.content_copy_rounded,
                    accentColor: appColors.warning,
                  ),
                  AnimatedKpiCard(
                    title: 'Alertas Operacionais',
                    formattedValue: NumberFormatter.formatInteger(
                      divCodOp + divRrg,
                    ),
                    subtitle: 'Cód. Operadora: $divCodOp · Soma RRG: $divRrg',
                    icon: Icons.rule_folder_outlined,
                    accentColor:
                        (divCodOp + divRrg) > 0 ? cs.error : appColors.success,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacingLg),

          // Indicadores de Qualidade & Metadados lado a lado em desktop
          LayoutBuilder(
            builder: (context, constraints) {
              final qualityCard = Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacingLg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Indicadores de Qualidade do Arquivo',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacingMd),
                      _MetricAuditRow(
                        label: 'Total de linhas lidas',
                        value: NumberFormatter.formatInteger(
                          imp['total_linhas'] ?? 0,
                        ),
                      ),
                      _MetricAuditRow(
                        label: 'Linhas importadas com sucesso',
                        value: NumberFormatter.formatInteger(
                          imp['linhas_ok'] ?? 0,
                        ),
                        valueColor: appColors.success,
                      ),
                      _MetricAuditRow(
                        label: 'Linhas rejeitadas com erro',
                        value: NumberFormatter.formatInteger(
                          imp['linhas_erro'] ?? 0,
                        ),
                        valueColor: (imp['linhas_erro'] ?? 0) != 0
                            ? cs.error
                            : appColors.success,
                      ),
                      _MetricAuditRow(
                        label: 'Divergências Código Operadora',
                        value: NumberFormatter.formatInteger(divCodOp),
                      ),
                      _MetricAuditRow(
                        label: 'Divergências Soma RRG',
                        value: NumberFormatter.formatInteger(divRrg),
                      ),
                      _MetricAuditRow(
                        label: 'Linhas sem valor RRG',
                        value: NumberFormatter.formatInteger(
                          imp['linhas_sem_rrg'] ?? 0,
                        ),
                      ),
                      _MetricAuditRow(
                        label: 'Linhas sem justificativa preenchida',
                        value: NumberFormatter.formatInteger(
                          imp['linhas_sem_justificativa'] ?? 0,
                        ),
                      ),
                    ],
                  ),
                ),
              );

              final metadataCard = Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacingLg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rastreabilidade & Auditoria SHA-256',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacingMd),
                      _MetricAuditRow(
                        label: 'Unidade Hospitalar',
                        value: imp['unidade_nome']?.toString() ?? '—',
                      ),
                      _MetricAuditRow(
                        label: 'Convênio / Operadora',
                        value: imp['convenio_nome']?.toString() ??
                            'Não especificado',
                      ),
                      _MetricAuditRow(
                        label: 'Formato',
                        value: imp['tipo_arquivo_display']?.toString() ??
                            (imp['tipo_arquivo']?.toString().toUpperCase() ??
                                '—'),
                      ),
                      _MetricAuditRow(
                        label: 'Tamanho do arquivo',
                        value: _formatBytes(imp['tamanho_bytes']),
                      ),
                      _MetricAuditRow(
                        label: 'Hash SHA-256',
                        value: imp['hash_sha256']?.toString() ?? '—',
                        monospace: true,
                      ),
                      if (imp['reimportacao_de'] != null)
                        _MetricAuditRow(
                          label: 'Reimportação de',
                          value: imp['reimportacao_de'].toString(),
                          monospace: true,
                        ),
                      _MetricAuditRow(
                        label: 'Responsável pelo envio',
                        value: imp['usuario_nome']?.toString().isNotEmpty == true
                            ? imp['usuario_nome'].toString()
                            : 'Usuário #${imp['usuario'] ?? '—'}',
                      ),
                      _MetricAuditRow(
                        label: 'Recebido em',
                        value: DateFormatter.formatDateTime(imp['criado_em']),
                      ),
                      if (imp['iniciado_em'] != null)
                        _MetricAuditRow(
                          label: 'Processamento iniciado',
                          value:
                              DateFormatter.formatDateTime(imp['iniciado_em']),
                        ),
                      if (imp['concluido_em'] != null)
                        _MetricAuditRow(
                          label: 'Processamento concluído',
                          value:
                              DateFormatter.formatDateTime(imp['concluido_em']),
                        ),
                    ],
                  ),
                ),
              );

              if (constraints.maxWidth >= 920) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: qualityCard),
                    const SizedBox(width: AppSpacingLg),
                    Expanded(child: metadataCard),
                  ],
                );
              }
              return Column(
                children: [
                  qualityCard,
                  const SizedBox(height: AppSpacingLg),
                  metadataCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 2: Conferência Matemática (CONST-007 / INV-06)
  // ---------------------------------------------------------------------------
  Widget _buildConferenciaTab(
    BuildContext context,
    Map<String, dynamic> imp,
    Map<String, dynamic> conf,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final arquivo = conf['arquivo'] is Map
        ? Map<String, dynamic>.from(conf['arquivo'] as Map)
        : const <String, dynamic>{};
    final banco = conf['banco'] is Map
        ? Map<String, dynamic>.from(conf['banco'] as Map)
        : const <String, dynamic>{};
    final divergencias = conf['divergencias'] is Map
        ? Map<String, dynamic>.from(conf['divergencias'] as Map)
        : const <String, dynamic>{};
    final bate = conf['bate'] == true;

    final compRows = [
      (
        label: 'Valor Processado (Apresentado)',
        arq: arquivo['valor_processado'] ?? imp['soma_valor_processado'],
        db: banco['valor_processado'],
      ),
      (
        label: 'Valor Liberado',
        arq: arquivo['valor_liberado'] ?? imp['soma_valor_liberado'],
        db: banco['valor_liberado'],
      ),
      (
        label: 'Valor Glosado',
        arq: arquivo['valor_glosa'] ?? imp['soma_valor_glosa'],
        db: banco['valor_glosa'],
      ),
    ];

    final divRegra = int.tryParse(
          divergencias['regra_processado_menos_liberado_igual_glosa']
                  ?.toString() ??
              '0',
        ) ??
        0;
    final divCodOp =
        int.tryParse(divergencias['codigo_operadora']?.toString() ?? '0') ?? 0;
    final divRrg =
        int.tryParse(divergencias['rrg_soma']?.toString() ?? '0') ?? 0;
    final linhasErro =
        int.tryParse(imp['linhas_erro']?.toString() ?? '0') ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacingLg),
            decoration: BoxDecoration(
              color: bate ? appColors.successContainer : cs.errorContainer,
              borderRadius: BorderRadius.circular(AppRadiusLg),
              border: Border.all(
                color: (bate ? appColors.success : cs.error)
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  bate
                      ? Icons.verified_rounded
                      : Icons.report_problem_rounded,
                  size: 34,
                  color: bate ? appColors.success : cs.error,
                ),
                const SizedBox(width: AppSpacingMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bate
                            ? 'Conferência Matemática 100% Íntegra'
                            : 'Atenção: Divergência ou Pendência na Conferência',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: bate
                              ? appColors.onSuccessContainer
                              : cs.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        bate
                            ? 'A soma exata (Decimal) dos itens persistidos no PostgreSQL coincide centavo a centavo com o arquivo original, sem violações da regra Processado − Liberado = Glosa.'
                            : 'Verifique abaixo a comparação entre totais lidos no arquivo e valores persistidos no banco ou eventuais linhas com erro.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: bate
                              ? appColors.onSuccessContainer
                              : cs.onErrorContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacingLg),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacingLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reconciliação Monetária: Arquivo Original vs. Banco de Dados',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacingMd),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Grandeza Financeira')),
                        DataColumn(label: Text('Soma Arquivo'), numeric: true),
                        DataColumn(label: Text('Soma Banco SQL'), numeric: true),
                        DataColumn(label: Text('Diferença (Δ)'), numeric: true),
                        DataColumn(label: Text('Validação')),
                      ],
                      rows: compRows.map((row) {
                        final decArq = CurrencyFormatter.toDecimal(row.arq);
                        final decDb = CurrencyFormatter.toDecimal(row.db);
                        final diff = (decArq - decDb).abs();
                        final ok = diff <= Decimal.parse('0.01');

                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                row.label,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                CurrencyFormatter.format(decArq),
                                style: AppTypography.monetary,
                              ),
                            ),
                            DataCell(
                              Text(
                                CurrencyFormatter.format(decDb),
                                style: AppTypography.monetary,
                              ),
                            ),
                            DataCell(
                              Text(
                                CurrencyFormatter.format(diff),
                                style: AppTypography.monetary.copyWith(
                                  color: ok ? appColors.success : cs.error,
                                ),
                              ),
                            ),
                            DataCell(
                              StatusChip(
                                label: ok ? 'EXATO' : 'DIVERGENTE',
                                backgroundColor: (ok
                                        ? appColors.success
                                        : cs.error)
                                    .withValues(alpha: 0.14),
                                textColor: ok ? appColors.success : cs.error,
                                icon: ok
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.error_outline_rounded,
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: AppSpacingLg),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacingLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Verificação de Invariantes Contábeis',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacingMd),
                  _InvariantCheckTile(
                    title: 'Regra: Valor Processado − Valor Liberado = Valor Glosado',
                    count: divRegra,
                    okLabel: '100% consistente',
                    alertLabel: '$divRegra item(ns) com diferença > R\$ 0,01',
                    severityError: true,
                  ),
                  const Divider(height: 20),
                  _InvariantCheckTile(
                    title: 'Linhas com erro de validação estrutural',
                    count: linhasErro,
                    okLabel: 'Zero erros de parsing',
                    alertLabel: '$linhasErro linha(s) registrada(s) na aba Erros',
                    severityError: true,
                  ),
                  const Divider(height: 20),
                  _InvariantCheckTile(
                    title: 'Consistência de Código de Glosa da Operadora',
                    count: divCodOp,
                    okLabel: 'Todos os códigos consistentes',
                    alertLabel:
                        '$divCodOp linha(s) com múltiplos códigos ou divergência informativa',
                    severityError: false,
                  ),
                  const Divider(height: 20),
                  _InvariantCheckTile(
                    title: 'Reconciliação RRG + Valor Mantido = Glosa',
                    count: divRrg,
                    okLabel: 'Somas RRG consistentes',
                    alertLabel:
                        '$divRrg linha(s) onde RRG + Mantido difere da glosa original',
                    severityError: false,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 3: Erros de Linha paginados por cursor
  // ---------------------------------------------------------------------------
  Widget _buildErrosTab(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: PaginatedTable<Map<String, dynamic>>(
        minWidth: 820,
        isLoading: _errosLoading,
        hasMore: _errosHasMore,
        onLoadMore: () => _loadErros(append: true),
        emptyMessage: 'Nenhum erro de linha nesta importação',
        emptySubtitle:
            'Todas as linhas lidas no arquivo passaram nas validações estruturais e financeiras.',
        emptyAction: StatusChip(
          label: 'Validação 100% aprovada',
          backgroundColor: appColors.successContainer,
          textColor: appColors.onSuccessContainer,
          icon: Icons.verified_rounded,
        ),
        columns: const [
          DataColumn(label: Text('Linha'), numeric: true),
          DataColumn(label: Text('Coluna no Arquivo')),
          DataColumn(label: Text('Campo Sistema')),
          DataColumn(label: Text('Motivo da Rejeição')),
          DataColumn(label: Text('Valor Encontrado')),
        ],
        data: _erros,
        onRowTap: (erro) => _showErroDetalheDialog(context, erro),
        rowBuilder: (item, _) {
          return DataRow(
            cells: [
              DataCell(
                Text(
                  '#${item['linha_numero'] ?? '—'}',
                  style: AppTypography.code.copyWith(
                    color: cs.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              DataCell(
                Text(
                  item['coluna']?.toString().isNotEmpty == true
                      ? item['coluna'].toString()
                      : '—',
                ),
              ),
              DataCell(
                Text(
                  item['campo_sistema']?.toString().isNotEmpty == true
                      ? item['campo_sistema'].toString()
                      : '—',
                  style: AppTypography.code,
                ),
              ),
              DataCell(
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    item['motivo']?.toString() ?? '—',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              DataCell(
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    item['valor_encontrado']?.toString().isNotEmpty == true
                        ? item['valor_encontrado'].toString()
                        : '(vazio)',
                    style: AppTypography.code.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showErroDetalheDialog(BuildContext context, Map<String, dynamic> erro) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Erro na Linha #${erro['linha_numero'] ?? '—'}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MetricAuditRow(
                label: 'Coluna',
                value: erro['coluna']?.toString() ?? '—',
              ),
              _MetricAuditRow(
                label: 'Campo do sistema',
                value: erro['campo_sistema']?.toString() ?? '—',
                monospace: true,
              ),
              _MetricAuditRow(
                label: 'Motivo',
                value: erro['motivo']?.toString() ?? '—',
              ),
              const SizedBox(height: 8),
              Text(
                'Valor bruto encontrado:',
                style: Theme.of(ctx).textTheme.labelMedium,
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadiusSm),
                ),
                child: SelectableText(
                  erro['valor_encontrado']?.toString() ?? '(vazio)',
                  style: AppTypography.code,
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // ABA 4: Itens Importados (via getContas + getItensConta paginado)
  // ---------------------------------------------------------------------------
  Widget _buildItensImportadosTab(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Barra de filtros da aba Itens
          Wrap(
            spacing: AppSpacingSm + 4,
            runSpacing: AppSpacingSm + 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _itemSearchController,
                  onChanged: (_) {
                    _itemSearchDebounce?.cancel();
                    _itemSearchDebounce = Timer(
                      const Duration(milliseconds: 350),
                      () => _loadItensImportados(append: false),
                    );
                  },
                  onSubmitted: (_) => _loadItensImportados(append: false),
                  decoration: InputDecoration(
                    hintText: 'Filtrar código, descrição ou lote...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                    suffixIcon: _itemSearchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 16),
                            onPressed: () {
                              _itemSearchController.clear();
                              _loadItensImportados(append: false);
                            },
                          )
                        : null,
                  ),
                ),
              ),
              if (_contasImportacao.isNotEmpty)
                SizedBox(
                  width: 230,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Conta da Importação',
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: _selectedContaFilterId,
                        isExpanded: true,
                        isDense: true,
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'Todas (${_contasImportacao.length} conta(s))',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ..._contasImportacao.map((c) {
                            final cid = c['id']?.toString();
                            final numConta = c['numero_conta']?.toString() ?? '';
                            return DropdownMenuItem<String?>(
                              value: cid,
                              child: Text(
                                'Conta $numConta',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          setState(() => _selectedContaFilterId = val);
                          _loadItensImportados(append: false);
                        },
                      ),
                    ),
                  ),
                ),
              SizedBox(
                width: 210,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Classificação',
                    isDense: true,
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      value: _selectedTipoItemFilter,
                      isExpanded: true,
                      isDense: true,
                      items: const [
                        DropdownMenuItem(value: null, child: Text('Todos os tipos')),
                        DropdownMenuItem(value: 'opme', child: Text('OPME')),
                        DropdownMenuItem(
                          value: 'agregado_mat_med_opme',
                          child: Text('Agregado MAT/MED/OPME'),
                        ),
                        DropdownMenuItem(
                          value: 'medicamento',
                          child: Text('Medicamento'),
                        ),
                        DropdownMenuItem(
                          value: 'material_comum',
                          child: Text('Material Comum'),
                        ),
                        DropdownMenuItem(
                          value: 'taxa_diaria',
                          child: Text('Taxa / Diária'),
                        ),
                        DropdownMenuItem(value: 'outro', child: Text('Outro')),
                      ],
                      onChanged: (val) {
                        setState(() => _selectedTipoItemFilter = val);
                        _loadItensImportados(append: false);
                      },
                    ),
                  ),
                ),
              ),
              FilterChip(
                label: const Text('Apenas Duplicidades'),
                selected: _onlyDuplicidades,
                onSelected: (val) {
                  setState(() => _onlyDuplicidades = val);
                  _loadItensImportados(append: false);
                },
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    context.go('/busca?importacao=${widget.importacaoId}'),
                icon: const Icon(Icons.manage_search_rounded, size: 18),
                label: const Text('Busca Global Full-Text'),
              ),
            ],
          ),

          const SizedBox(height: AppSpacingMd),

          Expanded(
            child: PaginatedTable<Map<String, dynamic>>(
              minWidth: 980,
              isLoading: _itensLoading,
              hasMore: _itensHasMore,
              onLoadMore: () => _loadItensImportados(append: true),
              onRowTap: (item) {
                final contaId = item['conta']?.toString();
                if (contaId != null && contaId.isNotEmpty) {
                  context.go('/contas/$contaId');
                }
              },
              emptyMessage: _shouldPoll(_importacao?['status']?.toString())
                  ? 'Aguardando conclusão do processamento...'
                  : 'Nenhum item encontrado para os filtros selecionados',
              emptySubtitle: _shouldPoll(_importacao?['status']?.toString())
                  ? 'Os itens aparecerão automaticamente assim que os lotes forem gravados.'
                  : 'Clique em "Busca Global Full-Text" ou limpe os filtros acima.',
              columns: const [
                DataColumn(label: Text('Linha'), numeric: true),
                DataColumn(label: Text('Conta')),
                DataColumn(label: Text('Código')),
                DataColumn(label: Text('Descrição do Item')),
                DataColumn(label: Text('Tipo')),
                DataColumn(label: Text('Qtd'), numeric: true),
                DataColumn(label: Text('Apresentado'), numeric: true),
                DataColumn(label: Text('Liberado'), numeric: true),
                DataColumn(label: Text('Glosado'), numeric: true),
              ],
              data: _itensImportados,
              rowBuilder: (item, _) {
                final isDup = item['possivel_duplicidade'] == true;
                final contaNum = item['_conta_numero']?.toString() ?? '';

                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        '${item['linha_origem'] ?? '—'}',
                        style: AppTypography.code.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        contaNum.isNotEmpty ? contaNum : 'Abrir conta',
                        style: AppTypography.code.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        item['codigo_item']?.toString() ?? '—',
                        style: AppTypography.code,
                      ),
                    ),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                item['descricao']?.toString() ?? '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isDup) ...[
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Possível repetição preservada',
                                child: Icon(
                                  Icons.content_copy_rounded,
                                  size: 14,
                                  color: appColors.warning,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    DataCell(
                      TipoItemChip(
                        tipo: item['tipo_item']?.toString() ?? 'outro',
                      ),
                    ),
                    DataCell(
                      Text(
                        NumberFormatter.formatDecimal(item['quantidade']),
                        style: AppTypography.monetarySmall,
                      ),
                    ),
                    DataCell(
                      Text(
                        CurrencyFormatter.format(item['valor_total']),
                        style: AppTypography.monetarySmall,
                      ),
                    ),
                    DataCell(
                      Text(
                        CurrencyFormatter.format(item['valor_liberado']),
                        style: AppTypography.monetarySmall.copyWith(
                          color: cs.secondary,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        CurrencyFormatter.format(item['valor_glosado']),
                        style: AppTypography.monetarySmall.copyWith(
                          color: AppColors.statusGlosaAplicada,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricAuditRow extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;
  final Color? valueColor;

  const _MetricAuditRow({
    required this.label,
    required this.value,
    this.monospace = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final display = value.trim().isEmpty ? '—' : value;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 210,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              display,
              style: monospace
                  ? AppTypography.code.copyWith(
                      color: valueColor ?? cs.onSurface,
                    )
                  : theme.textTheme.bodyMedium?.copyWith(
                      color: valueColor ?? cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InvariantCheckTile extends StatelessWidget {
  final String title;
  final int count;
  final String okLabel;
  final String alertLabel;
  final bool severityError;

  const _InvariantCheckTile({
    required this.title,
    required this.count,
    required this.okLabel,
    required this.alertLabel,
    required this.severityError,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final isOk = count == 0;
    final color = isOk
        ? appColors.success
        : (severityError ? cs.error : appColors.warning);

    return Row(
      children: [
        Icon(
          isOk
              ? Icons.check_circle_rounded
              : (severityError
                  ? Icons.error_outline_rounded
                  : Icons.warning_amber_rounded),
          color: color,
          size: 22,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                isOk ? okLabel : alertLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        StatusChip(
          label: isOk ? 'OK' : '$count',
          backgroundColor: color.withValues(alpha: 0.14),
          textColor: color,
        ),
      ],
    );
  }
}
