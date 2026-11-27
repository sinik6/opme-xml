import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';

/// Tela Web-safe de upload de arquivos XLSX e XML TISS (`SPEC.md` 3.2, 3.3 e `AC-07`).
///
/// Zero `dart:io` — utiliza exclusivamente `PlatformFile.bytes` (`Uint8List`)
/// e trata HTTP 409 Conflict permitindo reimportação explícita (`force: true`).
class ImportarScreen extends ConsumerStatefulWidget {
  const ImportarScreen({super.key});

  @override
  ConsumerState<ImportarScreen> createState() => _ImportarScreenState();
}

class _ImportarScreenState extends ConsumerState<ImportarScreen> {
  static const int _maxFileBytes = 100 * 1024 * 1024; // 100 MB

  PlatformFile? _selectedFile;
  int? _selectedUnidadeId;
  int? _selectedConvenioId;
  List<Map<String, dynamic>> _convenios = const [];
  bool _loadingConvenios = false;

  bool _isUploading = false;
  double _uploadProgress = 0;
  String? _statusMessage;
  String? _errorMessage;
  Map<String, dynamic>? _importacaoResult;

  @override
  void initState() {
    super.initState();
    _selectedUnidadeId = ref.read(selectedUnidadeIdProvider);
    Future.microtask(_loadConvenios);
  }

  Future<void> _loadConvenios() async {
    if (!mounted) return;
    setState(() => _loadingConvenios = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true);
      final raw = res['results'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _convenios = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loadingConvenios = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingConvenios = false);
    }
  }

  Future<void> _pickFile() async {
    if (_isUploading) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'xml'],
        allowMultiple: false,
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final ext = (picked.extension ?? '').toLowerCase();

      if (ext != 'xlsx' && ext != 'xml') {
        setState(() {
          _errorMessage =
              'Formato inválido. Selecione exclusivamente arquivos .xlsx ou .xml.';
        });
        return;
      }

      if (picked.size > _maxFileBytes) {
        setState(() {
          _errorMessage =
              'O arquivo excede o limite máximo permitido de 100 MB.';
        });
        return;
      }

      if (picked.bytes == null || picked.bytes!.isEmpty) {
        setState(() {
          _errorMessage =
              'Não foi possível ler os bytes do arquivo no navegador. Tente selecioná-lo novamente.';
        });
        return;
      }

      setState(() {
        _selectedFile = picked;
        _errorMessage = null;
        _importacaoResult = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Falha ao selecionar o arquivo: ${ApiClient.extractErrorMessage(e)}';
      });
    }
  }

  Future<void> _uploadFile({bool force = false}) async {
    final file = _selectedFile;
    final Uint8List? bytes = file?.bytes;
    if (file == null || bytes == null) {
      setState(() => _errorMessage = 'Selecione um arquivo XLSX ou XML.');
      return;
    }
    if (_selectedUnidadeId == null) {
      setState(() => _errorMessage = 'Selecione a unidade hospitalar de destino.');
      return;
    }

    setState(() {
      _isUploading = true;
      _uploadProgress = 0;
      _statusMessage = force
          ? 'Reenviando arquivo com substituição autorizada...'
          : 'Transmitindo arquivo para validação SHA-256...';
      _errorMessage = null;
      _importacaoResult = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final response = await api.uploadArquivo(
        bytes: bytes,
        fileName: file.name,
        unidadeId: _selectedUnidadeId!,
        convenioId: _selectedConvenioId,
        force: force,
        onSendProgress: (sent, total) {
          if (!mounted) return;
          if (total > 0) {
            setState(() {
              _uploadProgress = (sent / total).clamp(0.0, 1.0);
              if (_uploadProgress >= 0.99) {
                _statusMessage =
                    'Validando integridade e enfileirando processamento assíncrono...';
              }
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _uploadProgress = 1.0;
        _importacaoResult = response;
        _statusMessage = null;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _statusMessage = null;
      });

      if (e.response?.statusCode == 409) {
        await _showDuplicateConflictDialog(e.response?.data);
        return;
      }

      setState(() {
        _errorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Falha ao enviar o arquivo para importação.',
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _statusMessage = null;
        _errorMessage = ApiClient.extractErrorMessage(e);
      });
    }
  }

  Future<void> _showDuplicateConflictDialog(dynamic responseData) async {
    Map<String, dynamic> details = const {};
    String conflictMessage =
        'Este arquivo já foi importado anteriormente nesta unidade hospitalar (hash SHA-256 idêntico).';

    if (responseData is Map) {
      final err = responseData['error'];
      if (err is Map) {
        if (err['message'] != null) {
          conflictMessage = err['message'].toString();
        }
        if (err['details'] is Map) {
          details = Map<String, dynamic>.from(err['details'] as Map);
        }
      } else {
        details = Map<String, dynamic>.from(responseData);
      }
    }

    final existingId = details['importacao_id']?.toString();
    final nomeOriginal =
        details['nome_original']?.toString() ?? _selectedFile?.name ?? '—';
    final statusAnterior = details['status']?.toString() ?? 'concluido';
    final criadoEm = DateFormatter.formatDateTime(details['criado_em']);

    final decision = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final appColors = ctx.appColors;

        return AlertDialog(
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: appColors.warningContainer,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: appColors.warning,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Arquivo Duplicado Detectado'),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conflictMessage,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacingMd),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacingMd),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Importação Anterior Registrada',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _ConflictDetailLine(
                        label: 'Arquivo',
                        value: nomeOriginal,
                      ),
                      if (criadoEm.isNotEmpty)
                        _ConflictDetailLine(
                          label: 'Data de envio',
                          value: criadoEm,
                        ),
                      if (existingId != null && existingId.isNotEmpty)
                        _ConflictDetailLine(
                          label: 'ID do lote',
                          value: StringFormatter.truncate(existingId, 24),
                          monospace: true,
                        ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            'Status: ',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          ImportacaoStatusChips.build(statusAnterior),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacingMd),
                Text(
                  'Ao forçar a reimportação, o sistema criará um novo lote rastreado substituindo de forma idempotente os itens anteriores sem duplicar saldos financeiros.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancelar'),
            ),
            if (existingId != null && existingId.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(ctx).pop('view_existing'),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Abrir Importação Anterior'),
              ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop('force'),
              icon: const Icon(Icons.replay_rounded, size: 18),
              label: const Text('Reimportar mesmo assim (Forçar)'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (decision == 'force') {
      await _uploadFile(force: true);
    } else if (decision == 'view_existing' &&
        existingId != null &&
        existingId.isNotEmpty) {
      context.go('/importacoes/$existingId');
    }
  }

  void _resetForm() {
    setState(() {
      _selectedFile = null;
      _importacaoResult = null;
      _errorMessage = null;
      _statusMessage = null;
      _uploadProgress = 0;
    });
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next && next != null && mounted) {
        setState(() => _selectedUnidadeId = next);
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final authState = ref.watch(authProvider);
    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);
    final unidades = unidadesAsync.valueOrNull ??
        authState.user?.unidadesOptions ??
        const <UnidadeOption>[];

    if (_selectedUnidadeId == null && unidades.length == 1) {
      _selectedUnidadeId = unidades.first.id;
    } else if (_selectedUnidadeId != null &&
        unidades.isNotEmpty &&
        !unidades.any((u) => u.id == _selectedUnidadeId)) {
      _selectedUnidadeId = unidades.first.id;
    }

    if (authState.user != null && !authState.podeImportar) {
      return Material(
        color: theme.scaffoldBackgroundColor,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingXl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacingXl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_person_outlined,
                        size: 52,
                        color: appColors.warning,
                      ),
                      const SizedBox(height: AppSpacingMd),
                      Text(
                        'Perfil Somente Consulta',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Seu perfil atual permite consultar importações, contas e relatórios, mas não possui permissão para enviar novos arquivos.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacingLg),
                      FilledButton.icon(
                        onPressed: () => context.go('/importacoes'),
                        icon: const Icon(Icons.folder_zip_outlined, size: 18),
                        label: const Text('Ver Histórico de Importações'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header contextual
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
                          'Importação de Contas Médicas & Demonstrativos TISS',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Envie planilhas operacionais (.xlsx) ou demonstrativos de análise de conta (.xml) até 100 MB.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => context.go('/mapeamentos'),
                          icon: const Icon(Icons.account_tree_outlined, size: 17),
                          label: const Text('Mapeamentos'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => context.go('/importacoes'),
                          icon: const Icon(Icons.history_rounded, size: 18),
                          label: const Text('Histórico'),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: AppSpacingLg),

                // Passo 1: Seleção do Arquivo Web-safe
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacingLg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '1',
                                style: AppTypography.labelMedium.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Selecione o Arquivo (.XLSX ou .XML)',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacingMd),
                        if (_selectedFile == null)
                          InkWell(
                            onTap: _isUploading ? null : _pickFile,
                            borderRadius: BorderRadius.circular(AppRadiusLg),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacingXl,
                                vertical: AppSpacingXxl,
                              ),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(AppRadiusLg),
                                border: Border.all(
                                  color: cs.primary.withValues(alpha: 0.35),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 60,
                                    height: 60,
                                    decoration: BoxDecoration(
                                      color: cs.primaryContainer,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.cloud_upload_outlined,
                                      size: 30,
                                      color: cs.primary,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacingMd),
                                  Text(
                                    'Clique para selecionar o arquivo no computador',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Suporta planilhas Excel (.xlsx) e XML padrão ANS/TISS (.xml) · Limite 100 MB',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(AppSpacingMd),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(AppRadiusLg),
                              border: Border.all(
                                color: cs.primary.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: cs.primary.withValues(alpha: 0.14),
                                    borderRadius:
                                        BorderRadius.circular(AppRadiusMd),
                                  ),
                                  child: Icon(
                                    (_selectedFile!.extension ?? '')
                                                .toLowerCase() ==
                                            'xml'
                                        ? Icons.code_rounded
                                        : Icons.table_view_rounded,
                                    color: cs.primary,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: AppSpacingMd),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _selectedFile!.name,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          StatusChip(
                                            label: (_selectedFile!.extension ??
                                                    'arquivo')
                                                .toUpperCase(),
                                            backgroundColor: cs.primary
                                                .withValues(alpha: 0.14),
                                            textColor: cs.primary,
                                          ),
                                          Text(
                                            _formatBytes(_selectedFile!.size),
                                            style: AppTypography.monetarySmall
                                                .copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (!_isUploading)
                                  TextButton.icon(
                                    onPressed: _resetForm,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Trocar'),
                                  ),
                              ],
                            ),
                          ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: AppSpacingMd),
                          Container(
                            padding: const EdgeInsets.all(AppSpacingMd),
                            decoration: BoxDecoration(
                              color: cs.errorContainer,
                              borderRadius: BorderRadius.circular(AppRadiusMd),
                              border: Border.all(
                                color: cs.error.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  color: cs.error,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onErrorContainer,
                                      fontWeight: FontWeight.w600,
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

                const SizedBox(height: AppSpacingLg),

                // Passo 2: Unidade e Convênio reais da API
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacingLg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '2',
                                style: AppTypography.labelMedium.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Vínculo Institucional',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacingMd),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final sideBySide = constraints.maxWidth >= 560;
                            final unidadeField = InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Unidade Hospitalar *',
                                prefixIcon: Icon(Icons.local_hospital_outlined),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int?>(
                                  value: unidades.any(
                                          (u) => u.id == _selectedUnidadeId)
                                      ? _selectedUnidadeId
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  hint: Text(
                                    unidadesAsync.isLoading
                                        ? 'Carregando unidades...'
                                        : 'Selecione a unidade',
                                  ),
                                  items: unidades.map((u) {
                                    return DropdownMenuItem<int?>(
                                      value: u.id,
                                      child: Text(
                                        u.nome,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: _isUploading
                                      ? null
                                      : (val) {
                                          setState(
                                            () => _selectedUnidadeId = val,
                                          );
                                          if (val != null) {
                                            ref
                                                .read(selectedUnidadeIdProvider
                                                    .notifier)
                                                .selectUnidade(val);
                                          }
                                        },
                                ),
                              ),
                            );

                            final convenioField = InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Convênio / Operadora (opcional)',
                                prefixIcon: Icon(Icons.handshake_outlined),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int?>(
                                  value: _convenios.any((c) =>
                                          (c['id'] as int?) ==
                                          _selectedConvenioId)
                                      ? _selectedConvenioId
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  hint: Text(
                                    _loadingConvenios
                                        ? 'Carregando convênios...'
                                        : 'Detectar automaticamente / Geral',
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('Não especificado (Geral)'),
                                    ),
                                    ..._convenios.map((c) {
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
                                  onChanged: _isUploading
                                      ? null
                                      : (val) => setState(
                                            () => _selectedConvenioId = val,
                                          ),
                                ),
                              ),
                            );

                            if (sideBySide) {
                              return Row(
                                children: [
                                  Expanded(child: unidadeField),
                                  const SizedBox(width: AppSpacingMd),
                                  Expanded(child: convenioField),
                                ],
                              );
                            }
                            return Column(
                              children: [
                                unidadeField,
                                const SizedBox(height: AppSpacingMd),
                                convenioField,
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacingLg),

                // Botão Primário de Envio
                if (_selectedFile != null &&
                    !_isUploading &&
                    _importacaoResult == null)
                  FadeSlideIn(
                    child: FilledButton.icon(
                      onPressed: () => _uploadFile(force: false),
                      icon: const Icon(Icons.rocket_launch_outlined, size: 20),
                      label: const Text('Enviar e Iniciar Processamento'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),

                // Barra de Progresso Real (onSendProgress)
                if (_isUploading)
                  FadeSlideIn(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacingLg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2.5),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _statusMessage ?? 'Enviando arquivo...',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  NumberFormatter.formatPercent(
                                    _uploadProgress * 100,
                                    decimalDigits: 0,
                                  ),
                                  style: AppTypography.monetary.copyWith(
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacingMd),
                            ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(AppRadiusFull),
                              child: LinearProgressIndicator(
                                value: _uploadProgress > 0
                                    ? _uploadProgress
                                    : null,
                                minHeight: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Card de Sucesso 202 Accepted
                if (_importacaoResult != null)
                  FadeSlideIn(
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacingLg),
                      decoration: BoxDecoration(
                        color: appColors.successContainer,
                        borderRadius: BorderRadius.circular(AppRadiusLg),
                        border: Border.all(
                          color: appColors.success.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                color: appColors.success,
                                size: 28,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Arquivo Recebido com Sucesso',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: appColors.onSuccessContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              StatusPulseBadge(
                                label: (_importacaoResult!['status']
                                            ?.toString() ??
                                        'recebido')
                                    .toUpperCase(),
                                color: appColors.success,
                                pulse: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacingSm + 4),
                          Text(
                            _importacaoResult!['message']?.toString() ??
                                'Processamento assíncrono iniciado pelo worker Celery.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: appColors.onSuccessContainer,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            'Protocolo: ${_importacaoResult!['importacao_id'] ?? '—'}',
                            style: AppTypography.code.copyWith(
                              color: appColors.onSuccessContainer,
                            ),
                          ),
                          if (_importacaoResult!['reimportacao_de'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Reimportação vinculada ao lote anterior: ${_importacaoResult!['reimportacao_de']}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: appColors.onSuccessContainer,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacingMd),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              if (_importacaoResult!['importacao_id'] != null)
                                FilledButton.icon(
                                  onPressed: () => context.go(
                                    '/importacoes/${_importacaoResult!['importacao_id']}',
                                  ),
                                  icon: const Icon(
                                    Icons.analytics_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Acompanhar Processamento em Tempo Real',
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: _resetForm,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Nova Importação'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConflictDetailLine extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;

  const _ConflictDetailLine({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              '$label:',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: monospace
                  ? AppTypography.monetarySmall.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
