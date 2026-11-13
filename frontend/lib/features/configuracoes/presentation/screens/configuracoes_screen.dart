import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart'

class ConfiguracoesScreen extends ConsumerStatefulWidget {
  const ConfiguracoesScreen({super.key});
  @override ConsumerState<ConfiguracoesScreen> createState() => _ConfiguracoesScreenState();
}

class _ConfiguracoesScreenState extends ConsumerState<ConfiguracoesScreen> {
  ThemeMode _themeMode = ThemeMode.system;
  bool _compactMode = false;
  int _pageSize = 50;
  String _apiBaseUrl = 'http://localhost:8000';

  @override void initState() { super.initState(); _loadPrefs(); }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _themeMode = ThemeMode.values[prefs.getInt('theme_mode') ?? 0];
      _compactMode = prefs.getBool('compact_mode') ?? false;
      _pageSize = prefs.getInt('page_size') ?? 50;
      _apiBaseUrl = prefs.getString('api_base_url') ?? 'http://localhost:8000';
    });
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('theme_mode', _themeMode.index);
    await prefs.setBool('compact_mode', _compactMode);
    await prefs.setInt('page_size', _pageSize);
    await prefs.setString('api_base_url', _apiBaseUrl);
  }

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(padding: const EdgeInsets.all(AppSpacing.md), children: [
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Aparência', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          ListTile(leading: Icon(_themeMode == ThemeMode.light ? Icons.light_mode : _themeMode == ThemeMode.dark ? Icons.dark_mode : Icons.brightness_auto), title: const Text('Tema'), subtitle: Text(_themeMode == ThemeMode.light ? 'Claro' : _themeMode == ThemeMode.dark ? 'Escuro' : 'Sistema'), trailing: DropdownButton<ThemeMode>(value: _themeMode, items: const [DropdownMenuItem(value: ThemeMode.system, child: Text('Sistema')), DropdownMenuItem(value: ThemeMode.light, child: Text('Claro')), DropdownMenuItem(value: ThemeMode.dark, child: Text('Escuro'))], onChanged: (v) { if (v != null) { setState(() => _themeMode = v); _savePrefs(); } })),
          SwitchListTile(title: const Text('Modo Compacto'), subtitle: const Text('Reduz espaçamentos para mais densidade'), value: _compactMode, onChanged: (v) { setState(() => _compactMode = v); _savePrefs(); }, secondary: const Icon(Icons.view_compact)),
          ListTile(title: const Text('Itens por página'), subtitle: Text('$_pageSize'), trailing: DropdownButton<int>(value: _pageSize, items: [20, 50, 100, 200].map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(), onChanged: (v) { if (v != null) { setState(() => _pageSize = v); _savePrefs(); } })),
        ]))),
        const SizedBox(height: AppSpacing.md),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Conexão', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          TextFormField(initialValue: _apiBaseUrl, decoration: const InputDecoration(labelText: 'URL Base da API', prefixIcon: Icon(Icons.link)), onChanged: (v) => _apiBaseUrl = v, onFieldSubmitted: (_) => _savePrefs()),
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(onPressed: () async { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Teste de conexão - a implementar'))); }, icon: const Icon(Icons.wifi_tethering), label: const Text('Testar Conexão')),
        ]))),
        const SizedBox(height: AppSpacing.md),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Dados e Cache', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          ListTile(leading: const Icon(Icons.delete_sweep, color: Colors.red), title: const Text('Limpar Cache'), subtitle: const Text('Remove dados temporários e offline'), trailing: const Icon(Icons.chevron_right), onTap: () { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache limpo'))); }),
          ListTile(leading: const Icon(Icons.download, color: theme.colorScheme.primary), title: const Text('Exportar Configurações'), subtitle: const Text('Backup das preferências locais'), trailing: const Icon(Icons.chevron_right), onTap: () {}),
          ListTile(leading: const Icon(Icons.upload, color: theme.colorScheme.primary), title: const Text('Importar Configurações'), subtitle: const Text('Restaurar preferências de backup'), trailing: const Icon(Icons.chevron_right), onTap: () {}),
        ]))),
        const SizedBox(height: AppSpacing.md),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sobre', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          _AboutRow(label: 'Versão', value: '1.0.0'),
          _AboutRow(label: 'Build', value: '2026.11.13'),
          _AboutRow(label: 'Ambiente', value: 'Desenvolvimento'),
          _AboutRow(label: 'API', value: _apiBaseUrl),
          const SizedBox(height: AppSpacing.md),
          Row(children: [TextButton.icon(onPressed: () {}, icon: const Icon(Icons.code), label: const Text('Código Fonte')), const SizedBox(width: AppSpacing.md), TextButton.icon(onPressed: () {}, icon: const Icon(Icons.bug_report), label: const Text('Reportar Bug')), const SizedBox(width: AppSpacing.md), TextButton.icon(onPressed: () {}, icon: const Icon(Icons.help), label: const Text('Ajuda'))]),
        ]))),
      ]),
    );
  }
}

class _AboutRow extends StatelessWidget { final String label; final String value;
  const _AboutRow({required this.label, required this.value});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs), child: Row(children: [SizedBox(width: 100, child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))), Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))])); }
}