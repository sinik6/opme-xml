import 'package:material_ui/material_ui.dart';

/// Cache em memória das bibliotecas já carregadas para evitar flicker (EC-03)
/// ao revisitar uma rota cujo chunk diferido já foi baixado.
final Set<String> _loadedLibraries = <String>{};

/// Carrega uma biblioteca Dart diferida (`deferred as`) sob demanda.
///
/// SPEC: .specs/otimizacoes-desempenho-web/SPEC.md (Etapa 2 / AC-02 / EC-03)
class DeferredScreen extends StatefulWidget {
  final String libraryKey;
  final Future<void> Function() loader;
  final WidgetBuilder builder;

  const DeferredScreen({
    super.key,
    required this.libraryKey,
    required this.loader,
    required this.builder,
  });

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  late bool _ready;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _ready = _loadedLibraries.contains(widget.libraryKey);
    if (!_ready) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      await widget.loader();
      _loadedLibraries.add(widget.libraryKey);
      if (mounted) {
        setState(() {
          _ready = true;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return widget.builder(context);
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 40),
              const SizedBox(height: 12),
              const Text('Não foi possível carregar o módulo desta tela.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  setState(() => _error = null);
                  _load();
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    return const Center(
      child: SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      ),
    );
  }
}
