import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/features/glosas/presentation/screens/glosas_conferencia_screen.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';

/// Feature 019 — Testes da tela "Conferência de Itens Mais Glosados — SERVIR".
///
/// Estratégia: `Dio` com `HttpClientAdapter` falso (zero rede) respondendo os
/// contratos reais dos endpoints `/glosas/itens-mais-glosados*` e `/glosas/materiais*`.
/// Cobre AC-019-01 (KPIs de `totais`), AC-019-02 (drawer de contas) e a aba
/// Materiais com contrato de 5 campos (RN-019-04), além de estados vazio/erro.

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

class _AdapterQueLanca implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException(requestOptions: options, error: 'sem rede');
  }
}

ApiClient _apiCom(Object? adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'http://teste.local'));
  dio.httpClientAdapter = adapter is List
      ? _AdapterFake(adapter.cast<MapEntry<String, Object?>>())
      : adapter as HttpClientAdapter;
  return ApiClient('http://teste.local', customDio: dio);
}

const _respostaItens = <String, dynamic>{
  'count': 2,
  'next': null,
  'previous': null,
  'results': [
    {
      'item__codigo_item': '40301002',
      'item__descricao': 'STENT FARMACOLOGICO ANONIMIZADO',
      'item__tipo_item': 'opme',
      'item__registro_anvisa': '80000010001',
      'qtd_ocorrencias': 47,
      'valor_glosado_total': '1200.00',
      'valor_recuperado_total': '0.00',
      'glosa_liquida_total': '1200.00',
      'contas_relacionadas_count': 12,
    },
    {
      'item__codigo_item': '0000123456',
      'item__descricao': 'CATETER CENTRAL ANONIMIZADO',
      'item__tipo_item': 'material_comum',
      'item__registro_anvisa': null,
      'qtd_ocorrencias': 5,
      'valor_glosado_total': '300.00',
      'valor_recuperado_total': '100.00',
      'glosa_liquida_total': '200.00',
      'contas_relacionadas_count': 3,
    },
  ],
  'totais': {
    'total_itens_unicos': 2,
    'total_ocorrencias': 52,
    'valor_glosado_total': '1500.00',
    'valor_recuperado_total': '100.00',
    'glosa_liquida_total': '1400.00',
  },
};

const _respostaContas = <String, dynamic>{
  'count': 2,
  'next': null,
  'previous': null,
  'results': [
    {
      'conta_id': 'uuid-1',
      'conta__numero_conta': '2026001234',
      'conta__numero_guia': '556677',
      'conta__paciente_ref': 'hash_paciente_1',
      'conta__unidade__nome': 'Hospital Santa Thereza (AC)',
      'conta__convenio__nome': 'SERVIR',
      'conta__competencia': '01/2026',
      'qtd_ocorrencias': 3,
      'valor_glosado_total': '800.00',
      'valor_recuperado_total': '0.00',
      'glosa_liquida_total': '800.00',
    },
    {
      'conta_id': 'uuid-2',
      'conta__numero_conta': '2026001256',
      'conta__numero_guia': '556689',
      'conta__paciente_ref': 'hash_paciente_2',
      'conta__unidade__nome': 'Hospital Santa Thereza (AC)',
      'conta__convenio__nome': 'SERVIR',
      'conta__competencia': '01/2026',
      'qtd_ocorrencias': 2,
      'valor_glosado_total': '400.00',
      'valor_recuperado_total': '0.00',
      'glosa_liquida_total': '400.00',
    },
  ],
  'totais': {
    'total_contas': 2,
    'valor_glosado_total': '1200.00',
    'valor_recuperado_total': '0.00',
  },
};

const _respostaMateriais = <String, dynamic>{
  'totais': {
    'valor': '5000.00',
    'valor_glosa': '800.00',
    'valor_liquido': '4200.00',
  },
  'count': 1,
  'items': [
    {
      'codigo_item': '40301002',
      'nome_item': 'STENT FARMACOLOGICO ANONIMIZADO',
      'valor': '5000.00',
      'codigo_glosa': '1705',
      'valor_glosa': '800.00',
    },
  ],
};

Widget _envolver(ApiClient api) {
  return ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      theme: lightTheme,
      darkTheme: darkTheme,
      home: const Scaffold(body: GlosasConferenciaScreen()),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('GlosasConferenciaScreen — KPIs e tabela (AC-019-01)', () {
    testWidgets('renderiza KPIs globais do bloco totais e a tabela agregada', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(const [
        MapEntry('/itens-mais-glosados', _respostaItens),
        MapEntry('/materiais', _respostaMateriais),
      ]);

      await tester.pumpWidget(_envolver(api));
      await tester.pumpAndSettle();

      // KPIs vindos de `totais` (RN-019-02)
      final kpiItensUnicos = find.ancestor(
        of: find.text('Itens Únicos'),
        matching: find.byType(AnimatedKpiCard),
      );
      expect(kpiItensUnicos, findsOneWidget);
      expect(
        find.descendant(of: kpiItensUnicos, matching: find.text('2')),
        findsOneWidget,
      );
      expect(find.text('52'), findsOneWidget);
      // KPIs usam formatação compacta (CurrencyFormatter.formatCompact)
      expect(find.text('R\$ 1,5 mil'), findsOneWidget);
      expect(find.text('R\$ 1,4 mil'), findsOneWidget);

      // Tabela agregada (RN-019-03)
      expect(find.text('40301002'), findsOneWidget);
      expect(find.text('STENT FARMACOLOGICO ANONIMIZADO'), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      expect(find.text('R\$ 1.200,00'), findsOneWidget);
      expect(find.text('OPME'), findsOneWidget);
    });

    testWidgets('filtra itens pela busca client-side', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(const [
        MapEntry('/itens-mais-glosados', _respostaItens),
        MapEntry('/materiais', _respostaMateriais),
      ]);

      await tester.pumpWidget(_envolver(api));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'cateter',
      );
      await tester.pumpAndSettle();

      expect(find.text('0000123456'), findsOneWidget);
      expect(find.text('40301002'), findsNothing);
    });
  });

  group('GlosasConferenciaScreen — drawer de contas vinculadas (AC-019-02)', () {
    testWidgets('acao ▸ abre drawer com contas e totais do item', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(const [
        MapEntry('/materiais', _respostaMateriais),
        MapEntry('/contas', _respostaContas),
        MapEntry('/itens-mais-glosados', _respostaItens),
      ]);

      await tester.pumpWidget(_envolver(api));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_right).first);
      await tester.pumpAndSettle();

      expect(find.text('Contas onde 40301002 foi glosado'), findsOneWidget);
      expect(find.text('Conta 2026001234 · Guia 556677'), findsOneWidget);
      expect(find.text('Conta 2026001256 · Guia 556689'), findsOneWidget);
      expect(find.text('R\$ 1.200,00'), findsWidgets);
    });
  });

  group('GlosasConferenciaScreen — aba Materiais (RN-019-04)', () {
    testWidgets('exibe contrato de 5 colunas e totais', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(const [
        MapEntry('/itens-mais-glosados', _respostaItens),
        MapEntry('/materiais', _respostaMateriais),
      ]);

      await tester.pumpWidget(_envolver(api));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Materiais & Glosas'));
      await tester.pumpAndSettle();

      // Contrato estrito de 5 colunas (INV-01 controle-passivo)
      final tabelaMateriais = find.byType(DataTable);
      expect(tabelaMateriais, findsOneWidget);
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('Código do Item')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('Nome do Item')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('Valor')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('Código da Glosa')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('Valor Glosa')),
        findsOneWidget,
      );
      expect(find.text('STENT FARMACOLOGICO ANONIMIZADO'), findsOneWidget);
      expect(find.text('1705'), findsOneWidget);

      // Totais (valor, valor_glosa, valor_liquido)
      expect(find.text('Valor Líquido'), findsOneWidget);
      expect(find.text('R\$ 4.200,00'), findsOneWidget);
      // R$ 800,00 aparece na linha da tabela e no resumo de totais
      expect(
        find.descendant(of: tabelaMateriais, matching: find.text('R\$ 800,00')),
        findsOneWidget,
      );
      expect(find.text('R\$ 800,00'), findsNWidgets(2));

      // Exportação (RN-019-05)
      expect(find.text('Exportar XLSX'), findsOneWidget);
      expect(find.text('Exportar CSV'), findsOneWidget);
    });
  });

  group('GlosasConferenciaScreen — estados (RN-019-10)', () {
    testWidgets('competência sem dados mostra estado vazio com direção', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(const [
        MapEntry('/itens-mais-glosados', <String, dynamic>{
          'count': 0,
          'next': null,
          'previous': null,
          'results': [],
          'totais': {
            'total_itens_unicos': 0,
            'total_ocorrencias': 0,
            'valor_glosado_total': '0.00',
            'valor_recuperado_total': '0.00',
            'glosa_liquida_total': '0.00',
          },
        }),
        MapEntry('/materiais', _respostaMateriais),
      ]);

      await tester.pumpWidget(_envolver(api));
      await tester.pumpAndSettle();

      expect(find.textContaining('Nenhuma glosa encontrada'), findsOneWidget);
      expect(find.text('Ir para Importações'), findsOneWidget);
    });

    testWidgets('falha de rede mostra erro com retry', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _apiCom(_AdapterQueLanca());

      await tester.pumpWidget(_envolver(api));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Tentar novamente'), findsOneWidget);
    });
  });
}
