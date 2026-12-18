import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';

/// Tabela SERVIR (132k+ itens) — listagem ultraleve e paginada no servidor
/// (`GET /api/v1/catalogo/opme/tabela-servir/`).
///
/// Exibe apenas 4 colunas essenciais: Código, Descrição, OPME/Não OPME e Valor,
/// usando `ListView.builder` com `itemExtent: 52` para zero travamento.
class TabelaServirScreen extends ConsumerStatefulWidget {
  const TabelaServirScreen({super.key});

  @override
  ConsumerState<TabelaServirScreen> createState() => _TabelaServirScreenState();
}

class _TabelaServirScreenState extends ConsumerState<TabelaServirScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  List<Map<String, dynamic>> _items = const [];
  bool _isLoading = false;
  String? _error;
  int _page = 1;
  bool _hasNext = false;
  bool _hasPrev = false;

  /// `null` = Todos, `true` = Somente OPME, `false` = Não OPME
  bool? _filtroOpme;

  @override
  void initState() {
    super.initState();
    _load(page: 1);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required int page}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getTabelaServir(
        page: page,
        pageSize: 50,
        opme: _filtroOpme,
        search: _searchController.text.trim(),
      );
      final raw = res['results'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _items = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);
        _page = (res['page'] as num?)?.toInt() ?? page;
        _hasNext = res['has_next'] == true;
        _hasPrev = res['has_prev'] == true;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = ApiClient.extractErrorMessage(
          e,
          fallback: 'Erro ao carregar a Tabela SERVIR.',
        );
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load(page: 1);
    });
  }

  void _setFiltroOpme(bool? value) {
    if (_filtroOpme == value) return;
    setState(() => _filtroOpme = value);
    _load(page: 1);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = AppSpacing.pageHorizontal(width);
    final isCompactCols = width < 640;
    final codeColW = isCompactCols ? 92.0 : 126.0;
    final classColW = isCompactCols ? 88.0 : 120.0;
    final valColW = isCompactCols ? 96.0 : 120.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 28, hPad, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho editorial + busca + filtro OPME
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 16,
              runSpacing: 14,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tabela SERVIR',
                      style: TextStyle(
                        fontFamily: AppTypography.fontFamily,
                        fontSize: 32,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -1.2,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Base de materiais e medicamentos SERVIR classificados pelo motor OPME.',
                      style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildFilterSegmented(cs),
                    SizedBox(
                      width: 280,
                      height: 40,
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _searchController,
                        builder: (context, val, _) {
                          return TextField(
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            onSubmitted: (_) {
                              _debounce?.cancel();
                              _load(page: 1);
                            },
                            style: TextStyle(fontSize: 13.5, color: cs.onSurface),
                            decoration: InputDecoration(
                              hintText: 'Buscar código ou descrição...',
                              prefixIcon: const Icon(Icons.search, size: 18),
                              suffixIcon: val.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Limpar busca',
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () {
                                        _debounce?.cancel();
                                        _searchController.clear();
                                        _load(page: 1);
                                      },
                                    ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              filled: true,
                              fillColor: cs.surfaceContainer,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 22),

            // Cabeçalho fixo das 4 colunas
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: cs.onSurface, width: 1),
                  bottom: BorderSide(color: cs.outlineVariant, width: 1),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: codeColW,
                    child: Text('CÓDIGO', style: _headerStyle(cs)),
                  ),
                  Expanded(
                    child: Text('DESCRIÇÃO DO ITEM', style: _headerStyle(cs)),
                  ),
                  SizedBox(
                    width: classColW,
                    child: Text(
                      isCompactCols ? 'TIPO' : 'CLASSIFICAÇÃO',
                      style: _headerStyle(cs),
                    ),
                  ),
                  SizedBox(
                    width: valColW,
                    child: Text(
                      'VALOR',
                      textAlign: TextAlign.right,
                      style: _headerStyle(cs),
                    ),
                  ),
                ],
              ),
            ),

            // Corpo virtualizado (itemExtent: 52 -> 0 lag em qualquer dispositivo)
            Expanded(
              child: _isLoading && _items.isEmpty
                  ? const Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, style: TextStyle(color: cs.error)),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: () => _load(page: _page),
                                child: const Text('Tentar novamente'),
                              ),
                            ],
                          ),
                        )
                      : _items.isEmpty
                          ? Center(
                              child: Text(
                                'Nenhum item encontrado para o filtro atual.',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            )
                          : RepaintBoundary(
                              child: ListView.builder(
                                itemCount: _items.length,
                                itemExtent: 52,
                                itemBuilder: (context, index) {
                                  final item = _items[index];
                                  final codigo =
                                      (item['codigo']?.toString() ?? '').trim();
                                  final desc =
                                      (item['descricao']?.toString() ?? '')
                                          .trim();
                                  final ehOpme = item['eh_opme'] == true;
                                  final rawValor = item['valor'];
                                  final hasValor = rawValor != null &&
                                      rawValor.toString().trim().isNotEmpty;
                                  final Decimal valorDec = hasValor
                                      ? CurrencyFormatter.toDecimal(rawValor)
                                      : Decimal.zero;
                                  final valorText = hasValor
                                      ? CurrencyFormatter.format(valorDec)
                                      : '—';

                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: cs.outlineVariant,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: codeColW,
                                          child: Text(
                                            codigo,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.code.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Tooltip(
                                            message: desc,
                                            waitDuration: const Duration(
                                              milliseconds: 500,
                                            ),
                                            child: Text(
                                              desc,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w500,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: classColW,
                                          child: Text(
                                            ehOpme
                                                ? '● OPME'
                                                : (isCompactCols
                                                    ? '○ Outros'
                                                    : '○ Não OPME'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: ehOpme
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: ehOpme
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: valColW,
                                          child: Text(
                                            valorText,
                                            textAlign: TextAlign.right,
                                            style:
                                                AppTypography.monetary.copyWith(
                                              color: valorDec > Decimal.zero
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
            ),

            // Paginação limpa
            Container(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Página $_page · ${_items.length} itens exibidos',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed:
                            (!_isLoading && _hasPrev) ? () => _load(page: _page - 1) : null,
                        child: const Text('Anterior'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed:
                            (!_isLoading && _hasNext) ? () => _load(page: _page + 1) : null,
                        child: const Text('Próxima'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle _headerStyle(ColorScheme cs) => TextStyle(
        fontFamily: AppTypography.fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 1.4,
        color: cs.onSurfaceVariant,
      );

  Widget _buildFilterSegmented(ColorScheme cs) {
    Widget btn(String label, bool? val) {
      final active = _filtroOpme == val;
      return InkWell(
        onTap: () => _setFiltroOpme(val),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? cs.onSurface : cs.surfaceContainer,
            border: Border.all(
              color: active ? cs.onSurface : cs.outlineVariant,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? cs.surface : cs.onSurface,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn('Todos', null),
        btn('OPME', true),
        btn('Não OPME', false),
      ],
    );
  }
}
