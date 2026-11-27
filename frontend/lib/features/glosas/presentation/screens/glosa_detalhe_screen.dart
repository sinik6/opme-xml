import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/core/utils/web_download.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';

/// Tela executiva de Detalhe, Tratativa/Recurso e Auditoria de Glosa (`SPEC.md`).
class GlosaDetalheScreen extends ConsumerStatefulWidget {
  final String glosaId;

  const GlosaDetalheScreen({
    super.key,
    required this.glosaId,
  });

  @override
  ConsumerState<GlosaDetalheScreen> createState() => _GlosaDetalheScreenState();
}

class _GlosaDetalheScreenState extends ConsumerState<GlosaDetalheScreen> {
  static const List<String> validStatuses = <String>[
    'aplicada',
    'aceita',
    'nao_aceita',
    'em_recurso',
    'recuperada_parcial',
    'recuperada_total',
    'encerrada',
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _valorRecuperadoController =
      TextEditingController();
  final TextEditingController _justificativaController =
      TextEditingController();

  Map<String, dynamic>? _glosa;
  List<Map<String, dynamic>> _historico = <Map<String, dynamic>>[];

  bool _isLoading = true;
  bool _isSaving = false;
  String? _downloadingAnexoKey;
  String? _errorMessage;

  String _selectedStatus = 'aplicada';
  DateTime? _dataRecurso;
  DateTime? _dataResposta;

  @override
  void initState() {
    super.initState();
    _loadDetalhe();
  }

  @override
  void didUpdateWidget(covariant GlosaDetalheScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.glosaId != widget.glosaId) {
      _loadDetalhe();
    }
  }

  @override
  void dispose() {
    _valorRecuperadoController.dispose();
    _justificativaController.dispose();
    super.dispose();
  }

  static String _sanitizeStatus(dynamic rawStatus) {
    final normalized = (rawStatus?.toString() ?? '').trim().toLowerCase();
    if (validStatuses.contains(normalized)) {
      return normalized;
    }
    return 'aplicada';
  }

  static String? _nonEmpty(dynamic value) {
    if (value == null) return null;
    final str = value.toString().trim();
    return str.isEmpty ? null : str;
  }

  Future<void> _loadDetalhe({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait<dynamic>([
        api.getGlosa(widget.glosaId),
        api.getGlosaHistorico(widget.glosaId),
      ]);

      final glosaData = results[0] as Map<String, dynamic>;
      final historicoData = results[1] as List<Map<String, dynamic>>;

      if (!mounted) return;
      final safeStatus = _sanitizeStatus(glosaData['status']);

      setState(() {
        _glosa = glosaData;
        _historico = historicoData;
        _selectedStatus = safeStatus;
        _valorRecuperadoController.text =
            CurrencyFormatter.formatForInput(glosaData['valor_recuperado']);
        _justificativaController.text =
            glosaData['justificativa']?.toString() ?? '';
        _dataRecurso =
            DateFormatter.parse(glosaData['data_recurso']?.toString());
        _dataResposta =
            DateFormatter.parse(glosaData['data_resposta']?.toString());
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      final msg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar os detalhes desta glosa.',
      );
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = msg;
      });
    }
  }

  bool _statusRequiresJustificativa(String status) {
    return status == 'aceita' ||
        status == 'nao_aceita' ||
        status == 'em_recurso';
  }

  Future<void> _pickDate({required bool isRecurso}) async {
    final now = DateTime.now();
    final initial = isRecurso ? (_dataRecurso ?? now) : (_dataResposta ?? now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 3, 12, 31),
      helpText: isRecurso
          ? 'Data de envio do recurso'
          : 'Data da resposta da operadora',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isRecurso) {
        _dataRecurso = picked;
      } else {
        _dataResposta = picked;
      }
    });
  }

  Future<void> _salvarAlteracoes({
    required AuthState authState,
    String? overrideStatus,
  }) async {
    if (!authState.podeEditar || _isSaving) return;

    final targetStatus = _sanitizeStatus(overrideStatus ?? _selectedStatus);
    if (overrideStatus != null) {
      setState(() {
        _selectedStatus = targetStatus;
        if (targetStatus == 'em_recurso' && _dataRecurso == null) {
          _dataRecurso = DateTime.now();
        }
      });
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final justificativaClean = _justificativaController.text.trim();
    if (_statusRequiresJustificativa(targetStatus) &&
        justificativaClean.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Informe a justificativa do hospital para o status "${GlosaStatusChips.formatStatus(targetStatus)}".',
          ),
        ),
      );
      return;
    }

    final valorRecuperadoDec =
        CurrencyFormatter.parse(_valorRecuperadoController.text);
    if (valorRecuperadoDec < Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('O valor recuperado não pode ser negativo.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final api = ref.read(apiClientProvider);
      final payload = <String, dynamic>{
        'status': targetStatus,
        'valor_recuperado': valorRecuperadoDec.toStringAsFixed(2),
        'justificativa': justificativaClean,
        'data_recurso': _dataRecurso != null
            ? DateFormatter.formatForApi(_dataRecurso)
            : null,
        'data_resposta': _dataResposta != null
            ? DateFormatter.formatForApi(_dataResposta)
            : null,
        if (authState.user != null) 'usuario_responsavel': authState.user!.id,
      };

      await api.updateGlosa(widget.glosaId, payload);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tratativa da glosa salva com sucesso.'),
        ),
      );
      await _loadDetalhe(silent: true);
    } catch (e) {
      if (!mounted) return;
      final errMsg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível atualizar a glosa.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg)),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _downloadAnexo({
    required String keyId,
    required String pathOrUrl,
    required String fallbackFileName,
  }) async {
    if (_downloadingAnexoKey != null) return;
    setState(() => _downloadingAnexoKey = keyId);
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.downloadProtectedMedia(pathOrUrl);
      final bytes = Uint8List.fromList(response.data ?? const <int>[]);
      final fileName = extractDownloadFileName(
        response.headers.map,
        fallback: fallbackFileName,
      );
      await downloadBytesInBrowser(bytes, fileName);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download iniciado: $fileName')),
      );
    } catch (e) {
      if (!mounted) return;
      final errMsg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Falha ao baixar o anexo.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg)),
      );
    } finally {
      if (mounted) {
        setState(() => _downloadingAnexoKey = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _loadDetalhe();
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _buildBody(context, authState),
    );
  }

  Widget _buildBody(BuildContext context, AuthState authState) {
    if (_isLoading) {
      return _buildLoadingSkeleton(context);
    }

    if (_errorMessage != null || _glosa == null) {
      return _buildErrorState(context);
    }

    final g = _glosa!;
    final safeStatus = _sanitizeStatus(g['status']);
    final anexosRaw = g['anexos'];
    final anexosList = anexosRaw is List ? anexosRaw : const <dynamic>[];

    return RefreshIndicator(
      onRefresh: () => _loadDetalhe(silent: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FadeSlideIn(
              child: _buildHeaderCard(context, g, safeStatus),
            ),
            const SizedBox(height: AppSpacingMd),
            FadeSlideIn(
              delay: const Duration(milliseconds: 50),
              child: _buildKpiRow(context, g),
            ),
            const SizedBox(height: AppSpacingLg),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 980;
                final leftColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 90),
                      child: _buildMotivoOperadoraCard(context, g),
                    ),
                    if (anexosList.isNotEmpty) ...[
                      const SizedBox(height: AppSpacingLg),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 120),
                        child: _buildAnexosCard(context, anexosList),
                      ),
                    ],
                    const SizedBox(height: AppSpacingLg),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 140),
                      child: _buildTratativaFormCard(context, authState),
                    ),
                  ],
                );

                final rightColumn = FadeSlideIn(
                  delay: const Duration(milliseconds: 160),
                  child: _buildHistoricoCard(context),
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: leftColumn),
                      const SizedBox(width: AppSpacingLg),
                      Expanded(flex: 5, child: rightColumn),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    leftColumn,
                    const SizedBox(height: AppSpacingLg),
                    rightColumn,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SkeletonCard(height: 112),
          const SizedBox(height: AppSpacingMd),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1024
                  ? 4
                  : (constraints.maxWidth >= 600 ? 2 : 1);
              final width =
                  (constraints.maxWidth - (AppSpacingMd * (cols - 1))) / cols;
              return Wrap(
                spacing: AppSpacingMd,
                runSpacing: AppSpacingMd,
                children: List.generate(
                  4,
                  (_) => SizedBox(
                    width: width,
                    child: const SkeletonCard(height: 128),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacingLg),
          const SkeletonCard(height: 220),
          const SizedBox(height: AppSpacingLg),
          const SkeletonCard(height: 280),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingXl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacingXl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 32,
                      color: cs.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: AppSpacingMd),
                  Text(
                    'Não foi possível carregar a glosa',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage ??
                        'O registro solicitado não foi encontrado ou você não possui permissão para esta unidade.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacingLg),
                  Wrap(
                    spacing: AppSpacingSm,
                    runSpacing: AppSpacingSm,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => context.go('/glosas'),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Voltar para Glosas'),
                      ),
                      FilledButton.icon(
                        onPressed: _loadDetalhe,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(
    BuildContext context,
    Map<String, dynamic> g,
    String safeStatus,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final itemCodigo =
        _nonEmpty(g['item_codigo']) ?? _nonEmpty(g['codigo_item']) ?? 'ITEM';
    final itemDescricao = _nonEmpty(g['item_descricao']) ??
        _nonEmpty(g['descricao']) ??
        'Detalhamento de glosa hospitalar';
    final contaId = _nonEmpty(g['conta']);
    final contaNumero = _nonEmpty(g['conta_numero']);
    final unidadeNome = _nonEmpty(g['unidade_nome']);
    final convenioNome = _nonEmpty(g['convenio_nome']);

    final shortContaFallback = contaId != null
        ? (contaId.length > 8 ? contaId.substring(0, 8) : contaId)
        : '—';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.go('/glosas'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 17),
                      label: const Text('Voltar para Glosas'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacingMd),
                    GlosaStatusChips.build(safeStatus, isSelected: true),
                  ],
                ),
                Wrap(
                  spacing: AppSpacingSm,
                  runSpacing: AppSpacingXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (contaId != null)
                      TextButton.icon(
                        onPressed: () => context.go('/contas/$contaId'),
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: Text(
                          'Abrir Conta ${contaNumero ?? shortContaFallback}',
                        ),
                      ),
                    IconButton(
                      onPressed:
                          _isSaving ? null : () => _loadDetalhe(silent: true),
                      tooltip: 'Recarregar dados',
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadiusSm),
                  ),
                  child: Text(
                    itemCodigo,
                    style: AppTypography.code.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacingMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        itemDescricao,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: AppSpacingMd,
                        runSpacing: 4,
                        children: [
                          if (unidadeNome != null)
                            _MetaBadge(
                              icon: Icons.domain_rounded,
                              label: unidadeNome,
                            ),
                          if (convenioNome != null)
                            _MetaBadge(
                              icon: Icons.handshake_outlined,
                              label: convenioNome,
                            ),
                          if (contaNumero != null)
                            _MetaBadge(
                              icon: Icons.tag_rounded,
                              label: 'Conta $contaNumero',
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiRow(BuildContext context, Map<String, dynamic> g) {
    final valorGlosadoDec = CurrencyFormatter.toDecimal(g['valor_glosado']);
    final valorRecuperadoDec =
        CurrencyFormatter.toDecimal(g['valor_recuperado']);
    final glosaLiquidaDec = g['glosa_liquida'] != null
        ? CurrencyFormatter.toDecimal(g['glosa_liquida'])
        : (valorGlosadoDec - valorRecuperadoDec);

    final Decimal percRecuperacaoDec = g['percentual_recuperacao'] != null
        ? CurrencyFormatter.toDecimal(g['percentual_recuperacao'])
        : (valorGlosadoDec > Decimal.zero
            ? ((valorRecuperadoDec * Decimal.fromInt(100)) / valorGlosadoDec)
                .toDecimal(scaleOnInfinitePrecision: 2)
            : Decimal.zero);

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Valor Glosado',
        formattedValue: CurrencyFormatter.format(valorGlosadoDec),
        subtitle: 'Valor contestado pela operadora',
        icon: Icons.report_problem_outlined,
        accentColor: AppColors.statusGlosaAplicada,
      ),
      AnimatedKpiCard(
        title: 'Valor Recuperado',
        formattedValue: CurrencyFormatter.format(valorRecuperadoDec),
        subtitle: 'Revertido após auditoria/recurso',
        icon: Icons.published_with_changes_rounded,
        accentColor: context.appColors.success,
      ),
      AnimatedKpiCard(
        title: 'Glosa Líquida',
        formattedValue: CurrencyFormatter.format(glosaLiquidaDec),
        subtitle: 'Saldo remanescente da glosa',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: context.appColors.warning,
      ),
      AnimatedKpiCard(
        title: '% Recuperação',
        formattedValue:
            NumberFormatter.formatPercent(percRecuperacaoDec, decimalDigits: 2),
        subtitle: 'Índice de reversão financeira',
        icon: Icons.insights_rounded,
        accentColor: context.colorScheme.primary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 1080
            ? 4
            : (constraints.maxWidth >= 600 ? 2 : 1);
        const spacing = AppSpacingMd;
        final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children:
              cards.map((c) => SizedBox(width: width, child: c)).toList(),
        );
      },
    );
  }

  Widget _buildMotivoOperadoraCard(
    BuildContext context,
    Map<String, dynamic> g,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final codMotivo =
        _nonEmpty(g['codigo_motivo']) ?? _nonEmpty(g['motivo_codigo']) ?? '—';
    final descMotivo = _nonEmpty(g['descricao_motivo']) ??
        _nonEmpty(g['motivo_descricao']) ??
        'Não informado';
    final justificativaOperadora = _nonEmpty(g['justificativa_operadora']) ??
        'Nenhuma justificativa detalhada informada pela operadora.';
    final dataGlosaFormatted = DateFormatter.format(g['data_glosa']);
    final responsavelNome =
        _nonEmpty(g['usuario_responsavel_nome']) ?? 'Não atribuído';
    final atualizadoEm = DateFormatter.formatDateTime(g['atualizado_em']);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.assignment_late_outlined,
                  size: 20,
                  color: cs.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Motivo TISS & Parecer da Operadora',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            Divider(color: cs.outlineVariant, height: 1),
            const SizedBox(height: AppSpacingMd),
            _DetailFieldRow(
              label: 'Código do Motivo',
              value: codMotivo,
              isCode: true,
            ),
            _DetailFieldRow(
              label: 'Descrição do Motivo',
              value: descMotivo,
            ),
            _DetailFieldRow(
              label: 'Parecer da Operadora',
              value: justificativaOperadora,
            ),
            _DetailFieldRow(
              label: 'Data da Glosa',
              value: dataGlosaFormatted.isEmpty ? '—' : dataGlosaFormatted,
              isCode: true,
            ),
            _DetailFieldRow(
              label: 'Responsável Interno',
              value: responsavelNome,
            ),
            if (atualizadoEm.isNotEmpty)
              _DetailFieldRow(
                label: 'Última Atualização',
                value: atualizadoEm,
                isCode: true,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnexosCard(BuildContext context, List<dynamic> anexosList) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.attach_file_rounded, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  'Documentos e Anexos Comprobatórios (${anexosList.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            ...anexosList.asMap().entries.map((entry) {
              final idx = entry.key;
              final raw = entry.value;
              String pathOrUrl = '';
              String nomeExibicao = 'anexo_${idx + 1}';
              String? criadoEmStr;

              if (raw is Map) {
                pathOrUrl = _nonEmpty(raw['arquivo']) ??
                    _nonEmpty(raw['url']) ??
                    _nonEmpty(raw['path']) ??
                    '';
                nomeExibicao = _nonEmpty(raw['nome_original']) ??
                    _nonEmpty(raw['nome']) ??
                    (pathOrUrl.isNotEmpty
                        ? pathOrUrl.split('/').last
                        : 'anexo_${idx + 1}');
                criadoEmStr = DateFormatter.formatDateTime(raw['criado_em']);
              } else if (raw != null) {
                pathOrUrl = raw.toString().trim();
                if (pathOrUrl.isNotEmpty) {
                  nomeExibicao = pathOrUrl.split('/').last;
                }
              }

              final keyId = 'anexo_$idx';
              final isDownloading = _downloadingAnexoKey == keyId;

              return Container(
                margin: EdgeInsets.only(top: idx == 0 ? 0 : AppSpacingSm),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingMd,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 20,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nomeExibicao,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (criadoEmStr != null && criadoEmStr.isNotEmpty)
                            Text(
                              'Enviado em $criadoEmStr',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: (pathOrUrl.isEmpty || isDownloading)
                          ? null
                          : () => _downloadAnexo(
                                keyId: keyId,
                                pathOrUrl: pathOrUrl,
                                fallbackFileName: nomeExibicao,
                              ),
                      icon: isDownloading
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded, size: 17),
                      label: Text(isDownloading ? 'Baixando...' : 'Baixar'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildTratativaFormCard(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final canEdit = authState.podeEditar;
    final safeSelectedStatus = _sanitizeStatus(_selectedStatus);
    final requiresJustificativa =
        _statusRequiresJustificativa(safeSelectedStatus);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.gavel_rounded, size: 20, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tratativa e Recurso do Hospital',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (!canEdit) ...[
                const SizedBox(height: AppSpacingMd),
                Container(
                  padding: const EdgeInsets.all(AppSpacingMd),
                  decoration: BoxDecoration(
                    color: appColors.infoContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(
                      color: appColors.info.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: appColors.info,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Visualização somente leitura. Alterações de status e recursos exigem perfil Faturamento/Glosa ou Administrador.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacingMd),
              LayoutBuilder(
                builder: (context, constraints) {
                  final twoCols = constraints.maxWidth >= 560;
                  final fieldWidth = twoCols
                      ? (constraints.maxWidth - AppSpacingMd) / 2
                      : constraints.maxWidth;

                  return Wrap(
                    spacing: AppSpacingMd,
                    runSpacing: AppSpacingMd,
                    children: [
                      SizedBox(
                        width: fieldWidth,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Status da Glosa',
                            prefixIcon: Icon(Icons.flag_outlined, size: 19),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: safeSelectedStatus,
                              isExpanded: true,
                              isDense: true,
                              items: validStatuses.map((st) {
                                return DropdownMenuItem<String>(
                                  value: st,
                                  child: Text(
                                    GlosaStatusChips.formatStatus(st),
                                  ),
                                );
                              }).toList(),
                              onChanged: (!canEdit || _isSaving)
                                  ? null
                                  : (val) {
                                      if (val != null) {
                                        setState(() {
                                          _selectedStatus =
                                              _sanitizeStatus(val);
                                        });
                                      }
                                    },
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: fieldWidth,
                        child: TextFormField(
                          controller: _valorRecuperadoController,
                          enabled: canEdit && !_isSaving,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: AppTypography.monetary,
                          decoration: const InputDecoration(
                            labelText: 'Valor Recuperado (R\$)',
                            prefixText: 'R\$ ',
                            hintText: '0,00',
                          ),
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) return null;
                            final parsed = CurrencyFormatter.parse(val);
                            if (parsed < Decimal.zero) {
                              return 'Informe um valor igual ou maior que zero.';
                            }
                            return null;
                          },
                        ),
                      ),
                      SizedBox(
                        width: fieldWidth,
                        child: _FormDateSelector(
                          label: 'Data do Recurso',
                          value: _dataRecurso,
                          enabled: canEdit && !_isSaving,
                          onPick: () => _pickDate(isRecurso: true),
                          onClear: _dataRecurso == null
                              ? null
                              : () => setState(() => _dataRecurso = null),
                        ),
                      ),
                      SizedBox(
                        width: fieldWidth,
                        child: _FormDateSelector(
                          label: 'Data da Resposta',
                          value: _dataResposta,
                          enabled: canEdit && !_isSaving,
                          onPick: () => _pickDate(isRecurso: false),
                          onClear: _dataResposta == null
                              ? null
                              : () => setState(() => _dataResposta = null),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacingMd),
              TextFormField(
                controller: _justificativaController,
                enabled: canEdit && !_isSaving,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: requiresJustificativa
                      ? 'Justificativa Técnica / Recurso do Hospital *'
                      : 'Justificativa Técnica / Observações do Hospital',
                  hintText:
                      'Descreva os argumentos clínicos, códigos TUSS/ANVISA, nota fiscal ou autorização prévia...',
                  alignLabelWithHint: true,
                ),
                validator: (val) {
                  if (requiresJustificativa &&
                      (val == null || val.trim().isEmpty)) {
                    return 'Justificativa obrigatória para "${GlosaStatusChips.formatStatus(safeSelectedStatus)}".';
                  }
                  return null;
                },
              ),
              if (canEdit) ...[
                const SizedBox(height: AppSpacingLg),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacingSm,
                  runSpacing: AppSpacingSm,
                  children: [
                    Wrap(
                      spacing: AppSpacingSm,
                      runSpacing: AppSpacingSm,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _salvarAlteracoes(
                                    authState: authState,
                                    overrideStatus: 'aceita',
                                  ),
                          icon: const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 17,
                          ),
                          label: const Text('Aceitar Glosa'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.statusGlosaAceita,
                            side: const BorderSide(
                              color: AppColors.statusGlosaAceita,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _salvarAlteracoes(
                                    authState: authState,
                                    overrideStatus: 'nao_aceita',
                                  ),
                          icon: const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                          ),
                          label: const Text('Não Aceitar'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: appColors.warning,
                            side: BorderSide(color: appColors.warning),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _salvarAlteracoes(
                                    authState: authState,
                                    overrideStatus: 'em_recurso',
                                  ),
                          icon: const Icon(Icons.gavel_rounded, size: 17),
                          label: const Text('Abrir Recurso'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.statusEmRecurso,
                            side: const BorderSide(
                              color: AppColors.statusEmRecurso,
                            ),
                          ),
                        ),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: _isSaving
                          ? null
                          : () => _salvarAlteracoes(authState: authState),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(
                        _isSaving ? 'Salvando...' : 'Salvar Alterações',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoricoCard(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history_edu_rounded, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Trilha de Auditoria (${_historico.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Histórico imutável de alterações (django-simple-history)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacingMd),
            Divider(color: cs.outlineVariant, height: 1),
            const SizedBox(height: AppSpacingMd),
            if (_historico.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacingXl),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.timeline_rounded,
                        size: 38,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.55),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Nenhuma movimentação histórica registrada.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Column(
                children: _historico.asMap().entries.map((entry) {
                  final index = entry.key;
                  final item = entry.value;
                  final isLast = index == _historico.length - 1;

                  final historyType =
                      _nonEmpty(item['history_type']) ?? '~';
                  final (typeLabel, typeIcon, typeColor) =
                      switch (historyType) {
                    '+' => (
                      'Registro criado',
                      Icons.add_circle_outline_rounded,
                      appColors.info,
                    ),
                    '-' => (
                      'Registro removido',
                      Icons.remove_circle_outline_rounded,
                      cs.error,
                    ),
                    _ => (
                      'Tratativa atualizada',
                      Icons.edit_note_rounded,
                      cs.primary,
                    ),
                  };

                  final dateStr =
                      DateFormatter.formatDateTime(item['history_date']);
                  final userNome = _nonEmpty(item['history_user_nome']) ??
                      (item['history_user'] != null
                          ? 'Usuário #${item['history_user']}'
                          : 'Sistema OPME');
                  final histStatus = _sanitizeStatus(item['status']);
                  final histRecuperado =
                      CurrencyFormatter.toDecimal(item['valor_recuperado']);
                  final histJustificativa = _nonEmpty(item['justificativa']);

                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 32,
                          child: Column(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: typeColor.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: typeColor.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Icon(
                                  typeIcon,
                                  size: 15,
                                  color: typeColor,
                                ),
                              ),
                              if (!isLast)
                                Expanded(
                                  child: Container(
                                    width: 2,
                                    color: cs.outlineVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: isLast ? 0 : AppSpacingLg,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(AppSpacingMd),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(AppRadiusMd),
                                border: Border.all(color: cs.outlineVariant),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        typeLabel,
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: cs.onSurface,
                                        ),
                                      ),
                                      Text(
                                        dateStr.isEmpty ? '—' : dateStr,
                                        style: AppTypography.code.copyWith(
                                          fontSize: 11.5,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Por $userNome',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      GlosaStatusChips.build(histStatus),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: appColors.successContainer
                                              .withValues(alpha: 0.45),
                                          borderRadius: BorderRadius.circular(
                                            AppRadiusSm,
                                          ),
                                        ),
                                        child: Text(
                                          'Rec.: ${CurrencyFormatter.format(histRecuperado)}',
                                          style:
                                              AppTypography.monetarySmall.copyWith(
                                            color: appColors.success,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (histJustificativa != null) ...[
                                    const SizedBox(height: 10),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: cs.surface,
                                        borderRadius: BorderRadius.circular(
                                          AppRadiusSm,
                                        ),
                                        border: Border(
                                          left: BorderSide(
                                            color: cs.primary,
                                            width: 3,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        histJustificativa,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: cs.onSurface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaBadge({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}

class _DetailFieldRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isCode;

  const _DetailFieldRow({
    required this.label,
    required this.value,
    this.isCode = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 175,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SelectableText(
              value,
              style: isCode
                  ? AppTypography.code.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodyMedium?.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _FormDateSelector extends StatelessWidget {
  final String label;
  final DateTime? value;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  const _FormDateSelector({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onPick,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final formatted = value != null ? DateFormatter.format(value) : '';

    return InkWell(
      onTap: enabled ? onPick : null,
      borderRadius: BorderRadius.circular(AppRadiusMd),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: enabled,
          prefixIcon: const Icon(Icons.event_outlined, size: 19),
          suffixIcon: (enabled && onClear != null)
              ? IconButton(
                  tooltip: 'Limpar data',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: onClear,
                )
              : null,
        ),
        child: Text(
          formatted.isEmpty ? 'Não informada' : formatted,
          style: formatted.isEmpty
              ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                  )
              : AppTypography.code.copyWith(color: cs.onSurface),
        ),
      ),
    );
  }
}
