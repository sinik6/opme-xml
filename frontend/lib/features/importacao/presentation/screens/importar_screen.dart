import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/filter_chips.dart';

class ImportarScreen extends ConsumerStatefulWidget {
  const ImportarScreen({super.key});

  @override
  ConsumerState<ImportarScreen> createState() => _ImportarScreenState();
}

class _ImportarScreenState extends ConsumerState<ImportarScreen> {
  File? _selectedFile;
  String? _selectedUnidadeId;
  String? _selectedConvenioId;
  bool _isUploading = false;
  double _progress = 0;
  String? _statusMessage;
  Map<String, dynamic>? _importacaoResult;
  String? _errorMessage;

  final List<Map<String, dynamic>> _unidades = [
    {'id': '1', 'nome': 'Kora Hub Norte — Hospital Santa Thereza'},
    {'id': '2', 'nome': 'Kora Hub Norte — Hospital Palmas Medical'},
  ];

  final List<Map<String, dynamic>> _convenios = [
    {'id': '1', 'nome': 'Convênio A'},
    {'id': '2', 'nome': 'Convênio B'},
    {'id': '3', 'nome': 'Convênio C'},
  ];

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xml'],
      allowMultiple: false,
    );

    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final extension = result.files.single.extension?.toLowerCase();
      
      if (extension != 'xlsx' && extension != 'xml') {
        setState(() => _errorMessage = 'Apenas arquivos .xlsx ou .xml são permitidos');
        return;
      }

      if (file.lengthSync() > 100 * 1024 * 1024) {
        setState(() => _errorMessage = 'Arquivo muito grande (máx. 100MB)');
        return;
      }

      setState(() {
        _selectedFile = file;
        _errorMessage = null;
        _importacaoResult = null;
      });
    }
  }

  Future<void> _uploadFile() async {
    if (_selectedFile == null) return;
    if (_selectedUnidadeId == null) {
      setState(() => _errorMessage = 'Selecione uma unidade');
      return;
    }

    setState(() {
      _isUploading = true;
      _progress = 0;
      _statusMessage = 'Enviando arquivo...';
      _errorMessage = null;
      _importacaoResult = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final response = await api.uploadArquivo(
        filePath: _selectedFile!.path,
        unidadeId: _selectedUnidadeId!,
        convenioId: _selectedConvenioId,
      );

      setState(() {
        _isUploading = false;
        _importacaoResult = response;
        _statusMessage = 'Arquivo enviado. Processamento iniciado em background.';
      });

      // Navegar para detalhe da importação
      if (response['importacao_id'] != null) {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) {
            context.go('/importacoes/${response['importacao_id']}');
          }
        });
      }
    } catch (e) {
      setState(() {
        _isUploading = false;
        _errorMessage = 'Erro no upload: ${e.toString()}';
      });
    }
  }

  void _resetForm() {
    setState(() {
      _selectedFile = null;
      _selectedConvenioId = null;
      _importacaoResult = null;
      _errorMessage = null;
      _statusMessage = null;
      _progress = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Importar Arquivo'),
        actions: [
          if (_importacaoResult != null)
            TextButton.icon(
              onPressed: _resetForm,
              icon: const Icon(Icons.add),
              label: const Text('Nova Importação'),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Card: Seleção de Arquivo
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.description_outlined, color: theme.colorScheme.primary),
                            const SizedBox(width: AppSpacing.sm),
                            Text('Arquivo', style: theme.textTheme.titleMedium),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (_selectedFile == null) ...[
                          InkWell(
                            onTap: _pickFile,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(AppSpacing.xl),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: theme.colorScheme.outline,
                                  width: 2,
                                  style: BorderStyle.solid,
                                ),
                                borderRadius: BorderRadius.circular(AppRadius.lg),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.cloud_upload_outlined,
                                    size: 48,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    'Clique para selecionar arquivo',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    'XLSX ou XML · Máx. 100MB',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _selectedFile!.path.endsWith('.xlsx')
                                      ? Icons.table_chart_outlined
                                      : Icons.code_outlined,
                                  color: theme.colorScheme.primary,
                                  size: 32,
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _selectedFile!.path.split('/').last,
                                        style: theme.textTheme.titleMedium,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '${(_selectedFile!.lengthSync() / 1024 / 1024).toStringAsFixed(2)} MB',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => setState(() => _selectedFile = null),
                                  icon: const Icon(Icons.close),
                                  label: const Text('Remover'),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_errorMessage != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.error_outline, color: theme.colorScheme.error),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.lg),

                // Card: Configurações
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.settings_outlined, color: theme.colorScheme.primary),
                            const SizedBox(width: AppSpacing.sm),
                            Text('Configurações', style: theme.textTheme.titleMedium),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        DropdownButtonFormField<String>(
                          value: _selectedUnidadeId,
                          decoration: const InputDecoration(
                            labelText: 'Unidade *',
                            prefixIcon: Icon(Icons.business_outlined),
                          ),
                          items: _unidades.map((u) => DropdownMenuItem(
                            value: u['id'],
                            child: Text(u['nome']),
                          )).toList(),
                          onChanged: (v) => setState(() => _selectedUnidadeId = v),
                          validator: (v) => v == null ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        DropdownButtonFormField<String>(
                          value: _selectedConvenioId,
                          decoration: const InputDecoration(
                            labelText: 'Convênio (opcional)',
                            prefixIcon: Icon(Icons.account_balance_outlined),
                          ),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('Não informado')),
                            ..._convenios.map((c) => DropdownMenuItem(
                              value: c['id'],
                              child: Text(c['nome']),
                            )),
                          ],
                          onChanged: (v) => setState(() => _selectedConvenioId = v),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.xl),

                // Botão de Upload
                if (_selectedFile != null && !_isUploading && _importacaoResult == null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _uploadFile,
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: const Text('Enviar e Processar', style: TextStyle(fontSize: 16)),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                      ),
                    ),
                  ),

                // Progresso
                if (_isUploading) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  _statusMessage ?? 'Processando...',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                              Text(
                                '${(_progress * 100).toStringAsFixed(0)}%',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          LinearProgressIndicator(value: _progress),
                        ],
                      ),
                    ),
                  ),
                ],

                // Resultado
                if (_importacaoResult != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    color: theme.colorScheme.successContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle, color: theme.colorScheme.success, size: 28),
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                'Importação Enviada',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: theme.colorScheme.onSuccessContainer,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'ID: ${_importacaoResult!['importacao_id']}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: 'JetBrains Mono',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            _importacaoResult!['message'] ?? 'Processamento iniciado em background.',
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          FilledButton.icon(
                            onPressed: () => context.go('/importacoes/${_importacaoResult!['importacao_id']}'),
                            icon: const Icon(Icons.visibility),
                            label: const Text('Acompanhar Progresso'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}