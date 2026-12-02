import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sinal reativo incrementado quando o refresh de sessão (`401`) falha.
final sessionExpiredSignalProvider = StateProvider<int>((ref) => 0);

/// Override opcional de `baseUrl` configurável em `ConfiguracoesScreen`.
class ApiBaseUrlNotifier extends StateNotifier<String?> {
  static const String _prefsKey = 'api_base_url_override';

  ApiBaseUrlNotifier() : super(null) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefsKey);
    if (saved != null && saved.trim().isNotEmpty) {
      state = saved.trim();
    }
  }

  Future<void> setBaseUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = url?.trim() ?? '';
    if (clean.isEmpty) {
      await prefs.remove(_prefsKey);
      state = null;
    } else {
      final normalized = clean.endsWith('/')
          ? clean.substring(0, clean.length - 1)
          : clean;
      await prefs.setString(_prefsKey, normalized);
      state = normalized;
    }
  }
}

final apiBaseUrlOverrideProvider =
    StateNotifierProvider<ApiBaseUrlNotifier, String?>((ref) {
  return ApiBaseUrlNotifier();
});

/// Cliente HTTP centralizado do Sistema OPME.
///
/// Recursos principais:
/// - `baseUrl` via `--dart-define=API_BASE_URL` (default `''` relativo no Nginx Web `:8080`).
/// - `QueuedInterceptorsWrapper` (`EC-01`) serializando renovação JWT `401` sem race condition.
/// - Suporte nativo a `OpmeCursorPagination` (`cursor`, `extractCursor`).
/// - Upload Web-safe com `MultipartFile.fromBytes(bytes, filename: fileName)` (zero `dart:io`).
class ApiClient {
  static const String configuredEnvBaseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');

  final Dio _dio;
  final String baseUrl;
  final VoidCallback? onSessionExpired;

  static String resolveDefaultBaseUrl([String? overrideUrl]) {
    if (overrideUrl != null && overrideUrl.trim().isNotEmpty) {
      return overrideUrl.trim();
    }
    if (configuredEnvBaseUrl.isNotEmpty) {
      return configuredEnvBaseUrl;
    }
    if (kIsWeb) {
      // Em produção/Docker via Nginx (:8080/:80/:443), origem relativa '' roteia /api/v1/ sem CORS.
      return '';
    }
    return 'http://localhost:8000';
  }

  ApiClient(
    this.baseUrl, {
    this.onSessionExpired,
    Dio? customDio,
  }) : _dio = customDio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 30),
                receiveTimeout: const Duration(seconds: 90),
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            ) {
    if (customDio == null) {
      _configureInterceptors();
    }
  }

  Dio get dio => _dio;

  void _configureInterceptors() {
    _dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onRequest: (options, handler) async {
          if (!_isPublicAuthEndpoint(options.path)) {
            final prefs = await SharedPreferences.getInstance();
            final token = prefs.getString('access_token');
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          return handler.next(options);
        },
        onError: (error, handler) async {
          final statusCode = error.response?.statusCode;
          final requestPath = error.requestOptions.path;

          if (statusCode != 401 || _isAuthEndpoint(requestPath)) {
            return handler.next(error);
          }

          // Evita loop caso a retry já tenha falhado com 401
          if (error.requestOptions.extra['_retried_after_refresh'] == true) {
            await _clearStoredTokens();
            onSessionExpired?.call();
            return handler.next(error);
          }

          final prefs = await SharedPreferences.getInstance();
          final currentAccess = prefs.getString('access_token');
          final sentAuth =
              error.requestOptions.headers['Authorization']?.toString() ?? '';
          final sentToken = sentAuth.startsWith('Bearer ')
              ? sentAuth.substring(7).trim()
              : '';

          // Se outra requisição anterior na fila já renovou o access_token, apenas reenvia!
          if (currentAccess != null &&
              currentAccess.isNotEmpty &&
              sentToken.isNotEmpty &&
              currentAccess != sentToken) {
            try {
              final retryResponse =
                  await _retryWithToken(error.requestOptions, currentAccess);
              return handler.resolve(retryResponse);
            } on DioException catch (retryErr) {
              return handler.next(retryErr);
            }
          }

          final refreshToken = prefs.getString('refresh_token');
          if (refreshToken == null || refreshToken.isEmpty) {
            await _clearStoredTokens();
            onSessionExpired?.call();
            return handler.next(error);
          }

          try {
            final refreshDio = Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 20),
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            );

            final response = await refreshDio.post<Map<String, dynamic>>(
              '/api/v1/auth/refresh/',
              data: {'refresh': refreshToken},
            );

            final data = response.data ?? const <String, dynamic>{};
            final newAccess = data['access']?.toString();
            final newRefresh = data['refresh']?.toString();

            if (newAccess == null || newAccess.isEmpty) {
              throw StateError('Refresh não retornou access token.');
            }

            await prefs.setString('access_token', newAccess);
            if (newRefresh != null && newRefresh.isNotEmpty) {
              await prefs.setString('refresh_token', newRefresh);
            }

            final retryResponse =
                await _retryWithToken(error.requestOptions, newAccess);
            return handler.resolve(retryResponse);
          } catch (_) {
            await _clearStoredTokens();
            onSessionExpired?.call();
            return handler.next(error);
          }
        },
      ),
    );
  }

  Future<Response<dynamic>> _retryWithToken(
    RequestOptions requestOptions,
    String accessToken,
  ) {
    final headers = Map<String, dynamic>.from(requestOptions.headers)
      ..['Authorization'] = 'Bearer $accessToken';
    final extra = Map<String, dynamic>.from(requestOptions.extra)
      ..['_retried_after_refresh'] = true;

    return _dio.fetch<dynamic>(
      requestOptions.copyWith(
        headers: headers,
        extra: extra,
      ),
    );
  }

  bool _isPublicAuthEndpoint(String path) {
    return path.contains('/auth/login/') || path.contains('/auth/refresh/');
  }

  bool _isAuthEndpoint(String path) {
    return path.contains('/auth/login/') ||
        path.contains('/auth/refresh/') ||
        path.contains('/auth/logout/');
  }

  Future<void> _clearStoredTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
  }

  // ---------------------------------------------------------------------------
  // Utilitários Estáticos de Paginação Cursor & Tratamento de Erros
  // ---------------------------------------------------------------------------

  /// Extrai o token `cursor` de uma URL `next`/`previous` retornada pelo DRF `OpmeCursorPagination`.
  static String? extractCursor(dynamic nextUrlOrCursor) {
    if (nextUrlOrCursor == null) return null;
    final raw = nextUrlOrCursor.toString().trim();
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.queryParameters.containsKey('cursor')) {
      final cursor = uri.queryParameters['cursor'];
      return (cursor != null && cursor.isNotEmpty) ? cursor : null;
    }
    // Caso já seja o token puro do cursor sem URL completa
    if (!raw.startsWith('http://') && !raw.startsWith('https://') && !raw.startsWith('/')) {
      return raw;
    }
    return null;
  }

  /// Extrai mensagem amigável do envelope `{"error": {"code", "message", "details"}}` do backend.
  static String extractErrorMessage(
    Object error, {
    String fallback = 'Não foi possível concluir a operação.',
  }) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final errObj = data['error'];
        if (errObj is Map) {
          final msg = errObj['message']?.toString();
          final details = errObj['details'];
          if (details is Map && details.isNotEmpty) {
            final firstVal = details.values.first;
            if (firstVal is List && firstVal.isNotEmpty) {
              return firstVal.first.toString();
            }
            if (firstVal != null && firstVal.toString().isNotEmpty) {
              return firstVal.toString();
            }
          }
          if (msg != null && msg.isNotEmpty) return msg;
        }
        if (data['detail'] != null) {
          return data['detail'].toString();
        }
        if (data['message'] != null) {
          return data['message'].toString();
        }
        if (data.isNotEmpty) {
          final firstVal = data.values.first;
          if (firstVal is List && firstVal.isNotEmpty) {
            return firstVal.first.toString();
          }
        }
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionError) {
        return 'Servidor indisponível no momento. Verifique sua conexão.';
      }
      return error.message ?? fallback;
    }
    return error.toString();
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  /// Normaliza coleções paginadas (ou listas simples) garantindo `results` e `next_cursor`.
  Map<String, dynamic> _asCollection(dynamic data) {
    if (data is List) {
      return <String, dynamic>{
        'results': data,
        'next': null,
        'previous': null,
        'next_cursor': null,
        'count': data.length,
      };
    }
    final map = _asMap(data);
    return <String, dynamic>{
      ...map,
      'results': map['results'] is List ? map['results'] : <dynamic>[],
      'next_cursor': extractCursor(map['next']),
      'previous_cursor': extractCursor(map['previous']),
    };
  }

  Object? _cleanId(Object? id) {
    if (id == null) return null;
    if (id is int) return id;
    final str = id.toString().trim();
    if (str.isEmpty) return null;
    return int.tryParse(str) ?? str;
  }

  String? _cleanStr(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  // ---------------------------------------------------------------------------
  // 1. Auth & Usuários
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/auth/login/',
      data: {
        'email': email.trim(),
        'password': password,
      },
    );
    return _asMap(response.data);
  }

  Future<void> logout({String? refreshToken}) async {
    final prefs = await SharedPreferences.getInstance();
    final tokenToRevoke = refreshToken ?? prefs.getString('refresh_token');
    try {
      if (tokenToRevoke != null && tokenToRevoke.isNotEmpty) {
        await _dio.post<dynamic>(
          '/api/v1/auth/logout/',
          data: {'refresh': tokenToRevoke},
        );
      }
    } catch (_) {
      // Mesmo se o token já estiver expirado/revogado no servidor, limpamos a sessão local.
    } finally {
      await _clearStoredTokens();
    }
  }

  Future<Map<String, dynamic>> getMe() async {
    final response = await _dio.get<dynamic>('/api/v1/auth/usuarios/me/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateMe(Map<String, dynamic> data) async {
    final response = await _dio.patch<dynamic>(
      '/api/v1/auth/usuarios/me/',
      data: data,
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getUsuarios({
    String? cursor,
    int pageSize = 50,
    String? perfil,
    bool? ativo,
    Object? unidadeId,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/auth/usuarios/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(perfil) != null) 'perfil': _cleanStr(perfil),
        if (ativo != null) 'ativo': ativo,
        if (_cleanId(unidadeId) != null) 'unidades': _cleanId(unidadeId),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createUsuario(Map<String, dynamic> data) async {
    final response = await _dio.post<dynamic>('/api/v1/auth/usuarios/', data: data);
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateUsuario(
    int id,
    Map<String, dynamic> data,
  ) async {
    final response = await _dio.patch<dynamic>(
      '/api/v1/auth/usuarios/$id/',
      data: data,
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> toggleUsuarioAtivo(int id) async {
    final response =
        await _dio.post<dynamic>('/api/v1/auth/usuarios/$id/toggle_ativo/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> changePassword({
    required String oldPassword,
    required String newPassword,
    String? newPasswordConfirm,
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/auth/usuarios/change_password/',
      data: {
        'old_password': oldPassword,
        'new_password': newPassword,
        'new_password_confirm': newPasswordConfirm ?? newPassword,
      },
    );
    return _asMap(response.data);
  }

  // ---------------------------------------------------------------------------
  // 2. Unidades & Convênios
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getUnidades({
    String? cursor,
    int pageSize = 200,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/unidades/unidades/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getConvenios({
    String? cursor,
    int pageSize = 200,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/unidades/convenios/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  // ---------------------------------------------------------------------------
  // 3. Dashboard Executivo
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getDashboardResumo({
    int? unidadeId,
    String? dataInicio,
    String? dataFim,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/dashboard/resumo/',
      queryParameters: <String, dynamic>{
        if (unidadeId != null) 'unidade': unidadeId,
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
      },
    );
    return _asMap(response.data);
  }

  // ---------------------------------------------------------------------------
  // 4. Importações & Mapeamento de Colunas
  // ---------------------------------------------------------------------------

  /// Upload Web-safe via bytes (`FilePicker` com `withData: true`), sem `dart:io`.
  ///
  /// Retorna `202 Accepted` com `{importacao_id, status, tipo_arquivo, message}`.
  /// Em caso de arquivo duplicado na unidade com `force == false`, lança `DioException` com `statusCode == 409`.
  Future<Map<String, dynamic>> uploadArquivo({
    required Uint8List bytes,
    required String fileName,
    required Object unidadeId,
    Object? convenioId,
    bool force = false,
    ProgressCallback? onSendProgress,
  }) async {
    final formData = FormData.fromMap(<String, dynamic>{
      'file': MultipartFile.fromBytes(bytes, filename: fileName),
      'unidade_id': _cleanId(unidadeId),
      if (_cleanId(convenioId) != null) 'convenio_id': _cleanId(convenioId),
      'force': force,
    });

    final response = await _dio.post<dynamic>(
      '/api/v1/importacoes/upload/',
      data: formData,
      options: Options(
        contentType: 'multipart/form-data',
        sendTimeout: const Duration(minutes: 3),
        receiveTimeout: const Duration(minutes: 3),
      ),
      onSendProgress: onSendProgress,
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getImportacoes({
    String? cursor,
    int? page,
    int pageSize = 50,
    Object? unidadeId,
    Object? convenioId,
    String? status,
    String? tipoArquivo,
    String? search,
    String? ordering,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/importacoes/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null) 'convenio': _cleanId(convenioId),
        if (_cleanStr(status) != null) 'status': _cleanStr(status),
        if (_cleanStr(tipoArquivo) != null) 'tipo_arquivo': _cleanStr(tipoArquivo),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
        if (_cleanStr(ordering) != null) 'ordering': _cleanStr(ordering),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getImportacao(String id) async {
    final response = await _dio.get<dynamic>('/api/v1/importacoes/$id/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getImportacaoErros(
    String id, {
    String? cursor,
    int? page,
    int pageSize = 50,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/importacoes/$id/erros/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getImportacaoConferencia(String id) async {
    final response =
        await _dio.get<dynamic>('/api/v1/importacoes/$id/conferencia/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getMapeamentos({
    String? cursor,
    int pageSize = 100,
    Object? unidadeId,
    Object? convenioId,
    String? tipoArquivo,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/importacoes/mapeamentos/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null) 'convenio': _cleanId(convenioId),
        if (_cleanStr(tipoArquivo) != null) 'tipo_arquivo': _cleanStr(tipoArquivo),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createMapeamento(
    Map<String, dynamic> data,
  ) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/importacoes/mapeamentos/',
      data: data,
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateMapeamento(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _dio.patch<dynamic>(
      '/api/v1/importacoes/mapeamentos/$id/',
      data: data,
    );
    return _asMap(response.data);
  }

  Future<void> deleteMapeamento(String id) async {
    await _dio.delete<dynamic>('/api/v1/importacoes/mapeamentos/$id/');
  }

  Future<Map<String, dynamic>> detectarMapeamento({
    required Object unidadeId,
    String tipoArquivo = 'xlsx',
    List<String>? headers,
    Object? convenioId,
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/importacoes/mapeamentos/detectar/',
      data: <String, dynamic>{
        'unidade_id': _cleanId(unidadeId),
        'tipo_arquivo': tipoArquivo,
        if (headers != null) 'headers': headers,
        if (_cleanId(convenioId) != null) 'convenio_id': _cleanId(convenioId),
      },
    );
    return _asMap(response.data);
  }

  // ---------------------------------------------------------------------------
  // 5. Contas Médicas, Procedimentos & Itens
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getContas({
    String? cursor,
    int? page,
    int pageSize = 50,
    bool all = false,
    Object? unidadeId,
    Object? convenioId,
    String? status,
    String? arquivoImportacaoId,
    String? search,
    String? dataInicio,
    String? dataFim,
    String? ordering,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/contas/',
      queryParameters: <String, dynamic>{
        if (all) 'all': 'true'
        else 'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null) 'convenio': _cleanId(convenioId),
        if (_cleanStr(status) != null) 'status_conta': _cleanStr(status),
        if (_cleanStr(arquivoImportacaoId) != null)
          'arquivo_importacao': _cleanStr(arquivoImportacaoId),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
        if (_cleanStr(ordering) != null) 'ordering': _cleanStr(ordering),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getConta(String id) async {
    final response = await _dio.get<dynamic>('/api/v1/contas/$id/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getContaResumo(String id) async {
    final response = await _dio.get<dynamic>('/api/v1/contas/$id/resumo/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getItensConta({
    String? cursor,
    int pageSize = 50,
    String? contaId,
    Object? unidadeId,
    Object? convenioId,
    String? tipoItem,
    String? classificacaoOrigem,
    bool? possivelDuplicidade,
    String? search,
    String? valorMin,
    String? valorMax,
    String? ordering,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/contas/itens/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(contaId) != null) 'conta': _cleanStr(contaId),
        if (_cleanId(unidadeId) != null) 'conta__unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null)
          'conta__convenio': _cleanId(convenioId),
        if (_cleanStr(tipoItem) != null) 'tipo_item': _cleanStr(tipoItem),
        if (_cleanStr(classificacaoOrigem) != null)
          'classificacao_origem': _cleanStr(classificacaoOrigem),
        if (possivelDuplicidade != null)
          'possivel_duplicidade': possivelDuplicidade,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
        if (_cleanStr(valorMin) != null) 'valor_min': _cleanStr(valorMin),
        if (_cleanStr(valorMax) != null) 'valor_max': _cleanStr(valorMax),
        if (_cleanStr(ordering) != null) 'ordering': _cleanStr(ordering),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> reclassificarItem(
    String id, {
    required String tipoItem,
    String motivo = '',
  }) async {
    final response = await _dio.patch<dynamic>(
      '/api/v1/contas/itens/$id/reclassificar/',
      data: <String, dynamic>{
        'tipo_item': tipoItem,
        'motivo': motivo,
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getProcedimentos({
    String? cursor,
    int pageSize = 50,
    String? contaId,
    Object? unidadeId,
    Object? convenioId,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/contas/procedimentos/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(contaId) != null) 'conta': _cleanStr(contaId),
        if (_cleanId(unidadeId) != null) 'conta__unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null)
          'conta__convenio': _cleanId(convenioId),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  // ---------------------------------------------------------------------------
  // 6. Busca Rápida & Sinônimos
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> buscarItens({
    required String q,
    String? tipo,
    Object? unidadeId,
    Object? convenioId,
    String? importacaoId,
    String? dataInicio,
    String? dataFim,
    String? statusGlosa,
    String? cursor,
    int? page,
    int pageSize = 50,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/busca/',
      queryParameters: <String, dynamic>{
        'q': q.trim(),
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipo) != null) 'tipo': _cleanStr(tipo),
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null) 'convenio': _cleanId(convenioId),
        if (_cleanStr(importacaoId) != null)
          'importacao': _cleanStr(importacaoId),
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
        if (_cleanStr(statusGlosa) != null)
          'status_glosa': _cleanStr(statusGlosa),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getSinonimos({
    String? cursor,
    int pageSize = 100,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/busca/sinonimos/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  // ---------------------------------------------------------------------------
  // 7. Glosas & Motivos de Glosa
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getGlosas({
    String? cursor,
    int? page,
    int pageSize = 50,
    Object? unidadeId,
    Object? convenioId,
    String? status,
    Object? motivoId,
    String? tipoItem,
    String? contaId,
    String? search,
    String? dataInicio,
    String? dataFim,
    String? valorMin,
    String? valorMax,
    String? ordering,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/glosas/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanId(unidadeId) != null)
          'item__conta__unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null)
          'item__conta__convenio': _cleanId(convenioId),
        if (_cleanStr(tipoItem) != null)
          'item__tipo_item': _cleanStr(tipoItem),
        if (_cleanStr(contaId) != null) 'item__conta': _cleanStr(contaId),
        if (_cleanStr(status) != null) 'status': _cleanStr(status),
        if (_cleanId(motivoId) != null) 'motivo': _cleanId(motivoId),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
        if (_cleanStr(valorMin) != null) 'valor_min': _cleanStr(valorMin),
        if (_cleanStr(valorMax) != null) 'valor_max': _cleanStr(valorMax),
        if (_cleanStr(ordering) != null) 'ordering': _cleanStr(ordering),
      },
    );
    return _asCollection(response.data);
  }

  // Métodos de escrita em Glosa removidos (Feature 019 / RN-019-07):
  // `getGlosa`, `updateGlosa`, `getGlosaHistorico`, `acaoEmLoteGlosas` e
  // `getGlosasResumo` chamavam endpoints removidos do backend (GlosaViewSet
  // é ReadOnly — INV-01). A consulta por item vive em
  // `getItensMaisGlosados`/`getContasPorItemGlosado` e o contrato de 5 campos
  // em `getMateriaisGlosas`.

  Future<Map<String, dynamic>> getMotivosGlosa({
    String? cursor,
    int pageSize = 200,
    String? categoria,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/glosas/motivos/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(categoria) != null) 'categoria': _cleanStr(categoria),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  // ---------------------------------------------------------------------------
  // 7b. Glosas — Conferência de Itens Mais Glosados & Controle Passivo (Feature 019)
  //     Somente consulta: o backend é ReadOnly (INV-01 do opme-xml-refactor-2026).
  // ---------------------------------------------------------------------------

  /// `GET /api/v1/glosas/itens-mais-glosados/` — agregação por `codigo_item`
  /// (refactor-2026 §2.3). `competencia` é obrigatória (`MM/AAAA`).
  /// Resposta paginada (PageNumber) com bloco `totais` GLOBAL.
  Future<Map<String, dynamic>> getItensMaisGlosados({
    required String competencia,
    Object? unidadeId,
    String? tipoItem,
    int pageSize = 50,
    int page = 1,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/glosas/itens-mais-glosados/',
      queryParameters: <String, dynamic>{
        'competencia': competencia,
        'page_size': pageSize,
        'page': page,
        if (_cleanId(unidadeId) != null) 'unidade_id': _cleanId(unidadeId),
        if (_cleanStr(tipoItem) != null) 'tipo_item': _cleanStr(tipoItem),
      },
    );
    return _asMap(response.data);
  }

  /// `GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/` — drawer de
  /// contas vinculadas (refactor-2026 §2.3). Resposta paginada com `totais`.
  Future<Map<String, dynamic>> getContasPorItemGlosado({
    required String codigoItem,
    required String competencia,
    Object? unidadeId,
    int pageSize = 50,
    int page = 1,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/glosas/itens-mais-glosados/$codigoItem/contas/',
      queryParameters: <String, dynamic>{
        'competencia': competencia,
        'page_size': pageSize,
        'page': page,
        if (_cleanId(unidadeId) != null) 'unidade_id': _cleanId(unidadeId),
      },
    );
    return _asMap(response.data);
  }

  /// `GET /api/v1/glosas/materiais/` — contrato estrito de 5 campos + totais
  /// (controle-passivo INV-01/INV-06). Resposta: `{totais, count, items}`.
  Future<Map<String, dynamic>> getMateriaisGlosas({
    Object? unidadeId,
    String? q,
    String? codigoGlosa,
    String? statusGlosa,
    String? contaId,
    String? dataInicio,
    String? dataFim,
    int pageSize = 200,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/glosas/materiais/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanStr(q) != null) 'q': _cleanStr(q),
        if (_cleanStr(codigoGlosa) != null) 'codigo_glosa': _cleanStr(codigoGlosa),
        if (_cleanStr(statusGlosa) != null) 'status_glosa': _cleanStr(statusGlosa),
        if (_cleanStr(contaId) != null) 'conta': _cleanStr(contaId),
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
      },
    );
    return _asMap(response.data);
  }

  /// `GET /api/v1/glosas/materiais/exportar/?formato=xlsx|csv` — 5 colunas +
  /// linha TOTAL (controle-passivo AC-04). Retorna a `Response` crua para o
  /// chamador extrair bytes e nome do arquivo (`Content-Disposition`).
  Future<Response<dynamic>> exportarMateriaisGlosas({
    required String formato,
    Object? unidadeId,
    String? q,
    String? codigoGlosa,
    String? statusGlosa,
    String? contaId,
    String? dataInicio,
    String? dataFim,
  }) async {
    return _dio.get<dynamic>(
      '/api/v1/glosas/materiais/exportar/',
      queryParameters: <String, dynamic>{
        'formato': formato,
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
        if (_cleanStr(q) != null) 'q': _cleanStr(q),
        if (_cleanStr(codigoGlosa) != null) 'codigo_glosa': _cleanStr(codigoGlosa),
        if (_cleanStr(statusGlosa) != null) 'status_glosa': _cleanStr(statusGlosa),
        if (_cleanStr(contaId) != null) 'conta': _cleanStr(contaId),
        if (_cleanStr(dataInicio) != null) 'data_inicio': _cleanStr(dataInicio),
        if (_cleanStr(dataFim) != null) 'data_fim': _cleanStr(dataFim),
      },
      options: Options(responseType: ResponseType.bytes),
    );
  }

  // ---------------------------------------------------------------------------
  // 8. Classificação OPME & Catálogo
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getRevisoesPendentes({
    String? cursor,
    int pageSize = 50,
    String? tipoSugerido,
    String? classificacaoOrigem,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/catalogo/revisao/pendentes/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipoSugerido) != null)
          'tipo_sugerido': _cleanStr(tipoSugerido),
        if (_cleanStr(classificacaoOrigem) != null)
          'classificacao_origem': _cleanStr(classificacaoOrigem),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getRevisoes({
    String? cursor,
    int pageSize = 50,
    String? status,
    String? tipoSugerido,
    String? classificacaoOrigem,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/catalogo/revisao/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(status) != null) 'status': _cleanStr(status),
        if (_cleanStr(tipoSugerido) != null)
          'tipo_sugerido': _cleanStr(tipoSugerido),
        if (_cleanStr(classificacaoOrigem) != null)
          'classificacao_origem': _cleanStr(classificacaoOrigem),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getRevisaoEstatisticas() async {
    final response =
        await _dio.get<dynamic>('/api/v1/catalogo/revisao/estatisticas/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> aprovarRevisao(
    String id, {
    required String tipoConfirmado,
    String observacao = '',
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/catalogo/revisao/$id/aprovar/',
      data: <String, dynamic>{
        'tipo_confirmado': tipoConfirmado,
        if (observacao.trim().isNotEmpty) 'observacao': observacao.trim(),
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> rejeitarRevisao(
    String id, {
    String observacao = '',
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/catalogo/revisao/$id/rejeitar/',
      data: <String, dynamic>{
        if (observacao.trim().isNotEmpty) 'observacao': observacao.trim(),
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getCatalogoOpme({
    String? cursor,
    int pageSize = 50,
    String? tipo,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/catalogo/opme/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipo) != null) 'tipo': _cleanStr(tipo),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createCatalogoOpme(
    Map<String, dynamic> data,
  ) async {
    final response =
        await _dio.post<dynamic>('/api/v1/catalogo/opme/', data: data);
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateCatalogoOpme(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response =
        await _dio.patch<dynamic>('/api/v1/catalogo/opme/$id/', data: data);
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> recarregarCacheCatalogo() async {
    final response =
        await _dio.post<dynamic>('/api/v1/catalogo/opme/recarregar_cache/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getRegrasClassificacao({
    String? cursor,
    int pageSize = 100,
    String? tipoRegra,
    String? tipoResultado,
    bool? ativo,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/catalogo/regras/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipoRegra) != null) 'tipo_regra': _cleanStr(tipoRegra),
        if (_cleanStr(tipoResultado) != null)
          'tipo_resultado': _cleanStr(tipoResultado),
        if (ativo != null) 'ativo': ativo,
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createRegraClassificacao(
    Map<String, dynamic> data,
  ) async {
    final response =
        await _dio.post<dynamic>('/api/v1/catalogo/regras/', data: data);
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateRegraClassificacao(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response =
        await _dio.patch<dynamic>('/api/v1/catalogo/regras/$id/', data: data);
    return _asMap(response.data);
  }

  Future<void> deleteRegraClassificacao(String id) async {
    await _dio.delete<dynamic>('/api/v1/catalogo/regras/$id/');
  }

  Future<Map<String, dynamic>> getClassificacoesAprendidas({
    String? cursor,
    int pageSize = 50,
    String? tipoItem,
    String? search,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/catalogo/aprendidas/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipoItem) != null) 'tipo_item': _cleanStr(tipoItem),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return _asCollection(response.data);
  }

  // ---------------------------------------------------------------------------
  // 9. Pagamentos & Previsões de Pagamento
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getRecebimentos({
    String? cursor,
    int pageSize = 50,
    String? contaId,
    Object? unidadeId,
    Object? convenioId,
    String? search,
    String? ordering,
    int? ano,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/recebimentos/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(contaId) != null) 'conta': _cleanStr(contaId),
        if (_cleanId(unidadeId) != null) 'conta__unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null)
          'conta__convenio': _cleanId(convenioId),
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
        if (_cleanStr(ordering) != null) 'ordering': _cleanStr(ordering),
        if (ano != null) 'conta__competencia': '${ano.toString().padLeft(4, '0')}',
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createRecebimento(
    Map<String, dynamic> data,
  ) async {
    final response =
        await _dio.post<dynamic>('/api/v1/recebimentos/', data: data);
    return _asMap(response.data);
  }

  Future<void> deleteRecebimento(String id) async {
    await _dio.delete<dynamic>('/api/v1/recebimentos/$id/');
  }

  Future<Map<String, dynamic>> getRecebimentosResumo({Object? unidadeId, int? ano}) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/recebimentos/resumo/',
      queryParameters: <String, dynamic>{
        if (_cleanId(unidadeId) != null) 'conta__unidade': _cleanId(unidadeId),
        if (ano != null) 'ano': ano,
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getMatrizCompetencias({
    String? cursor,
    int pageSize = 50,
    Object? unidadeId,
    Object? convenioId,
    int? ano,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/recebimentos/matriz-competencias/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanId(unidadeId) != null) 'conta__unidade': _cleanId(unidadeId),
        if (_cleanId(convenioId) != null)
          'conta__convenio': _cleanId(convenioId),
        if (ano != null) 'ano': ano,
      },
    );
    return _asCollection(response.data);
  }

  // Métodos de PrevisaoPagamento removidos (Feature 019 / RN-019-07): os models
  // foram dropados em `pagamentos/0004_drop_velocity_previsao` e o app só
  // consulta `RecebimentoConvenio` (INV-02 do opme-xml-refactor-2026).

  // ---------------------------------------------------------------------------
  // 10. Relatórios, Filtros Salvos & Mídia Protegida
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> createRelatorio({
    required String tipo,
    required String formato,
    required Map<String, dynamic> filtros,
    required Object unidadeId,
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/relatorios/relatorios/',
      data: <String, dynamic>{
        'tipo': tipo,
        'formato': formato,
        'filtros': filtros,
        'unidade': _cleanId(unidadeId),
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getRelatorios({
    String? cursor,
    int? page,
    int pageSize = 50,
    String? tipo,
    String? formato,
    String? status,
    Object? unidadeId,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/relatorios/relatorios/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(tipo) != null) 'tipo': _cleanStr(tipo),
        if (_cleanStr(formato) != null) 'formato': _cleanStr(formato),
        if (_cleanStr(status) != null) 'status': _cleanStr(status),
        if (_cleanId(unidadeId) != null) 'unidade': _cleanId(unidadeId),
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> getRelatorio(String id) async {
    final response =
        await _dio.get<dynamic>('/api/v1/relatorios/relatorios/$id/');
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> getRelatorioPreview(String id) async {
    final response =
        await _dio.get<dynamic>('/api/v1/relatorios/relatorios/$id/preview/');
    return _asMap(response.data);
  }

  Future<Response<List<int>>> downloadRelatorio(String id) async {
    return _dio.get<List<int>>(
      '/api/v1/relatorios/relatorios/$id/download/',
      options: Options(responseType: ResponseType.bytes),
    );
  }

  Future<Map<String, dynamic>> getFiltrosSalvos({
    String? cursor,
    int? page,
    int pageSize = 50,
    String? endpoint,
    bool? compartilhado,
  }) async {
    final response = await _dio.get<dynamic>(
      '/api/v1/relatorios/filtros/',
      queryParameters: <String, dynamic>{
        'page_size': pageSize,
        if (_cleanStr(cursor) != null) 'cursor': _cleanStr(cursor),
        if (_cleanStr(endpoint) != null) 'endpoint': _cleanStr(endpoint),
        if (compartilhado != null) 'compartilhado': compartilhado,
      },
    );
    return _asCollection(response.data);
  }

  Future<Map<String, dynamic>> createFiltroSalvo({
    required String nome,
    required String endpoint,
    required Map<String, dynamic> parametros,
    String? descricao,
    bool compartilhado = false,
  }) async {
    final response = await _dio.post<dynamic>(
      '/api/v1/relatorios/filtros/',
      data: <String, dynamic>{
        'nome': nome,
        'endpoint': endpoint,
        'parametros': parametros,
        if (descricao != null) 'descricao': descricao,
        'compartilhado': compartilhado,
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> updateFiltroSalvo(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _dio.patch<dynamic>(
      '/api/v1/relatorios/filtros/$id/',
      data: data,
    );
    return _asMap(response.data);
  }

  Future<void> deleteFiltroSalvo(String id) async {
    await _dio.delete<dynamic>('/api/v1/relatorios/filtros/$id/');
  }

  /// Download autenticado de mídia protegida via `/api/v1/media/<path>` (`X-Accel-Redirect`).
  Future<Response<List<int>>> downloadProtectedMedia(String pathOrUrl) async {
    var cleanPath = pathOrUrl.trim();
    final mediaIdx = cleanPath.indexOf('/media/');
    if (mediaIdx >= 0) {
      cleanPath = cleanPath.substring(mediaIdx + '/media/'.length);
    } else if (cleanPath.startsWith('/')) {
      cleanPath = cleanPath.substring(1);
    }
    return _dio.get<List<int>>(
      '/api/v1/media/$cleanPath',
      options: Options(responseType: ResponseType.bytes),
    );
  }

  /// Listagem ultraleve e paginada da Tabela SERVIR (Código, Descrição, OPME, Valor).
  Future<Map<String, dynamic>> getTabelaServir({
    int page = 1,
    int pageSize = 50,
    bool? opme,
    String? search,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/api/v1/catalogo/opme/tabela-servir/',
      queryParameters: <String, dynamic>{
        'page': page,
        'page_size': pageSize,
        if (opme != null) 'opme': opme ? 'true' : 'false',
        if (_cleanStr(search) != null) 'search': _cleanStr(search),
      },
    );
    return res.data ?? const <String, dynamic>{};
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final overrideUrl = ref.watch(apiBaseUrlOverrideProvider);
  final resolvedUrl = ApiClient.resolveDefaultBaseUrl(overrideUrl);
  return ApiClient(
    resolvedUrl,
    onSessionExpired: () {
      ref.read(sessionExpiredSignalProvider.notifier).state++;
    },
  );
});
