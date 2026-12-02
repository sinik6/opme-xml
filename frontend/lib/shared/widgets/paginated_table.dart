import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import 'animations.dart';

/// Tabela paginada executiva com suporte a `OpmeCursorPagination`.
///
/// Cumpre estritamente `EC-05`:
/// - Mantém DOIS `ScrollController`s 100% independentes (`_verticalController` e `_horizontalController`),
///   eliminando qualquer `AssertionError` de controller compartilhado.
/// - Suporta clique direto na linha (`onRowTap`), seleção em lote (`showCheckboxColumn`),
///   modo denso (`compactModeProvider`), estado skeleton (`SkeletonTable`) e paginação por cursor
///   tanto por rolagem quanto por botão explícito `"Carregar mais"` (essencial em monitores 4K).
class PaginatedTable<T> extends ConsumerStatefulWidget {
  final List<DataColumn> columns;
  final List<T> data;
  final DataRow Function(T item, int index) rowBuilder;
  final bool isLoading;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final String? emptyMessage;
  final String? emptySubtitle;
  final Widget? emptyAction;
  final Widget? loadingWidget;
  final ScrollController? scrollController;
  final ScrollController? horizontalScrollController;
  final bool showCheckboxColumn;
  final Set<T> selectedItems;
  final void Function(T item, bool selected)? onSelectionChanged;
  final void Function(T item)? onRowTap;
  final double? minWidth;
  final double? maxWidth;

  const PaginatedTable({
    super.key,
    required this.columns,
    required this.data,
    required this.rowBuilder,
    this.isLoading = false,
    this.hasMore = false,
    this.onLoadMore,
    this.emptyMessage,
    this.emptySubtitle,
    this.emptyAction,
    this.loadingWidget,
    this.scrollController,
    this.horizontalScrollController,
    this.showCheckboxColumn = false,
    this.selectedItems = const {},
    this.onSelectionChanged,
    this.onRowTap,
    this.minWidth,
    this.maxWidth,
  });

  @override
  ConsumerState<PaginatedTable<T>> createState() => _PaginatedTableState<T>();
}

class _PaginatedTableState<T> extends ConsumerState<PaginatedTable<T>> {
  late final ScrollController _verticalController;
  late final ScrollController _horizontalController;
  late final bool _ownsVerticalController;
  late final bool _ownsHorizontalController;
  bool _loadMoreTriggeredForCurrentData = false;

  @override
  void initState() {
    super.initState();
    _ownsVerticalController = widget.scrollController == null;
    _ownsHorizontalController = widget.horizontalScrollController == null;
    _verticalController = widget.scrollController ?? ScrollController();
    _horizontalController =
        widget.horizontalScrollController ?? ScrollController();
    _verticalController.addListener(_onVerticalScroll);
  }

  @override
  void didUpdateWidget(covariant PaginatedTable<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data.length != oldWidget.data.length || !widget.isLoading) {
      _loadMoreTriggeredForCurrentData = false;
    }
  }

  @override
  void dispose() {
    _verticalController.removeListener(_onVerticalScroll);
    if (_ownsVerticalController) {
      _verticalController.dispose();
    }
    if (_ownsHorizontalController) {
      _horizontalController.dispose();
    }
    super.dispose();
  }

  void _onVerticalScroll() {
    if (!_verticalController.hasClients) return;
    if (_loadMoreTriggeredForCurrentData || widget.isLoading) return;
    if (!widget.hasMore || widget.onLoadMore == null) return;

    final pos = _verticalController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 180) {
      _loadMoreTriggeredForCurrentData = true;
      widget.onLoadMore!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isCompact = ref.watch(compactModeProvider);

    if (widget.data.isEmpty && widget.isLoading) {
      return widget.loadingWidget ??
          SkeletonTable(
            columns: widget.columns.isEmpty ? 5 : widget.columns.length,
            rows: 6,
          );
    }

    if (widget.data.isEmpty && !widget.isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacingXxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.inbox_outlined,
                  size: 30,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacingMd),
              Text(
                widget.emptyMessage ?? 'Nenhum registro encontrado',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              if (widget.emptySubtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  widget.emptySubtitle!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (widget.emptyAction != null) ...[
                const SizedBox(height: AppSpacingMd),
                widget.emptyAction!,
              ],
            ],
          ),
        ),
      );
    }

    if (widget.columns.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 1024.0;
        if (availableWidth < 600) {
          return _buildMobileCards(context);
        }
        return _buildDesktopTable(
          context,
          availableWidth: availableWidth,
          isCompact: isCompact,
        );
      },
    );
  }

  Widget _buildDesktopTable(
    BuildContext context, {
    required double availableWidth,
    required bool isCompact,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final targetMinWidth = math.max(availableWidth, widget.minWidth ?? 760.0);

    return Container(
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: Border(
          top: BorderSide(color: cs.onSurface, width: 1),
          bottom: BorderSide(color: cs.outlineVariant, width: 1),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        controller: _verticalController,
        scrollDirection: Axis.vertical,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: targetMinWidth,
                  maxWidth: widget.maxWidth ?? double.infinity,
                ),
                child: DataTable(
                  columns: widget.columns,
                  showCheckboxColumn: widget.showCheckboxColumn,
                  headingRowHeight: isCompact ? 38 : 44,
                  dataRowMinHeight: isCompact ? 40 : 52,
                  dataRowMaxHeight: isCompact ? 50 : 64,
                  horizontalMargin: 4,
                  columnSpacing: AppSpacingLg,
                  dividerThickness: 1,
                  headingTextStyle: TextStyle(
                    fontFamily: AppTypography.fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.4,
                    color: cs.onSurfaceVariant,
                  ),
                  headingRowColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  rows: widget.data.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;
                    final baseRow = widget.rowBuilder(item, index);
                    final isSelected =
                        baseRow.selected || widget.selectedItems.contains(item);

                    ValueChanged<bool?>? selectHandler;
                    if (widget.showCheckboxColumn &&
                        widget.onSelectionChanged != null) {
                      selectHandler = (selected) =>
                          widget.onSelectionChanged!(item, selected ?? false);
                    } else if (!widget.showCheckboxColumn &&
                        widget.onRowTap != null) {
                      selectHandler = (_) => widget.onRowTap!(item);
                    } else {
                      selectHandler = baseRow.onSelectChanged;
                    }

                    // Desktop: NÃO envolver cada célula em `PaginatedRowEntrance`.
                    // Ele cria 1 `AnimationController` + 1 `Timer` por célula
                    // (50 linhas × N colunas = centenas de controllers), tornando
                    // qualquer rebuild (`setState`, scroll, tema) extremamente
                    // caro — causa raiz do freeze na lista de Contas Médicas.
                    // Mantemos apenas um `RepaintBoundary` por célula (barato e
                    // sem vSync) e a animação de entrada fica restrita aos cards
                    // mobile, onde `ListView.builder` já virtualiza.
                    final rowTap = widget.onRowTap;
                    final rowTapEnabled = rowTap != null;
                    var cellIndex = 0;
                    final cells = baseRow.cells.map((cell) {
                      final Widget child = RepaintBoundary(
                        key: ValueKey('row_${index}_cell_$cellIndex'),
                        child: cell.child,
                      );
                      cellIndex++;
                      final VoidCallback? onTap;
                      if (rowTapEnabled && cell.onTap == null) {
                        onTap = () => rowTap(item);
                      } else {
                        onTap = cell.onTap;
                      }
                      return DataCell(
                        child,
                        placeholder: cell.placeholder,
                        showEditIcon: cell.showEditIcon,
                        onTap: onTap,
                      );
                    }).toList();

                    return DataRow(
                      key: baseRow.key,
                      selected: isSelected,
                      onSelectChanged: selectHandler,
                      onLongPress: baseRow.onLongPress,
                      color: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return cs.primaryContainer.withValues(alpha: 0.35);
                        }
                        if (states.contains(WidgetState.hovered)) {
                          return cs.primary.withValues(alpha: 0.045);
                        }
                        return null;
                      }),
                      cells: cells,
                    );
                  }).toList(),
                ),
              ),
            ),
            if (widget.isLoading || widget.hasMore)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingMd,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  border: Border(top: BorderSide(color: cs.outlineVariant)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Exibindo ${widget.data.length} registro(s)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (widget.isLoading)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (widget.hasMore && widget.onLoadMore != null)
                      OutlinedButton.icon(
                        onPressed: () {
                          _loadMoreTriggeredForCurrentData = true;
                          widget.onLoadMore!();
                        },
                        icon: const Icon(Icons.expand_more_rounded, size: 18),
                        label: const Text('Carregar mais'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileCards(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListView.builder(
      controller: _verticalController,
      shrinkWrap: true,
      cacheExtent: 400,
      itemCount: widget.data.length + ((widget.hasMore || widget.isLoading) ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= widget.data.length) {
          if (widget.isLoading) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacingMd),
              child: widget.loadingWidget ??
                  const Center(child: CircularProgressIndicator()),
            );
          }
          if (widget.hasMore && widget.onLoadMore != null) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacingMd),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: widget.onLoadMore,
                  icon: const Icon(Icons.expand_more_rounded),
                  label: const Text('Carregar mais'),
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        }

        final item = widget.data[index];
        final row = widget.rowBuilder(item, index);
        final isSelected = row.selected || widget.selectedItems.contains(item);

        return PaginatedRowEntrance(
          index: index,
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadiusLg),
              side: BorderSide(
                color: isSelected ? cs.primary : cs.outlineVariant,
                width: isSelected ? 1.8 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadiusLg),
              onTap: widget.onRowTap != null
                ? () => widget.onRowTap!(item)
                : (row.onSelectChanged != null
                    ? () => row.onSelectChanged!(!isSelected)
                    : null),
            onLongPress:
                widget.showCheckboxColumn && widget.onSelectionChanged != null
                    ? () => widget.onSelectionChanged!(item, !isSelected)
                    : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: widget.columns.asMap().entries.map((entry) {
                  final colIndex = entry.key;
                  final column = entry.value;
                  final cell = colIndex < row.cells.length
                      ? row.cells[colIndex]
                      : const DataCell(SizedBox.shrink());
                  final labelText = column.label is Text
                      ? ((column.label as Text).data ?? '')
                      : '';

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacingMd,
                      vertical: 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (labelText.isNotEmpty) ...[
                          SizedBox(
                            width: 110,
                            child: Text(
                              labelText,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(child: cell.child),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      );
      },
    );
  }
}

const Object _cursorUnset = Object();

/// Estado imutável reutilizável para paginação por cursor (`OpmeCursorPagination`).
class PaginationState<T> {
  final List<T> items;
  final bool isLoading;
  final bool hasMore;
  final String? cursor;
  final int totalCount;

  const PaginationState({
    this.items = const [],
    this.isLoading = false,
    this.hasMore = false,
    this.cursor,
    this.totalCount = 0,
  });

  PaginationState<T> copyWith({
    List<T>? items,
    bool? isLoading,
    bool? hasMore,
    Object? cursor = _cursorUnset,
    int? totalCount,
  }) {
    return PaginationState<T>(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      cursor: identical(cursor, _cursorUnset) ? this.cursor : cursor as String?,
      totalCount: totalCount ?? this.totalCount,
    );
  }
}

class PaginationNotifier<T> extends StateNotifier<PaginationState<T>> {
  PaginationNotifier() : super(const PaginationState());

  void setLoading(bool loading) {
    state = state.copyWith(isLoading: loading);
  }

  void setItems(
    List<T> items, {
    bool append = false,
    bool hasMore = false,
    String? cursor,
    int? totalCount,
  }) {
    state = state.copyWith(
      items: append ? [...state.items, ...items] : items,
      isLoading: false,
      hasMore: hasMore,
      cursor: cursor,
      totalCount: totalCount ?? state.totalCount,
    );
  }

  void addItems(List<T> items, {bool hasMore = false, String? cursor}) {
    state = state.copyWith(
      items: [...state.items, ...items],
      isLoading: false,
      hasMore: hasMore,
      cursor: cursor,
    );
  }

  void clear() {
    state = const PaginationState();
  }
}
