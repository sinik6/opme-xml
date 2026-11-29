import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Catálogo dos campos-alvo oficiais do sistema OPME para mapeamento de colunas.
class _CampoSistemaSpec {
  final String key;
  final String label;
  final bool obrigatorio;

  const _CampoSistemaSpec({
    required this.key,
    required this.label,
    this.obrigatorio = false,
  });
}

const List<_CampoSistemaSpec> _camposSistemaCatalogo = [
  _CampoSistemaSpec(key: 'conta', label: 'Conta Médica *', obrigatorio: true),
  _CampoSistemaSpec(key: 'senha', label: 'Senha / Guia *', obrigatorio: true),
  _CampoSistemaSpec(
    key: 'codigo_item',
    label: 'Código do Item / TUSS *',
    obrigatorio: true,
  ),
  _CampoSistemaSpec(
    key: 'descricao',
    label: 'Descrição do Item *',
    obrigatorio: true,
  ),
  _CampoSistemaSpec(
    key: 'valor_total',
    label: 'Valor Processado / Total *',
    obrigatorio: true,
  ),
  _CampoSistemaSpec(key: 'valor_liberado', label: 'Valor Liberado'),
  _CampoSistemaSpec(key: 'valor_glosado', label: 'Valor Glosado'),
  _CampoSistemaSpec(key: 'quantidade', label: 'Quantidade'),
  _CampoSistemaSpec(key: 'data_atendimento', label: 'Data de Atendimento'),
  _CampoSistemaSpec(key: 'motivo_glosa', label: 'Motivo de Glosa'),
  _CampoSistemaSpec(key: 'justificativa', label: 'Justificativa'),
  _CampoSistemaSpec(key: 'registro_anvisa', label: 'Registro ANVISA'),
  _CampoSistemaSpec(key: 'lote', label: 'Lote'),
  _CampoSistemaSpec(key: 'fabricante', label: 'Fabricante'),
  _CampoSistemaSpec(key: 'valor_rrg', label: 'Valor RRG (Recuperado)'),
  _CampoSistemaSpec(key: 'valor_mantido', label: 'Valor Mantido'),
  // Compatibilidade adicional retornada pela detecção automática TISS/XLSX
  _CampoSistemaSpec(
    key: 'codigo_procedimento',
    label: 'Código Procedimento (Alias)',
  ),
  _CampoSistemaSpec(
    key: 'descricao_procedimento',
    label: 'Descrição Procedimento (Alias)',
  ),
  _CampoSistemaSpec(key: 'codigo_tabela', label: 'Código da Tabela TISS'),
  _CampoSistemaSpec(key: 'sequencial_item', label: 'Sequencial do Item'),
  _CampoSistemaSpec(key: 'codigo_operadora', label: 'Código Operadora'),
];

/// Tela de gestão de Perfis de Mapeamento de Colunas XLSX / XML (`SPEC.md` 3.2, 3.3).
class MapeamentosScreen extends ConsumerStatefulWidget {
  const MapeamentosScreen({super.key});

  @override
  ConsumerState<MapeamentosScreen> createState() => _MapeamentosScreenState();
}

class _MapeamentosScreenState extends ConsumerState<MapeamentosScreen> {
  List<Map<String, dynamic>> _mapeamentos = const [];
  List<Map<String, dynamic>> _convenios = const [];

  bool _isLoading = true;
  bool _hasMore = false;
  String? _nextCursor;
  String? _errorMessage;

  int? _selectedConvenioId;
  String? _selectedTipoArquivo;
  bool? _selectedAtivo;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadConvenios();
      _loadMapeamentos();
    });
  }

  Future<void> _loadConvenios() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true);
      final raw = res['results'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _convenios = raw
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      });
    } catch (_) {}
  }

  Future<void> _loadMapeamentos({
    bool append = false,
    int? unidadeOverride,
    bool useUnidadeOverride = false,
  }) async {
    if (!mounted) return;
    if (append && (_isLoading || !_hasMore || _nextCursor == null)) return;

    setState(() {
      _isLoading = true;
      if (!append) _errorMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = useUnidadeOverride
          ? unidadeOverride
          : ref.read(selectedUnidadeIdProvider);

      final res = await api.getMapeamentos(
        cursor: append ? _nextCursor : null,
        unidadeId: unidadeId,
        convenioId: _selectedConvenioId,
        tipoArquivo: _selectedTipoArquivo,
        ativo: _selectedAtivo,
      );

      if (!mounted) return;
      final raw = res['results'] as List? ?? const [];
      final rows = raw
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = res['next_cursor'] as String?;

      setState(() {
        _mapeamentos = append ? [..._mapeamentos, ...rows] : rows;
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar os perfis de mapeamento.',
        );
      });
    }
  }

  void _resetAndLoad() {
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    _loadMapeamentos(append: false);
  }

  Future<void> _toggleAtivo(Map<String, dynamic> item) async {
    final id = item['id']?.toString();
    if (id == null || id.isEmpty) return;
    final novoAtivo = !(item['ativo'] == true);

    try {
      final api = ref.read(apiClientProvider);
      await api.updateMapeamento(id, {'ativo': novoAtivo});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            novoAtivo
                ? 'Perfil de mapeamento ativado com sucesso.'
                : 'Perfil de mapeamento desativado.',
          ),
        ),
      );
      _resetAndLoad();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiClient.extractErrorMessage(e)),
        ),
      );
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final id = item['id']?.toString();
    if (id == null || id.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir Perfil de Mapeamento'),
        content: Text(
          'Deseja excluir permanentemente o perfil "${item['nome'] ?? ''}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final api = ref.read(apiClientProvider);
      await api.deleteMapeamento(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Perfil de mapeamento excluído.')),
      );
      _resetAndLoad();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.extractErrorMessage(e))),
      );
    }
  }

  Future<void> _openEditorDialog({Map<String, dynamic>? existing}) async {
    final unidades = ref.read(unidadesDisponiveisProvider).valueOrNull ??
        ref.read(authProvider).user?.unidadesOptions ??
        const <UnidadeOption>[];
    final defaultUnidade =
        ref.read(selectedUnidadeIdProvider) ??
            (unidades.isNotEmpty ? unidades.first.id : null);

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _MapeamentoEditorDialog(
        existing: existing,
        unidades: unidades,
        convenios: _convenios,
        initialUnidadeId: defaultUnidade,
      ),
    );

    if (saved == true && mounted) {
      _resetAndLoad();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        setState(() {
          _nextCursor = null;
          _hasMore = false;
        });
        _loadMapeamentos(
          append: false,
          unidadeOverride: next,
          useUnidadeOverride: true,
        );
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final authState = ref.watch(authProvider);
    final canEdit = authState.podeEditar;

    final activeFilters = [
      if (_selectedTipoArquivo != null) 1,
      if (_selectedConvenioId != null) 1,
      if (_selectedAtivo != null) 1,
    ].length;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Entrada suave das seções superiores (AC-02) — a tabela entra via
            // linhas animadas do PaginatedTable.
            FadeSlideIn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            Wrap(
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Perfis de Mapeamento de Colunas (XLSX & XML TISS)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Configure o de-para entre colunas de planilhas das operadoras e campos canônicos do sistema.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    IconButton.outlined(
                      tooltip: 'Atualizar lista',
                      onPressed: _isLoading ? null : _resetAndLoad,
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                    ),
                    if (canEdit)
                      FilledButton.icon(
                        onPressed: () => _openEditorDialog(),
                        icon: const Icon(Icons.add_rounded, size: 19),
                        label: const Text('Novo Perfil de Mapeamento'),
                      ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: AppSpacingMd),

            ExpandableFilterBar(
              activeFiltersCount: activeFilters,
              onClearAll: () {
                setState(() {
                  _selectedTipoArquivo = null;
                  _selectedConvenioId = null;
                  _selectedAtivo = null;
                });
                _resetAndLoad();
              },
              filters: [
                FilterChipGroup(
                  label: 'Tipo de Arquivo',
                  multiSelect: false,
                  options: const [
                    FilterChipOption(value: 'xlsx', label: 'Planilha XLSX'),
                    FilterChipOption(value: 'xml', label: 'XML TISS'),
                  ],
                  selectedValues: _selectedTipoArquivo != null
                      ? {_selectedTipoArquivo!}
                      : const {},
                  onChanged: (vals) {
                    setState(
                      () =>
                          _selectedTipoArquivo = vals.isEmpty ? null : vals.first,
                    );
                    _resetAndLoad();
                  },
                ),
                FilterChipGroup(
                  label: 'Status',
                  multiSelect: false,
                  options: const [
                    FilterChipOption(value: 'true', label: 'Ativo'),
                    FilterChipOption(value: 'false', label: 'Inativo'),
                  ],
                  selectedValues: _selectedAtivo != null
                      ? {_selectedAtivo.toString()}
                      : const {},
                  onChanged: (vals) {
                    setState(() {
                      if (vals.isEmpty) {
                        _selectedAtivo = null;
                      } else {
                        _selectedAtivo = vals.first == 'true';
                      }
                    });
                    _resetAndLoad();
                  },
                ),
                if (_convenios.isNotEmpty)
                  SizedBox(
                    width: 250,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Convênio',
                        isDense: true,
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: _convenios.any(
                                  (c) => c['id'] == _selectedConvenioId)
                              ? _selectedConvenioId
                              : null,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Todos os convênios'),
                            ),
                            ..._convenios.map((c) {
                              final rawId = c['id'];
                              final id = rawId is int
                                  ? rawId
                                  : int.tryParse(rawId?.toString() ?? '');
                              return DropdownMenuItem<int?>(
                                value: id,
                                child: Text(
                                  c['nome']?.toString() ?? 'Convênio',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            setState(() => _selectedConvenioId = val);
                            _resetAndLoad();
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacingMd),
              Container(
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
              ],
              ),
            ),

            const SizedBox(height: AppSpacingMd),

            Expanded(
              child: PaginatedTable<Map<String, dynamic>>(
                minWidth: 920,
                isLoading: _isLoading,
                hasMore: _hasMore,
                onLoadMore: () => _loadMapeamentos(append: true),
                onRowTap: (item) =>
                    canEdit ? _openEditorDialog(existing: item) : null,
                emptyMessage: 'Nenhum perfil de mapeamento cadastrado',
                emptySubtitle:
                    'Crie um perfil customizado ou utilize o botão de auto-detecção de cabeçalhos XLSX/XML.',
                emptyAction: canEdit
                    ? FilledButton.icon(
                        onPressed: () => _openEditorDialog(),
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                        label: const Text('Criar Primeiro Mapeamento'),
                      )
                    : null,
                columns: const [
                  DataColumn(label: Text('Nome do Perfil')),
                  DataColumn(label: Text('Unidade')),
                  DataColumn(label: Text('Convênio')),
                  DataColumn(label: Text('Formato')),
                  DataColumn(label: Text('Colunas Mapeadas'), numeric: true),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Atualizado em')),
                  DataColumn(label: Text('Ações')),
                ],
                data: _mapeamentos,
                rowBuilder: (item, _) {
                  final ativo = item['ativo'] == true;
                  final mapObj = item['mapeamento'] is Map
                      ? Map<String, dynamic>.from(item['mapeamento'] as Map)
                      : const <String, dynamic>{};
                  final tipo =
                      (item['tipo_arquivo']?.toString() ?? 'xlsx').toUpperCase();

                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          item['nome']?.toString() ?? '—',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(item['unidade_nome']?.toString() ?? '—'),
                      ),
                      DataCell(
                        Text(
                          item['convenio_nome']?.toString() ?? 'Padrão Geral',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      DataCell(
                        StatusChip(
                          label: tipo,
                          backgroundColor: cs.primaryContainer,
                          textColor: cs.onPrimaryContainer,
                        ),
                      ),
                      DataCell(
                        Text(
                          '${mapObj.length} campo(s)',
                          style: AppTypography.monetarySmall,
                        ),
                      ),
                      DataCell(
                        StatusChip(
                          label: ativo ? 'Ativo' : 'Inativo',
                          backgroundColor: (ativo
                                  ? appColors.success
                                  : cs.onSurfaceVariant)
                              .withValues(alpha: 0.14),
                          textColor:
                              ativo ? appColors.success : cs.onSurfaceVariant,
                          icon: ativo
                              ? Icons.check_circle_outline_rounded
                              : Icons.pause_circle_outline_rounded,
                        ),
                      ),
                      DataCell(
                        Text(
                          DateFormatter.formatDateTime(
                            item['atualizado_em'] ?? item['criado_em'],
                          ),
                          style: AppTypography.monetarySmall.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      DataCell(
                        canEdit
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip:
                                        ativo ? 'Desativar perfil' : 'Ativar perfil',
                                    icon: Icon(
                                      ativo
                                          ? Icons.toggle_on_rounded
                                          : Icons.toggle_off_outlined,
                                      color: ativo
                                          ? appColors.success
                                          : cs.onSurfaceVariant,
                                      size: 24,
                                    ),
                                    onPressed: () => _toggleAtivo(item),
                                  ),
                                  IconButton(
                                    tooltip: 'Editar mapeamento',
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () =>
                                        _openEditorDialog(existing: item),
                                  ),
                                  IconButton(
                                    tooltip: 'Excluir perfil',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: cs.error,
                                    ),
                                    onPressed: () => _confirmDelete(item),
                                  ),
                                ],
                              )
                            : const Text('Somente leitura'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MappingRowEntry {
  final TextEditingController colController;
  String campoSistema;

  _MappingRowEntry({
    required String colunaArquivo,
    required this.campoSistema,
  }) : colController = TextEditingController(text: colunaArquivo);

  void dispose() {
    colController.dispose();
  }
}

class _MapeamentoEditorDialog extends ConsumerStatefulWidget {
  final Map<String, dynamic>? existing;
  final List<UnidadeOption> unidades;
  final List<Map<String, dynamic>> convenios;
  final int? initialUnidadeId;

  const _MapeamentoEditorDialog({
    required this.existing,
    required this.unidades,
    required this.convenios,
    required this.initialUnidadeId,
  });

  @override
  ConsumerState<_MapeamentoEditorDialog> createState() =>
      _MapeamentoEditorDialogState();
}

class _MapeamentoEditorDialogState
    extends ConsumerState<_MapeamentoEditorDialog> {
  late final TextEditingController _nomeController;
  late final TextEditingController _headersInputController;
  final List<_MappingRowEntry> _rows = [];

  int? _unidadeId;
  int? _convenioId;
  String _tipoArquivo = 'xlsx';
  bool _ativo = true;

  bool _isDetecting = false;
  bool _isSaving = false;
  String? _feedbackBanner;
  bool _feedbackIsError = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nomeController = TextEditingController(
      text: ex?['nome']?.toString() ?? '',
    );
    _headersInputController = TextEditingController();

    if (ex != null) {
      final rawUnidade = ex['unidade'];
      _unidadeId = rawUnidade is int
          ? rawUnidade
          : int.tryParse(rawUnidade?.toString() ?? '');
      final rawConv = ex['convenio'];
      _convenioId =
          rawConv is int ? rawConv : int.tryParse(rawConv?.toString() ?? '');
      _tipoArquivo = ex['tipo_arquivo']?.toString() ?? 'xlsx';
      _ativo = ex['ativo'] == true;

      final rawMap = ex['mapeamento'];
      if (rawMap is Map) {
        rawMap.forEach((col, sysField) {
          _rows.add(
            _MappingRowEntry(
              colunaArquivo: col.toString(),
              campoSistema: sysField.toString(),
            ),
          );
        });
      }
    } else {
      _unidadeId = widget.initialUnidadeId ??
          (widget.unidades.isNotEmpty ? widget.unidades.first.id : null);
      // Inicia com os 5 campos obrigatórios pré-listados para facilitar o preenchimento
      _rows.addAll([
        _MappingRowEntry(colunaArquivo: 'Conta', campoSistema: 'conta'),
        _MappingRowEntry(colunaArquivo: 'Senha', campoSistema: 'senha'),
        _MappingRowEntry(
          colunaArquivo: 'Codigo Procedimento',
          campoSistema: 'codigo_item',
        ),
        _MappingRowEntry(
          colunaArquivo: 'Descricao Procedimento',
          campoSistema: 'descricao',
        ),
        _MappingRowEntry(
          colunaArquivo: 'Valor Processado',
          campoSistema: 'valor_total',
        ),
      ]);
    }
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _headersInputController.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  List<String> _parseHeadersFromInput(String raw) {
    if (raw.trim().isEmpty) return const [];
    final firstLine = raw.trim().split(RegExp(r'\r?\n')).first;
    final delimiter = firstLine.contains('\t')
        ? '\t'
        : (firstLine.contains(';') ? ';' : ',');
    return firstLine
        .split(delimiter)
        .map((h) => h.trim().replaceAll('"', ''))
        .where((h) => h.isNotEmpty)
        .toList();
  }

  List<String> _missingRequiredFields() {
    final mapped = _rows
        .where((r) => r.colController.text.trim().isNotEmpty)
        .map((r) => r.campoSistema)
        .toSet();
    final missing = <String>[];
    if (!mapped.contains('conta')) missing.add('conta');
    if (!mapped.contains('senha')) missing.add('senha');
    if (!mapped.contains('codigo_item') &&
        !mapped.contains('codigo_procedimento')) {
      missing.add('codigo_item');
    }
    if (!mapped.contains('descricao') &&
        !mapped.contains('descricao_procedimento')) {
      missing.add('descricao');
    }
    if (!mapped.contains('valor_total')) missing.add('valor_total');
    return missing;
  }

  Future<void> _autoDetectarCabecalhos() async {
    if (_unidadeId == null) {
      setState(() {
        _feedbackIsError = true;
        _feedbackBanner = 'Selecione a unidade antes de auto-detectar cabeçalhos.';
      });
      return;
    }

    List<String>? headers;
    if (_tipoArquivo == 'xlsx') {
      headers = _parseHeadersFromInput(_headersInputController.text);
      if (headers.isEmpty) {
        // Caso o campo de colagem esteja vazio, usa as colunas atuais preenchidas no formulário
        headers = _rows
            .map((r) => r.colController.text.trim())
            .where((c) => c.isNotEmpty)
            .toList();
      }
      if (headers.isEmpty) {
        setState(() {
          _feedbackIsError = true;
          _feedbackBanner =
              'Cole os cabeçalhos da 1ª linha da planilha (separados por vírgula, ponto-e-vírgula ou Tab) para auto-detectar.';
        });
        return;
      }
    }

    setState(() {
      _isDetecting = true;
      _feedbackBanner = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final res = await api.detectarMapeamento(
        unidadeId: _unidadeId!,
        tipoArquivo: _tipoArquivo,
        headers: headers,
        convenioId: _convenioId,
      );

      if (!mounted) return;

      final rawSugerido = res['mapeamento_sugerido'] ?? res['mapeamento'];
      if (rawSugerido is Map && rawSugerido.isNotEmpty) {
        for (final r in _rows) {
          r.dispose();
        }
        _rows.clear();
        rawSugerido.forEach((col, sysField) {
          _rows.add(
            _MappingRowEntry(
              colunaArquivo: col.toString(),
              campoSistema: sysField.toString(),
            ),
          );
        });
      }

      final existe = res['existe'] == true;
      final score = res['score'];
      final scoreText = score != null
          ? ' (confiança ${NumberFormatter.formatPercent(CurrencyFormatter.toDecimal(score).toDouble() * 100, decimalDigits: 0)})'
          : '';
      final obs = res['observacao']?.toString();

      setState(() {
        _isDetecting = false;
        _feedbackIsError = false;
        _feedbackBanner = existe
            ? 'Perfil ativo existente carregado ("${res['nome'] ?? ''}"). Você pode ajustá-lo abaixo.'
            : (obs ??
                'Auto-detecção concluída com ${_rows.length} coluna(s) mapeada(s)$scoreText.');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDetecting = false;
        _feedbackIsError = true;
        _feedbackBanner = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível auto-detectar os cabeçalhos.',
        );
      });
    }
  }

  Future<void> _saveMapeamento() async {
    final nome = _nomeController.text.trim();
    if (nome.isEmpty) {
      setState(() {
        _feedbackIsError = true;
        _feedbackBanner = 'Informe um nome identificador para o perfil.';
      });
      return;
    }
    if (_unidadeId == null) {
      setState(() {
        _feedbackIsError = true;
        _feedbackBanner = 'Selecione a unidade hospitalar.';
      });
      return;
    }

    final missing = _missingRequiredFields();
    if (missing.isNotEmpty) {
      setState(() {
        _feedbackIsError = true;
        _feedbackBanner =
            'Mapeie todos os campos obrigatórios antes de salvar. Faltando: ${missing.join(', ')}.';
      });
      return;
    }

    final mapPayload = <String, String>{};
    for (final row in _rows) {
      final col = row.colController.text.trim();
      if (col.isNotEmpty) {
        mapPayload[col] = row.campoSistema;
      }
    }

    setState(() {
      _isSaving = true;
      _feedbackBanner = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final payload = <String, dynamic>{
        'nome': nome,
        'unidade': _unidadeId,
        'convenio': _convenioId,
        'tipo_arquivo': _tipoArquivo,
        'ativo': _ativo,
        'mapeamento': mapPayload,
      };

      if (widget.existing != null && widget.existing!['id'] != null) {
        await api.updateMapeamento(
          widget.existing!['id'].toString(),
          payload,
        );
      } else {
        await api.createMapeamento(payload);
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _feedbackIsError = true;
        _feedbackBanner = ApiClient.extractErrorMessage(
          e,
          fallback: 'Erro ao salvar perfil de mapeamento.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final isEdit = widget.existing != null;
    final missing = _missingRequiredFields();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacingLg,
        vertical: AppSpacingLg,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header do Modal
              Row(
                children: [
                  Icon(Icons.account_tree_rounded, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isEdit
                          ? 'Editar Perfil de Mapeamento'
                          : 'Novo Perfil de Mapeamento de Colunas',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed:
                        _isSaving ? null : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const Divider(height: 20),

              // Corpo rolável
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Dados básicos do perfil
                      Wrap(
                        spacing: AppSpacingMd,
                        runSpacing: AppSpacingMd,
                        children: [
                          SizedBox(
                            width: 320,
                            child: TextField(
                              controller: _nomeController,
                              decoration: const InputDecoration(
                                labelText: 'Nome do Perfil *',
                                hintText: 'Ex.: Planilha Glosas SERVIR 2026',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 240,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Unidade *',
                                isDense: true,
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int?>(
                                  value: widget.unidades
                                          .any((u) => u.id == _unidadeId)
                                      ? _unidadeId
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  items: widget.unidades.map((u) {
                                    return DropdownMenuItem<int?>(
                                      value: u.id,
                                      child: Text(
                                        u.nome,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: (v) =>
                                      setState(() => _unidadeId = v),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 220,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Convênio (opcional)',
                                isDense: true,
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int?>(
                                  value: widget.convenios
                                          .any((c) => c['id'] == _convenioId)
                                      ? _convenioId
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('Padrão Geral da Unidade'),
                                    ),
                                    ...widget.convenios.map((c) {
                                      final rawId = c['id'];
                                      final id = rawId is int
                                          ? rawId
                                          : int.tryParse(
                                              rawId?.toString() ?? '',
                                            );
                                      return DropdownMenuItem<int?>(
                                        value: id,
                                        child: Text(
                                          c['nome']?.toString() ?? 'Convênio',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _convenioId = v),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 170,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Formato *',
                                isDense: true,
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _tipoArquivo,
                                  isExpanded: true,
                                  isDense: true,
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'xlsx',
                                      child: Text('Planilha XLSX'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'xml',
                                      child: Text('XML TISS'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _tipoArquivo = v);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: _ativo,
                                onChanged: (v) => setState(() => _ativo = v),
                              ),
                              const SizedBox(width: 4),
                              const Text('Perfil ativo'),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: AppSpacingMd),

                      // Bloco de Auto-Detecção de Cabeçalhos
                      Container(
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
                              spacing: AppSpacingMd,
                              runSpacing: AppSpacingSm,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Assistente de Auto-Detecção de Cabeçalhos',
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      _tipoArquivo == 'xml'
                                          ? 'Carrega automaticamente a estrutura canônica ANS/TISS DEMONSTRATIVO_ANALISE_CONTA.'
                                          : 'Cole abaixo a 1ª linha do Excel (separada por Tab, ";" ou ",") e clique em Auto-detectar.',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _isDetecting
                                      ? null
                                      : _autoDetectarCabecalhos,
                                  icon: _isDetecting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.auto_fix_high_rounded,
                                          size: 18,
                                        ),
                                  label: const Text('Auto-detectar cabeçalhos'),
                                ),
                              ],
                            ),
                            if (_tipoArquivo == 'xlsx') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _headersInputController,
                                decoration: const InputDecoration(
                                  hintText:
                                      'Ex.: Conta; Senha; Codigo Procedimento; Descricao Procedimento; Valor Processado; Valor Liberado; Valor Glosa',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (_feedbackBanner != null) ...[
                        const SizedBox(height: AppSpacingMd),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _feedbackIsError
                                ? cs.errorContainer
                                : appColors.infoContainer,
                            borderRadius: BorderRadius.circular(AppRadiusMd),
                          ),
                          child: Text(
                            _feedbackBanner!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _feedbackIsError
                                  ? cs.onErrorContainer
                                  : appColors.onInfoContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: AppSpacingMd),

                      // Indicador dos 5 campos obrigatórios
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Campos obrigatórios:',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          ...[
                            'conta',
                            'senha',
                            'codigo_item',
                            'descricao',
                            'valor_total',
                          ].map((reqKey) {
                            final isMissing = missing.contains(reqKey);
                            return StatusChip(
                              label: reqKey,
                              backgroundColor: (isMissing
                                      ? appColors.warning
                                      : appColors.success)
                                  .withValues(alpha: 0.14),
                              textColor: isMissing
                                  ? appColors.warning
                                  : appColors.success,
                              icon: isMissing
                                  ? Icons.radio_button_unchecked_rounded
                                  : Icons.check_circle_rounded,
                            );
                          }),
                        ],
                      ),

                      const SizedBox(height: AppSpacingMd),

                      // Lista dinâmica de linhas Coluna -> Campo Sistema
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Mapeamento Coluna do Arquivo → Campo do Sistema (${_rows.length})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                _rows.add(
                                  _MappingRowEntry(
                                    colunaArquivo: '',
                                    campoSistema: 'valor_liberado',
                                  ),
                                );
                              });
                            },
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('Adicionar Coluna'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      ..._rows.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final row = entry.value;
                        final hasKnownField = _camposSistemaCatalogo
                            .any((c) => c.key == row.campoSistema);

                        final dropdownOptions = [
                          ..._camposSistemaCatalogo,
                          if (!hasKnownField)
                            _CampoSistemaSpec(
                              key: row.campoSistema,
                              label: row.campoSistema,
                            ),
                        ];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: TextField(
                                  controller: row.colController,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Coluna no Arquivo',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 18,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    labelText: 'Campo do Sistema',
                                    isDense: true,
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: row.campoSistema,
                                      isExpanded: true,
                                      isDense: true,
                                      items: dropdownOptions.map((spec) {
                                        return DropdownMenuItem<String>(
                                          value: spec.key,
                                          child: Text(
                                            '${spec.label} (${spec.key})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null) {
                                          setState(
                                            () => row.campoSistema = val,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Remover linha',
                                icon: Icon(
                                  Icons.remove_circle_outline_rounded,
                                  color: cs.error,
                                  size: 20,
                                ),
                                onPressed: _rows.length <= 1
                                    ? null
                                    : () {
                                        setState(() {
                                          final removed = _rows.removeAt(idx);
                                          removed.dispose();
                                        });
                                      },
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),

              const Divider(height: 20),

              // Rodapé do Modal
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        _isSaving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _isSaving ? null : _saveMapeamento,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(isEdit ? 'Salvar Alterações' : 'Criar Perfil'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
