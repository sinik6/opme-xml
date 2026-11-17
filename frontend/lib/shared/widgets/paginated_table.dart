import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tabela paginada com scroll infinito / cursor pagination
/// Compatível com desktop (tabela completa) e mobile (cards)

class PaginatedTable<T> extends ConsumerStatefulWidget {
  final List<DataColumn> columns;
  final List<T> data;
  final DataRow Function(T item, int index) rowBuilder;
  final bool isLoading;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final String? emptyMessage;
  final Widget? loadingWidget;
  final ScrollController? scrollController;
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
    this.loadingWidget,
    this.scrollController,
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
  late ScrollController _scrollController;
  bool _isLoadingMore = false;

  @override
  void initState() {
    super.initState();
    _scrollController = widget.scrollController ?? ScrollController();
    if (widget.onLoadMore != null) {
      _scrollController.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 &&
        !_isLoadingMore &&
        widget.hasMore &&
        widget.onLoadMore != null) {
      _isLoadingMore = true;
      widget.onLoadMore!();
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _isLoadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    if (widget.data.isEmpty && !widget.isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inbox_outlined,
                size: 64,
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.5),
              ),
              const SizedBox(height: 16),
              Text(
                widget.emptyMessage ?? 'Nenhum registro encontrado',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final columns = <DataColumn>[
      if (widget.showCheckboxColumn)
        DataColumn(
          label: Checkbox(
            value: widget.data.isNotEmpty &&
                widget.data.every((item) => widget.selectedItems.contains(item)),
            onChanged: widget.onSelectionChanged != null
                ? (value) {
                    for (final item in widget.data) {
                      widget.onSelectionChanged!(item, value ?? false);
                    }
                  }
                : null,
          ),
        ),
      ...widget.columns,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        
        if (isMobile) {
          return _buildMobileCards(context);
        }
        
        return _buildDesktopTable(context);
      },
    );
  }

  Widget _buildDesktopTable(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: widget.minWidth ?? 800,
        ),
        child: SingleChildScrollView(
          controller: _scrollController,
          child: Column(
            children: [
              DataTable(
                columns: widget.columns,
                rows: widget.data.asMap().entries.map((entry) {
                  final index = entry.key;
                  final item = entry.value;
                  final isSelected = widget.selectedItems.contains(item);
                  final baseRow = widget.rowBuilder(item, index);
                  
                  return DataRow(
                    cells: baseRow.cells,
                    selected: isSelected,
                    onSelectChanged: widget.showCheckboxColumn && widget.onSelectionChanged != null
                        ? (selected) => widget.onSelectionChanged!(item, selected ?? false)
                        : null,
                    onLongPress: widget.onRowTap != null
                        ? () => widget.onRowTap!(item)
                        : null,
                    color: baseRow.color,
                  );
                }).toList(),
                showCheckboxColumn: widget.showCheckboxColumn,
                headingRowColor: WidgetStateProperty.resolveWith((states) =>
                    Theme.of(context).colorScheme.primaryContainer),
                dataRowMinHeight: 48,
                dataRowMaxHeight: 56,
                horizontalMargin: 16,
                columnSpacing: 16,
                dividerThickness: 1,
              ),
              if (widget.isLoading || _isLoadingMore)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: widget.loadingWidget ??
                      const Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileCards(BuildContext context) {
    return ListView.builder(
      controller: _scrollController,
      itemCount: widget.data.length + (widget.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= widget.data.length) {
          if (widget.isLoading || _isLoadingMore) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: widget.loadingWidget ?? const Center(child: CircularProgressIndicator()),
            );
          }
          return const SizedBox.shrink();
        }
        
        final item = widget.data[index];
        final isSelected = widget.selectedItems.contains(item);
        
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: InkWell(
            onTap: widget.onRowTap != null ? () => widget.onRowTap!(item) : null,
            onLongPress: widget.showCheckboxColumn && widget.onSelectionChanged != null
                ? () => widget.onSelectionChanged!(item, !isSelected)
                : null,
            child: Container(
              decoration: BoxDecoration(
                border: widget.showCheckboxColumn && isSelected
                    ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
                    : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: widget.columns.asMap().entries.map((entry) {
                  final colIndex = entry.key;
                  final column = entry.value;
                  final row = widget.rowBuilder(item, index);
                  final cell = colIndex < row.cells.length ? row.cells[colIndex] : DataCell(const SizedBox.shrink());
                  
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          column.label is Text
                              ? (column.label as Text).data ?? ''
                              : '',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: cell.child),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Provider para controle de paginação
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
    String? cursor,
    int? totalCount,
  }) {
    return PaginationState<T>(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      cursor: cursor ?? this.cursor,
      totalCount: totalCount ?? this.totalCount,
    );
  }
}

class PaginationNotifier<T> extends StateNotifier<PaginationState<T>> {
  PaginationNotifier() : super(PaginationState<T>());

  void setLoading(bool loading) {
    state = state.copyWith(isLoading: loading);
  }

  void setItems(List<T> items, {bool append = false, bool hasMore = false, String? cursor, int? totalCount}) {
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
      hasMore: hasMore,
      cursor: cursor,
    );
  }

  void clear() {
    state = PaginationState<T>();
  }
}