import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  final Dio _dio;
  final String baseUrl;

  ApiClient(this.baseUrl) : _dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 60),
    headers: {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    },
  )) {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString('access_token');
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        return handler.next(options);
      },
      onError: (error, handler) async {
        if (error.response?.statusCode == 401) {
          // Token expirado, tentar refresh
          final prefs = await SharedPreferences.getInstance();
          final refreshToken = prefs.getString('refresh_token');
          
          if (refreshToken != null) {
            try {
              final response = await Dio().post(
                '$baseUrl/api/v1/auth/refresh/',
                data: {'refresh': refreshToken},
              );
              
              final newAccess = response.data['access'];
              final newRefresh = response.data['refresh'];
              
              await prefs.setString('access_token', newAccess);
              await prefs.setString('refresh_token', newRefresh);
              
              // Retry original request
              final options = error.requestOptions;
              options.headers['Authorization'] = 'Bearer $newAccess';
              final retryResponse = await _dio.fetch(options);
              return handler.resolve(retryResponse);
            } catch (e) {
              // Refresh falhou, limpar tokens
              await prefs.remove('access_token');
              await prefs.remove('refresh_token');
            }
          }
        }
        return handler.next(error);
      },
    ));
  }

  Dio get dio => _dio;

  // Auth
  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post('/api/v1/auth/login/', data: {
      'email': email,
      'password': password,
    });
    return response.data;
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
  }

  // Importações
  Future<Map<String, dynamic>> uploadArquivo({
    required String filePath,
    required String unidadeId,
    String? convenioId,
    bool force = false,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'unidade_id': unidadeId,
      if (convenioId != null) 'convenio_id': convenioId,
      'force': force,
    });
    
    final response = await _dio.post('/api/v1/importacoes/upload/', data: formData);
    return response.data;
  }

  Future<Map<String, dynamic>> getImportacoes({
    int page = 1,
    int pageSize = 50,
    String? unidadeId,
    String? status,
    String? search,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
      if (unidadeId != null) 'unidade': unidadeId,
      if (status != null) 'status': status,
      if (search != null) 'search': search,
    };
    
    final response = await _dio.get('/api/v1/importacoes/', queryParameters: queryParams);
    return response.data;
  }

  Future<Map<String, dynamic>> getImportacao(String id) async {
    final response = await _dio.get('/api/v1/importacoes/$id/');
    return response.data;
  }

  Future<Map<String, dynamic>> getImportacaoErros(String id, {int page = 1}) async {
    final response = await _dio.get('/api/v1/importacoes/$id/erros/', queryParameters: {'page': page});
    return response.data;
  }

  Future<Map<String, dynamic>> getImportacaoConferencia(String id) async {
    final response = await _dio.get('/api/v1/importacoes/$id/conferencia/');
    return response.data;
  }

  // Contas
  Future<Map<String, dynamic>> getContas({
    int page = 1,
    int pageSize = 50,
    String? unidadeId,
    String? convenioId,
    String? status,
    String? search,
    String? dataInicio,
    String? dataFim,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
      if (unidadeId != null) 'unidade': unidadeId,
      if (convenioId != null) 'convenio': convenioId,
      if (status != null) 'status_conta': status,
      if (search != null) 'search': search,
      if (dataInicio != null) 'data_inicio': dataInicio,
      if (dataFim != null) 'data_fim': dataFim,
    };
    
    final response = await _dio.get('/api/v1/contas/', queryParameters: queryParams);
    return response.data;
  }

  Future<Map<String, dynamic>> getConta(String id) async {
    final response = await _dio.get('/api/v1/contas/$id/');
    return response.data;
  }

  // Itens/Busca
  Future<Map<String, dynamic>> buscarItens({
    required String q,
    String? tipo,
    String? unidadeId,
    String? convenioId,
    String? dataInicio,
    String? dataFim,
    String? statusGlosa,
    int page = 1,
    int pageSize = 50,
  }) async {
    final queryParams = <String, dynamic>{
      'q': q,
      'page': page,
      'page_size': pageSize,
      if (tipo != null) 'tipo': tipo,
      if (unidadeId != null) 'unidade': unidadeId,
      if (convenioId != null) 'convenio': convenioId,
      if (dataInicio != null) 'data_inicio': dataInicio,
      if (dataFim != null) 'data_fim': dataFim,
      if (statusGlosa != null) 'status_glosa': statusGlosa,
    };
    
    final response = await _dio.get('/api/v1/busca/itens/', queryParameters: queryParams);
    return response.data;
  }

  // Glosas
  Future<Map<String, dynamic>> getGlosas({
    int page = 1,
    int pageSize = 50,
    String? unidadeId,
    String? convenioId,
    String? status,
    String? motivoId,
    String? tipoItem,
    String? search,
    String? dataInicio,
    String? dataFim,
    String? valorMin,
    String? valorMax,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
      if (unidadeId != null) 'unidade': unidadeId,
      if (convenioId != null) 'convenio': convenioId,
      if (status != null) 'status': status,
      if (motivoId != null) 'motivo': motivoId,
      if (tipoItem != null) 'tipo_item': tipoItem,
      if (search != null) 'search': search,
      if (dataInicio != null) 'data_inicio': dataInicio,
      if (dataFim != null) 'data_fim': dataFim,
      if (valorMin != null) 'valor_min': valorMin,
      if (valorMax != null) 'valor_max': valorMax,
    };
    
    final response = await _dio.get('/api/v1/glosas/', queryParameters: queryParams);
    return response.data;
  }

  Future<Map<String, dynamic>> updateGlosa(String id, Map<String, dynamic> data) async {
    final response = await _dio.patch('/api/v1/glosas/$id/', data: data);
    return response.data;
  }

  Future<Map<String, dynamic>> acaoEmLoteGlosas(List<String> ids, String status, {String? justificativa}) async {
    final response = await _dio.post('/api/v1/glosas/acao-em-lote/', data: {
      'ids': ids,
      'status': status,
      if (justificativa != null) 'justificativa': justificativa,
    });
    return response.data;
  }

  // Unidades
  Future<Map<String, dynamic>> getUnidades() async {
    final response = await _dio.get('/api/v1/unidades/unidades/');
    return response.data;
  }

  Future<Map<String, dynamic>> getConvenios() async {
    final response = await _dio.get('/api/v1/unidades/convenios/');
    return response.data;
  }

  // Dashboard
  Future<Map<String, dynamic>> getDashboardResumo() async {
    final response = await _dio.get('/api/v1/dashboard/resumo/');
    return response.data;
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient('http://localhost:8000');
});