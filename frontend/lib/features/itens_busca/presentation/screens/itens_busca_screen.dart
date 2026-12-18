import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela executiva de Busca Rápida Unificada de Itens e OPME (`/api/v1/busca/`).
class ItensBuscaScreen extends ConsumerStatefulWidget {
  const ItensBuscaScreen({super.key});

  @override
  ConsumerState<ItensBuscaScreen> createState() => _ItensBuscaScreenState();
}

class _ItensBuscaScreenState extends ConsumerState<ItensBuscaScreen> {
  static const List<FilterChipOption> _tipoOptions = [
    FilterChipOption(
      value: 'opme',
      label: 'OPME',
      icon: Icons.medical_services_outlined,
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
      value: 'agregado_mat_med_opme',
      label: 'Agregado MAT/MED/OPME',
      icon: Icons.layers_outlined,
    ),
    FilterChipOption(
      value: 'outro',
      label: 'Outro',
      icon: Icons.category_outlined,
    ),
  ];

  static const List<FilterChipOption> _statusGlosaOptions = [
    FilterChipOption(
      value: 'aplicada',
      label: 'Aplicada',
      icon: Icons.error_outline_rounded,
    ),
    FilterChipOption(
      value: 'nao_aceita',
      label: 'Não Aceita',
      icon: Icons.warning_amber_rounded,
    ),
    FilterChipOption(
      value: 'em_recurso',
      label: 'Em Recurso',
      icon: Icons.gavel_rounded,
    ),
    FilterChipOption(
      value: 'recuperada_parcial',
      label: 'Recuperada Parcial',
      icon: Icons.trending_up_rounded,
    ),
    FilterChipOption(
      value: 'recuperada_total',
      label: 'Recuperada Total',
      icon: Icons.verified_rounded,
    ),
    FilterChipOption(
      value: 'aceita',
      label: 'Aceita',
      icon: Icons.check_circle_outline_rounded,
    ),
    FilterChipOption(
      value: 'encerrada',
      label: 'Encerrada',
      icon: Icons.lock_outline_rounded,
    ),
  ];

  static const List<String> _sugestoesRapidas = [
    'STENT',
    'CATETER',
    'PARAFUSO',
    'PROPOFOL',
    'DIARIA',
    'ANVISA',
  ];

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;
  int _activeRequestToken = 0;

  List<Map<String, dynamic>> _results = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _convenios = <Map<String, dynamic>>[];

  bool _isLoading = false;
  bool _hasSearched = false;
  String? _errorMessage;
  String? _nextCursor;
  bool _hasMore = false;
  String? _tipoBusca;
  int _totalEncontrado = 0;

  String? _selectedTipo;
  String? _selectedStatusGlosa;
  String? _selectedConvenioId;
  DateTime? _dataInicio;
  DateTime? _dataFim;

  @override
  void initState() {
    super.initState();
    _loadConvenios();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadConvenios() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true, pageSize: 200);
      final rawList = res['results'] as List? ?? const [];
      final parsed = rawList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted) {
        setState(() => _convenios = parsed);
      }
    } catch (_) {
      // Mantém busca operante mesmo sem lista auxiliar de convênios.
    }
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();

    final trimmed = value.trim();
    if (trimmed.length < 2) {
      _activeRequestToken++;
      if (_isLoading ||
          _errorMessage != null ||
          (trimmed.isEmpty && (_hasSearched || _results.isNotEmpty))) {
        setState(() {
          _isLoading = false;
          _errorMessage = null;
          if (trimmed.isEmpty) {
            _hasSearched = false;
            _results = <Map<String, dynamic>>[];
            _nextCursor = null;
            _hasMore = false;
            _tipoBusca = null;
            _totalEncontrado = 0;
          }
        });
      }
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _triggerFreshSearch();
      }
    });
  }

  void _triggerFreshSearch() {
    _debounceTimer?.cancel();
    final trimmed = _searchController.text.trim();
    if (trimmed.length < 2) {
      setState(() {
        _results = <Map<String, dynamic>>[];
        _nextCursor = null;
        _hasMore = false;
        _tipoBusca = null;
        _totalEncontrado = 0;
        _hasSearched = false;
        _errorMessage = null;
      });
      return;
    }
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    _search(append: false);
  }

  Future<void> _search({required bool append}) async {
    final q = _searchController.text.trim();
    if (q.length < 2) return;
    if (append && (_isLoading || _nextCursor == null || _nextCursor!.isEmpty)) {
      return;
    }

    final requestToken = ++_activeRequestToken;

    setState(() {
      _isLoading = true;
      _hasSearched = true;
      if (!append) {
        _errorMessage = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final globalUnidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);

      final response = await api.buscarItens(
        q: q,
        tipo: _selectedTipo,
        unidadeId: globalUnidadeId,
        convenioId: _selectedConvenioId,
        statusGlosa: _selectedStatusGlosa,
        dataInicio:
            _dataInicio != null ? DateFormatter.formatForApi(_dataInicio) : null,
        dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim) : null,
        cursor: append ? _nextCursor : null,
        pageSize: pageSize,
      );

      if (!mounted || requestToken != _activeRequestToken) return;

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final nextCursor = response['next_cursor'] as String?;
      final tipoBusca = response['tipo_busca']?.toString();
      final total =
          int.tryParse((response['total'] ?? parsed.length).toString()) ??
              parsed.length;

      setState(() {
        _results =
            append ? <Map<String, dynamic>>[..._results, ...parsed] : parsed;
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null && nextCursor.isNotEmpty;
        _tipoBusca = tipoBusca;
        _totalEncontrado = total;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || requestToken != _activeRequestToken) return;
      final message = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível executar a busca de itens.',
      );
      setState(() {
        _isLoading = false;
        if (!append) {
          _errorMessage = message;
        }
      });
      if (append) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    }
  }

  void _clearAllFilters() {
    setState(() {
      _selectedTipo = null;
      _selectedStatusGlosa = null;
      _selectedConvenioId = null;
      _dataInicio = null;
      _dataFim = null;
    });
    if (_searchController.text.trim().length >= 2) {
      _triggerFreshSearch();
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart
        ? (_dataInicio ?? _dataFim ?? now)
        : (_dataFim ?? _dataInicio ?? now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: isStart ? 'Utilização a partir de' : 'Utilização até',
    );
    if (picked == null || !mounted) return;

    setState(() {
      if (isStart) {
        _dataInicio = picked;
        if (_dataFim != null && _dataFim!.isBefore(picked)) {
          _dataFim = picked;
        }
      } else {
        _dataFim = picked;
        if (_dataInicio != null && _dataInicio!.isAfter(picked)) {
          _dataInicio = picked;
        }
      }
    });
    if (_searchController.text.trim().length >= 2) {
      _triggerFreshSearch();
    }
  }

  int get _activeFiltersCount {
    var count = 0;
    if (_selectedTipo != null && _selectedTipo!.isNotEmpty) count++;
    if (_selectedStatusGlosa != null && _selectedStatusGlosa!.isNotEmpty) {
      count++;
    }
    if (_selectedConvenioId != null && _selectedConvenioId!.isNotEmpty) {
      count++;
    }
    if (_dataInicio != null) count++;
    if (_dataFim != null) count++;
    return count;
  }

  /// Extrai com segurança o UUID da conta quer `item['conta']` seja `String` ou `Map`.
  static String? _extractContaId(Map<String, dynamic> item) {
    final rawConta = item['conta'];
    if (rawConta is Map) {
      final id = rawConta['id']?.toString().trim();
      if (id != null && id.isNotEmpty) return id;
    } else if (rawConta != null) {
      final id = rawConta.toString().trim();
      if (id.isNotEmpty) return id;
    }
    final fallback = item['conta_id']?.toString().trim();
    return (fallback != null && fallback.isNotEmpty) ? fallback : null;
  }

  /// Extrai com segurança o rótulo legível da Conta/Guia sem quebrar se `conta` for UUID `String`.
  static (String, String) _extractContaDisplay(Map<String, dynamic> item) {
    String numeroConta = (item['conta_numero']?.toString() ?? '').trim();
    String numeroGuia = (item['conta_guia']?.toString() ?? '').trim();

    final rawConta = item['conta'];
    if (rawConta is Map) {
      if (numeroConta.isEmpty) {
        numeroConta = (rawConta['numero_conta']?.toString() ?? '').trim();
      }
      if (numeroGuia.isEmpty) {
        numeroGuia = (rawConta['numero_guia']?.toString() ?? '').trim();
      }
    }

    if (numeroConta.isEmpty) {
      final contaId = _extractContaId(item);
      if (contaId != null) {
        numeroConta = '#${StringFormatter.truncate(contaId, 8, ellipsis: '')}';
      } else {
        numeroConta = '—';
      }
    }

    return (numeroConta, numeroGuia);
  }

  static (Color, IconData, String) _resolveTipoBuscaBadge(
    String? tipoBusca,
    BuildContext context,
  ) {
    final cs = Theme.of(context).colorScheme;
    final ext = context.appColors;
    switch ((tipoBusca ?? '').trim().toLowerCase()) {
      case 'codigo_exato':
        return (ext.success, Icons.tag_rounded, 'Código Exato');
      case 'prefixo_codigo':
        return (ext.info, Icons.short_text_rounded, 'Prefixo de Código');
      case 'fulltext_trigram':
        return (
          cs.primary,
          Icons.manage_search_rounded,
          'Busca Textual + Sinônimos',
        );
      default:
        return (
          cs.secondary,
          Icons.search_rounded,
          formatSnakeLabelSafe(tipoBusca ?? '', emptyFallback: 'Busca Ativa'),
        );
    }
  }

  void _openItemDetailModal(Map<String, dynamic> item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _ItemDetalheDialog(
        item: item,
        contaId: _extractContaId(item),
        contaDisplay: _extractContaDisplay(item),
        onOpenConta: (contaId) {
          Navigator.of(ctx).pop();
          context.go('/contas/$contaId');
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Reatividade automática ao seletor global de unidade (CONST-012) e pageSize
    ref.watch(selectedUnidadeIdProvider);
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next && _searchController.text.trim().length >= 2) {
        _triggerFreshSearch();
      }
    });
    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next && _searchController.text.trim().length >= 2) {
        _triggerFreshSearch();
      }
    });

    final cs = Theme.of(context).colorScheme;
    final queryTrimmed = _searchController.text.trim();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: AppSpacing.pageInsets(context),
        child: StaggeredEntrance(
          children: [
            _buildHeader(context),
            const SizedBox(height: AppSpacingMd),
            _buildSearchAndChipsPanel(context),
            if (_hasSearched && (_results.isNotEmpty || _tipoBusca != null))
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacingMd),
                child: _buildSearchMetaBanner(context),
              ),
            if (queryTrimmed.length < 2 && !_isLoading)
              _buildInitialPromptState(context)
            else if (_errorMessage != null && _results.isEmpty && !_isLoading)
              _buildErrorState(context, cs)
            else
              _buildResultsTable(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacingMd,
      runSpacing: AppSpacingSm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Busca Rápida de Itens e OPME',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Localize instantaneamente materiais, códigos TUSS, registros ANVISA, lotes e sinônimos clínicos.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        OutlinedButton.icon(
          onPressed: () => context.go('/contas'),
          icon: const Icon(Icons.receipt_long_outlined, size: 18),
          label: const Text('Ver Contas Médicas'),
        ),
      ],
    );
  }

  Widget _buildSearchAndChipsPanel(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final convenioChipOptions = _convenios.map((conv) {
      final id = conv['id']?.toString() ?? '';
      final nome = conv['nome']?.toString() ?? 'Convênio #$id';
      return FilterChipOption(
        value: id,
        label: nome,
        icon: Icons.handshake_outlined,
      );
    }).where((opt) => opt.value.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacingLg),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
            boxShadow: AppShadows.elevation1,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, val, _) {
                  return TextField(
                    controller: _searchController,
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) => _triggerFreshSearch(),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: 'Pesquisar item em todas as contas autorizadas',
                      hintText:
                          'Digite código TUSS/interno, descrição do OPME/medicamento, registro ANVISA...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isLoading)
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          if (val.text.isNotEmpty)
                            IconButton(
                              tooltip: 'Limpar pesquisa',
                              icon: const Icon(Icons.close_rounded, size: 19),
                              onPressed: () {
                                _debounceTimer?.cancel();
                                _searchController.clear();
                                _onQueryChanged('');
                              },
                            ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilledButton(
                              onPressed: val.text.trim().length >= 2
                                  ? _triggerFreshSearch
                                  : null,
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Buscar'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacingMd),
              FilterChipGroup(
                label: 'Tipo de Item',
                multiSelect: false,
                options: _tipoOptions,
                selectedValues: _selectedTipo != null
                    ? <String>{_selectedTipo!}
                    : const <String>{},
                onChanged: (values) {
                  setState(() {
                    _selectedTipo = values.isEmpty ? null : values.first;
                  });
                  if (_searchController.text.trim().length >= 2) {
                    _triggerFreshSearch();
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacingSm + 2),
        ExpandableFilterBar(
          activeFiltersCount: _activeFiltersCount,
          onClearAll: _clearAllFilters,
          filters: [
            SizedBox(
              width: 560,
              child: FilterChipGroup(
                label: 'Status de Glosa Vinculada',
                multiSelect: false,
                options: _statusGlosaOptions,
                selectedValues: _selectedStatusGlosa != null
                    ? <String>{_selectedStatusGlosa!}
                    : const <String>{},
                onChanged: (values) {
                  setState(() {
                    _selectedStatusGlosa =
                        values.isEmpty ? null : values.first;
                  });
                  if (_searchController.text.trim().length >= 2) {
                    _triggerFreshSearch();
                  }
                },
              ),
            ),
            if (convenioChipOptions.isNotEmpty)
              SizedBox(
                width: 560,
                child: FilterChipGroup(
                  label: 'Convênio / Operadora',
                  multiSelect: false,
                  options: convenioChipOptions,
                  selectedValues: _selectedConvenioId != null
                      ? <String>{_selectedConvenioId!}
                      : const <String>{},
                  onChanged: (values) {
                    setState(() {
                      _selectedConvenioId =
                          values.isEmpty ? null : values.first;
                    });
                    if (_searchController.text.trim().length >= 2) {
                      _triggerFreshSearch();
                    }
                  },
                ),
              ),
            SizedBox(
              width: 220,
              child: _BuscaDateField(
                label: 'Utilização (Início)',
                date: _dataInicio,
                onTap: () => _pickDate(isStart: true),
                onClear: _dataInicio == null
                    ? null
                    : () {
                        setState(() => _dataInicio = null);
                        if (_searchController.text.trim().length >= 2) {
                          _triggerFreshSearch();
                        }
                      },
              ),
            ),
            SizedBox(
              width: 220,
              child: _BuscaDateField(
                label: 'Utilização (Fim)',
                date: _dataFim,
                onTap: () => _pickDate(isStart: false),
                onClear: _dataFim == null
                    ? null
                    : () {
                        setState(() => _dataFim = null);
                        if (_searchController.text.trim().length >= 2) {
                          _triggerFreshSearch();
                        }
                      },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSearchMetaBanner(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (badgeColor, badgeIcon, badgeLabel) =
        _resolveTipoBuscaBadge(_tipoBusca, context);

    var somaValorTotal = Decimal.zero;
    var somaGlosado = Decimal.zero;
    for (final r in _results) {
      somaValorTotal += CurrencyFormatter.toDecimal(r['valor_total']);
      somaGlosado += CurrencyFormatter.toDecimal(r['valor_glosado']);
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacingMd,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacingMd,
        runSpacing: AppSpacingSm,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacingSm + 2,
            runSpacing: AppSpacingXs,
            children: [
              StatusChip(
                label: badgeLabel,
                backgroundColor: badgeColor.withValues(alpha: 0.14),
                textColor: badgeColor,
                icon: badgeIcon,
              ),
              Text(
                '${NumberFormatter.formatInteger(_totalEncontrado)} resultado(s) encontrado(s)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_results.length < _totalEncontrado)
                Text(
                  '(exibindo ${_results.length})',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (_results.isNotEmpty)
            Wrap(
              spacing: AppSpacingMd,
              runSpacing: 4,
              children: [
                Text(
                  'Soma exibida: ${CurrencyFormatter.format(somaValorTotal)}',
                  style: AppTypography.monetarySmall.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Glosado exibido: ${CurrencyFormatter.format(somaGlosado)}',
                  style: AppTypography.monetarySmall.copyWith(
                    color: somaGlosado > Decimal.zero
                        ? AppColors.statusGlosaAplicada
                        : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildInitialPromptState(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacingXxl),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.manage_search_rounded,
              size: 34,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: AppSpacingMd),
          Text(
            'Digite ao menos 2 caracteres para iniciar a busca',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Text(
              'O motor inteligente combina correspondência exata de código TUSS, prefixo numérico, expansão de sinônimos clínicos e similaridade trigram em PostgreSQL.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: AppSpacingLg),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: _sugestoesRapidas.map((termo) {
              return ActionChip(
                avatar: Icon(
                  Icons.bolt_rounded,
                  size: 16,
                  color: cs.primary,
                ),
                label: Text(termo),
                onPressed: () {
                  _searchController.text = termo;
                  _searchController.selection = TextSelection.fromPosition(
                    TextPosition(offset: termo.length),
                  );
                  _triggerFreshSearch();
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, ColorScheme cs) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacingXl),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 42, color: cs.error),
          const SizedBox(height: AppSpacingSm),
          Text(
            'Não foi possível concluir a busca',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _errorMessage ?? 'Verifique os filtros informados e tente novamente.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacingMd),
          FilledButton.icon(
            onPressed: _triggerFreshSearch,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Repetir busca'),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsTable(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    return PaginatedTable<Map<String, dynamic>>(
      minWidth: 1100,
      isLoading: _isLoading,
      hasMore: _hasMore,
      onLoadMore: () => _search(append: true),
      emptyMessage: 'Nenhum item encontrado para "${_searchController.text.trim()}"',
      emptySubtitle:
          'Experimente buscar por parte da descrição, código sem pontuação ou limpe os filtros ativos.',
      emptyAction: _activeFiltersCount > 0
          ? OutlinedButton.icon(
              onPressed: _clearAllFilters,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Limpar filtros'),
            )
          : null,
      onRowTap: _openItemDetailModal,
      columns: const [
        DataColumn(label: Text('Código')),
        DataColumn(label: Text('Descrição do Item')),
        DataColumn(label: Text('Tipo')),
        DataColumn(label: Text('Conta / Guia')),
        DataColumn(label: Text('Convênio')),
        DataColumn(label: Text('Qtd'), numeric: true),
        DataColumn(label: Text('Valor Total'), numeric: true),
        DataColumn(label: Text('Glosado'), numeric: true),
        DataColumn(label: Text('Utilização')),
        DataColumn(label: Text('Ações')),
      ],
      data: _results,
      rowBuilder: (item, index) {
        final codigo = (item['codigo_item']?.toString() ?? '').trim();
        final descricao = (item['descricao']?.toString() ?? '').trim();
        final tipo = (item['tipo_item']?.toString() ?? 'outro').trim();
        final anvisa = (item['registro_anvisa']?.toString() ?? '').trim();
        final duplicidade = item['possivel_duplicidade'] == true;

        final contaId = _extractContaId(item);
        final (numeroConta, numeroGuia) = _extractContaDisplay(item);
        final convenioNome = (item['convenio_nome']?.toString() ?? '').trim();

        final qtd = CurrencyFormatter.toDecimal(item['quantidade']);
        final valorTotal = CurrencyFormatter.toDecimal(item['valor_total']);
        final valorGlosado = CurrencyFormatter.toDecimal(item['valor_glosado']);
        final dataUtilizacao = DateFormatter.format(item['data_utilizacao']);

        return DataRow(
          cells: [
            DataCell(
              Text(
                codigo.isEmpty ? '—' : codigo,
                style: AppTypography.code.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ),
            DataCell(
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      descricao.isEmpty ? '—' : descricao,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (anvisa.isNotEmpty || duplicidade)
                      Wrap(
                        spacing: 6,
                        children: [
                          if (anvisa.isNotEmpty)
                            Text(
                              'ANVISA: $anvisa',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          if (duplicidade)
                            Text(
                              '• Duplicidade',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: ext.warning,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            DataCell(TipoItemChip(tipo: tipo)),
            DataCell(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    numeroConta,
                    style: AppTypography.code.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  if (numeroGuia.isNotEmpty)
                    Text(
                      'Guia $numeroGuia',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            DataCell(
              Text(
                convenioNome.isEmpty ? '—' : convenioNome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DataCell(
              Text(
                NumberFormatter.formatDecimal(qtd),
                style: AppTypography.monetarySmall.copyWith(
                  color: cs.onSurface,
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorTotal),
                style: AppTypography.monetary.copyWith(color: cs.onSurface),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorGlosado),
                style: AppTypography.monetary.copyWith(
                  color: valorGlosado > Decimal.zero
                      ? AppColors.statusGlosaAplicada
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
            DataCell(
              Text(
                dataUtilizacao.isEmpty ? '—' : dataUtilizacao,
                style: AppTypography.code.copyWith(fontSize: 12),
              ),
            ),
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Detalhes do item',
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    onPressed: () => _openItemDetailModal(item),
                  ),
                  if (contaId != null && contaId.isNotEmpty)
                    IconButton(
                      tooltip: 'Abrir Conta Médica',
                      icon: Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: cs.primary,
                      ),
                      onPressed: () => context.go('/contas/$contaId'),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BuscaDateField extends StatelessWidget {
  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _BuscaDateField({
    required this.label,
    required this.date,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasDate = date != null;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadiusMd),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.calendar_today_outlined, size: 17),
          suffixIcon: onClear != null
              ? IconButton(
                  tooltip: 'Limpar data',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: onClear,
                )
              : null,
        ),
        child: Text(
          hasDate ? DateFormatter.format(date) : 'Selecionar',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: hasDate ? cs.onSurface : cs.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

/// Modal executivo com todos os detalhes do item encontrado e atalho direto para `/contas/$contaId`.
class _ItemDetalheDialog extends StatelessWidget {
  final Map<String, dynamic> item;
  final String? contaId;
  final (String, String) contaDisplay;
  final ValueChanged<String> onOpenConta;

  const _ItemDetalheDialog({
    required this.item,
    required this.contaId,
    required this.contaDisplay,
    required this.onOpenConta,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = context.appColors;

    final codigo = (item['codigo_item']?.toString() ?? '').trim();
    final descricao = (item['descricao']?.toString() ?? '').trim();
    final tipo = (item['tipo_item']?.toString() ?? 'outro').trim();
    final unidadeNome = (item['unidade_nome']?.toString() ?? '').trim();
    final convenioNome = (item['convenio_nome']?.toString() ?? '').trim();
    final anvisa = (item['registro_anvisa']?.toString() ?? '').trim();
    final linhaOrigem = (item['linha_origem']?.toString() ?? '').trim();
    final dataUtil = DateFormatter.format(item['data_utilizacao']);
    final duplicidade = item['possivel_duplicidade'] == true;

    final (numeroConta, numeroGuia) = contaDisplay;

    final qtd = CurrencyFormatter.toDecimal(item['quantidade']);
    final valorTotal = CurrencyFormatter.toDecimal(item['valor_total']);
    final valorLiberado = CurrencyFormatter.toDecimal(item['valor_liberado']);
    final valorGlosado = CurrencyFormatter.toDecimal(item['valor_glosado']);
    final valorRecuperado =
        CurrencyFormatter.toDecimal(item['valor_recuperado']);
    final glosaLiquida = item['glosa_liquida'] != null
        ? CurrencyFormatter.toDecimal(item['glosa_liquida'])
        : (valorGlosado - valorRecuperado);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.medication_liquid_rounded, color: cs.primary),
          const SizedBox(width: 10),
          const Expanded(
            child: Text('Detalhes do Item da Conta'),
          ),
          IconButton(
            tooltip: 'Fechar',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: BorderRadius.circular(AppRadiusSm),
                          ),
                          child: Text(
                            codigo.isEmpty ? 'SEM CÓDIGO' : codigo,
                            style: AppTypography.code.copyWith(
                              color: cs.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TipoItemChip(tipo: tipo),
                        if (duplicidade)
                          StatusChip(
                            label: 'Possível Duplicidade',
                            backgroundColor: ext.warningContainer,
                            textColor: ext.onWarningContainer,
                            icon: Icons.warning_amber_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacingSm + 2),
                    Text(
                      descricao.isEmpty ? 'Descrição não informada' : descricao,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacingMd),
              Wrap(
                spacing: AppSpacingSm,
                runSpacing: AppSpacingSm,
                children: [
                  _MiniMetricTile(
                    label: 'Quantidade',
                    value: NumberFormatter.formatDecimal(qtd),
                    color: cs.onSurface,
                  ),
                  _MiniMetricTile(
                    label: 'Valor Apresentado',
                    value: CurrencyFormatter.format(valorTotal),
                    color: cs.primary,
                  ),
                  _MiniMetricTile(
                    label: 'Valor Liberado',
                    value: CurrencyFormatter.format(valorLiberado),
                    color: cs.secondary,
                  ),
                  _MiniMetricTile(
                    label: 'Valor Glosado',
                    value: CurrencyFormatter.format(valorGlosado),
                    color: valorGlosado > Decimal.zero
                        ? AppColors.statusGlosaAplicada
                        : cs.onSurfaceVariant,
                  ),
                  _MiniMetricTile(
                    label: 'Valor Recuperado',
                    value: CurrencyFormatter.format(valorRecuperado),
                    color: valorRecuperado > Decimal.zero
                        ? ext.success
                        : cs.onSurfaceVariant,
                  ),
                  _MiniMetricTile(
                    label: 'Glosa Líquida',
                    value: CurrencyFormatter.format(glosaLiquida),
                    color:
                        glosaLiquida > Decimal.zero ? ext.warning : ext.success,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacingMd),
              const Divider(),
              const SizedBox(height: AppSpacingSm),
              _ModalFieldRow(label: 'Conta Médica', value: numeroConta),
              _ModalFieldRow(
                label: 'Número da Guia',
                value: numeroGuia.isEmpty ? '—' : numeroGuia,
              ),
              _ModalFieldRow(
                label: 'Unidade Hospitalar',
                value: unidadeNome.isEmpty ? '—' : unidadeNome,
              ),
              _ModalFieldRow(
                label: 'Convênio / Operadora',
                value: convenioNome.isEmpty ? 'Não informado' : convenioNome,
              ),
              _ModalFieldRow(
                label: 'Registro ANVISA',
                value: anvisa.isEmpty ? 'Não aplicável / Não inf.' : anvisa,
              ),
              _ModalFieldRow(
                label: 'Data de Utilização',
                value: dataUtil.isEmpty ? '—' : dataUtil,
              ),
              _ModalFieldRow(
                label: 'Linha de Origem',
                value: linhaOrigem.isEmpty ? '—' : 'Linha #$linhaOrigem',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
        if (contaId != null && contaId!.isNotEmpty)
          FilledButton.icon(
            onPressed: () => onOpenConta(contaId!),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Abrir Conta Correspondente'),
          ),
      ],
    );
  }
}

class _MiniMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MiniMetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 175,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacingMd,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: AppTypography.monetary.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _ModalFieldRow extends StatelessWidget {
  final String label;
  final String value;

  const _ModalFieldRow({
    required this.label,
    required this.value,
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
            width: 150,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
