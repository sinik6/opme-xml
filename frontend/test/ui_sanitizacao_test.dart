import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/features/contas/presentation/screens/conta_detalhe_screen.dart';

/// Task R1 — Sanitização de identidade: o detalhe de Conta Médica não deve
/// exibir aba/sessão de Glosas.
///
/// Estratégia: `Dio` com `HttpClientAdapter` falso (zero rede) respondendo os
/// contratos reais de `getConta`, `getContaResumo`, `getItensConta` e
/// `getGlosas` (este último presente DE PROPÓSITO para provar que o dado de
/// glosa não vira sessão visual na conta).

class _AdapterFake implements HttpClientAdapter {
  final List<MapEntry<String, Object?>> rotas;

  _AdapterFake(this.rotas);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    for (final rota in rotas) {
      if (url.contains(rota.key)) {
        return ResponseBody.fromString(
          jsonEncode(rota.value),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
    }
    return ResponseBody.fromString(
      jsonEncode({'detail': 'não encontrado'}),
      404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

const _respostaConta = <String, dynamic>{
  'id': 'conta-uuid-1',
  'numero_conta': '2026001234',
  'numero_guia': '556677',
  'status_conta': 'em_analise',
  'status_display': 'Em Análise',
  'unidade_nome': 'Hospital Santa Thereza',
  'convenio_nome': 'SERVIR',
  'valor_apresentado': '1500.00',
  'valor_glosado': '0.00',
  'valor_recuperado': '0.00',
  'valor_pago': '0.00',
  'total_itens': 0,
  'competencia': '01/2026',
};

const _respostaResumo = <String, dynamic>{
  'total_itens': 0,
  'total_glosas': 0,
  'valor_apresentado': '1500.00',
  'valor_glosado': '0.00',
  'valor_recuperado': '0.00',
  'valor_pago': '0.00',
  'composicao': <dynamic>[],
};

const _respostaItens = <String, dynamic>{
  'count': 0,
  'next': null,
  'previous': null,
  'results': <dynamic>[],
};

const _respostaGlosas = <String, dynamic>{
  'count': 0,
  'next': null,
  'previous': null,
  'results': <dynamic>[],
};

ApiClient _apiCom(List<MapEntry<String, Object?>> rotas) {
  final dio = Dio(BaseOptions(baseUrl: 'http://teste.local'));
  dio.httpClientAdapter = _AdapterFake(rotas);
  return ApiClient('http://teste.local', customDio: dio);
}

void main() {
  testWidgets('conta_detalhe não exibe aba/sessão de Glosas', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _apiCom(<MapEntry<String, Object?>>[
      const MapEntry('/api/v1/contas/contas/conta-uuid-1/resumo/', _respostaResumo),
      const MapEntry('/contas/conta-uuid-1/resumo/', _respostaResumo),
      const MapEntry('/contas/itens/', _respostaItens),
      const MapEntry('/glosas/', _respostaGlosas),
      const MapEntry('/contas/conta-uuid-1/', _respostaConta),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: lightTheme,
          home: const Scaffold(
            body: ContaDetalheScreen(contaId: 'conta-uuid-1'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // A conta renderizou (sanity) e não há qualquer sessão de Glosas.
    expect(find.textContaining('Conta'), findsWidgets);
    expect(find.textContaining('Glosas'), findsNothing);
    expect(find.textContaining('glosas'), findsNothing);
  });
}
