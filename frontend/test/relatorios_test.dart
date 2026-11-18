import 'package:flutter_test/flutter_test.dart';
import 'package:opme_frontend/features/relatorios/domain/entities/relatorio_exportacao.dart';

void main() {
  group('RelatorioExportacao (PDF, XLSX e CSV)', () {
    test('fromJson cria entidade válida para PDF, XLSX e CSV', () {
      for (final fmt in ['pdf', 'xlsx', 'csv']) {
        final json = {
          'id': 'uuid-$fmt',
          'tipo': 'itens_glosados',
          'tipo_display': 'Itens Glosados',
          'formato': fmt,
          'formato_display': fmt.toUpperCase(),
          'filtros': {'apenas_com_glosa': true},
          'unidade': 1,
          'unidade_nome': 'Palmas Medical',
          'arquivo': '/media/relatorios/rel.$fmt',
          'status': 'concluido',
          'erro_mensagem': null,
          'total_registros': 42,
          'solicitado_por': 1,
          'solicitado_por_nome': 'Analista',
          'criado_em': '2026-11-18T10:00:00.000Z',
          'concluido_em': '2026-11-18T10:01:00.000Z',
        };

        final relatorio = RelatorioExportacao.fromJson(json);
        expect(relatorio.id, 'uuid-$fmt');
        expect(relatorio.tipo, 'itens_glosados');
        expect(relatorio.formato, fmt);
        expect(relatorio.status, 'concluido');
        expect(relatorio.totalRegistros, 42);
        expect(relatorio.isConcluido, isTrue);
        expect(relatorio.isErro, isFalse);
        expect(relatorio.concluidoEm, isNotNull);
      }
    });

    test('fromJson trata campos opcionais nulos com segurança', () {
      final json = {
        'id': 'uuid-proc',
        'tipo': 'contas_medicas',
        'tipo_display': 'Contas Médicas',
        'formato': 'pdf',
        'formato_display': 'PDF',
        'filtros': <String, dynamic>{},
        'unidade': 1,
        'unidade_nome': null,
        'arquivo': null,
        'status': 'processando',
        'erro_mensagem': null,
        'total_registros': 0,
        'solicitado_por': 1,
        'solicitado_por_nome': null,
        'criado_em': '2026-11-18T10:00:00.000Z',
        'concluido_em': null,
      };

      final relatorio = RelatorioExportacao.fromJson(json);
      expect(relatorio.concluidoEm, isNull);
      expect(relatorio.arquivo, isNull);
      expect(relatorio.isProcessando, isTrue);
    });

    test('copyWith e toJson preservam integridade dos dados', () {
      final relatorio = RelatorioExportacao(
        id: '1',
        tipo: 'erros_importacao',
        tipoDisplay: 'Erros de Importação',
        formato: 'csv',
        formatoDisplay: 'CSV',
        filtros: const {'importacao': 'abc'},
        unidade: 2,
        unidadeNome: 'Santa Thereza',
        arquivo: null,
        status: 'pendente',
        erroMensagem: null,
        totalRegistros: 0,
        solicitadoPor: 1,
        solicitadoPorNome: 'Admin',
        criadoEm: DateTime.utc(2026, 11, 18, 12),
        concluidoEm: null,
      );

      final updated = relatorio.copyWith(status: 'concluido', totalRegistros: 15);
      expect(updated.status, 'concluido');
      expect(updated.totalRegistros, 15);
      expect(updated.formato, 'csv');

      final serialized = updated.toJson();
      expect(serialized['tipo'], 'erros_importacao');
      expect(serialized['formato'], 'csv');
      expect(serialized['total_registros'], 15);
    });
  });

  group('RelatorioPreview, FiltroSalvo & Enums (9 tipos e 3 formatos)', () {
    test('RelatorioPreview.fromJson converte lista e total_estimado', () {
      final preview = RelatorioPreview.fromJson({
        'preview': [
          {'codigo_item': '88888883', 'valor_glosado': '136000.00'},
        ],
        'total_estimado': 20,
      });

      expect(preview.preview.length, 1);
      expect(preview.totalEstimado, 20);
    });

    test('FiltroSalvo.fromJson parseia corretamente', () {
      final filtro = FiltroSalvo.fromJson({
        'id': 'f-1',
        'nome': 'OPME Glosado',
        'descricao': 'Apenas agregados',
        'endpoint': '/api/v1/relatorios/relatorios/',
        'parametros': {'tipo': 'itens_glosados'},
        'usuario': 1,
        'usuario_nome': 'Ana',
        'compartilhado': true,
        'criado_em': '2026-11-18T10:00:00.000Z',
        'atualizado_em': '2026-11-18T10:00:00.000Z',
      });
      expect(filtro.id, 'f-1');
      expect(filtro.compartilhado, isTrue);
    });

    test('RelatorioTipo cobre todos os 9 tipos e RelatorioFormato cobre pdf/xlsx/csv', () {
      expect(RelatorioTipo.values.length, 9);
      expect(RelatorioTipo.fromValue('itens_glosados'), RelatorioTipo.itensGlosados);
      expect(RelatorioTipo.fromValue('erros_importacao'), RelatorioTipo.errosImportacao);
      expect(
        RelatorioFormato.values.map((f) => f.value).toSet(),
        {'pdf', 'xlsx', 'csv'},
      );
    });
  });
}
