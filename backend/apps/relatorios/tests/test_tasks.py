import io
from datetime import date
from decimal import Decimal

import openpyxl
import pytest

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import (
    ContaMedica,
    ItemConta,
    Procedimento,
    StatusConta,
    TipoItem,
)
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.importacao.models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    StatusImportacao,
)
from apps.pagamentos.models import RecebimentoConvenio
from apps.relatorios import tasks as relatorio_tasks
from apps.relatorios.models import FormatoExportacao, RelatorioExportacao, TipoRelatorio
from apps.unidades.models import Convenio, Unidade


@pytest.fixture
def dados_relatorios(db):
    unidade = Unidade.objects.create(
        nome="Hospital Relatório",
        cnpj="66666666000166",
        codigo_sus="600001",
    )
    convenio = Convenio.objects.create(
        nome="Operadora Relatório",
        registro_ans="654321",
        tipo="operadora",
    )
    user = Usuario.objects.create_user(
        username="user_rel_task",
        email="user_rel_task@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    user.unidades.add(unidade)

    imp = ArquivoImportacao.objects.create(
        unidade=unidade,
        convenio=convenio,
        tipo_arquivo="xlsx",
        nome_original="origem_rel.xlsx",
        hash_sha256="f" * 64,
        tamanho_bytes=2048,
        status=StatusImportacao.CONCLUIDO_COM_ERROS,
        usuario=user,
    )
    LinhaImportacaoErro.objects.create(
        arquivo=imp,
        linha_numero=5,
        coluna="Valor Processado Item",
        campo_sistema="valor_total",
        motivo="Decimal inválido",
        valor_encontrado="XYZ",
    )

    conta = ContaMedica.objects.create(
        unidade=unidade,
        convenio=convenio,
        arquivo_importacao=imp,
        numero_conta="REL-001",
        numero_guia="GREL-001",
        paciente_ref="9" * 64,
        data_atendimento=date(2026, 7, 10),
        status_conta=StatusConta.COM_GLOSA,
        valor_apresentado=Decimal("5000.00"),
        valor_glosado=Decimal("1500.00"),
        valor_recuperado=Decimal("300.00"),
        valor_pago=Decimal("3500.00"),
    )
    proc = Procedimento.objects.create(
        conta=conta,
        codigo_tuss="30715016",
        descricao="ARTRODESE LOMBAR",
        data_realizacao=date(2026, 7, 10),
    )
    item_opme = ItemConta.objects.create(
        conta=conta,
        procedimento=proc,
        linha_origem=1,
        codigo_item="88888883",
        descricao="OPME CAGE",
        descricao_normalizada="OPME CAGE",
        tipo_item=TipoItem.AGREGADO_MAT_MED_OPME,
        quantidade=Decimal("1.000"),
        valor_unitario=Decimal("1500.00"),
        valor_total=Decimal("1500.00"),
        valor_liberado=Decimal("0.00"),
        valor_glosado=Decimal("1500.00"),
        valor_recuperado=Decimal("300.00"),
        motivo_glosa="2003",
        justificativa="Justificativa técnica",
    )
    ItemConta.objects.create(
        conta=conta,
        linha_origem=2,
        codigo_item="99990099",
        descricao="ITEM A CLASSIFICAR",
        descricao_normalizada="ITEM A CLASSIFICAR",
        tipo_item=TipoItem.OUTRO,
        classificacao_score=20,
        valor_total=Decimal("100.00"),
    )
    motivo = MotivoGlosa.objects.create(codigo="2003", descricao="Material não coberto")
    Glosa.objects.create(
        item=item_opme,
        conta=conta,
        data_glosa=date(2026, 7, 12),
        motivo=motivo,
        codigo_motivo="2003",
        descricao_motivo="Material não coberto",
        valor_glosado=Decimal("1500.00"),
        valor_recuperado=Decimal("300.00"),
        status=StatusGlosa.RECUPERADA_PARCIAL,
    )
    RecebimentoConvenio.objects.create(
        conta=conta,
        data_recebimento=date(2026, 7, 25),
        valor_recebido=Decimal("3500.00"),
        referencia_lote="LOTE-REL-01",
    )
    return {"unidade": unidade, "convenio": convenio, "user": user}


def _run_export_task(relatorio_id: str):
    task_fn = getattr(relatorio_tasks, "gerar_relatorio_exportacao", relatorio_tasks.gerar_pdf_relatorio)
    return task_fn(relatorio_id)


@pytest.mark.django_db
class TestRelatorioExportacaoTasks:
    """AC-06: Task gera PDF, XLSX e CSV reais e suporta order_by padrão seguro nos 9 tipos."""

    @pytest.mark.parametrize("tipo", [choice for choice, _ in TipoRelatorio.choices])
    def test_todos_9_tipos_executam_em_pdf_sem_field_error_order_by(
        self, dados_relatorios, tipo
    ):
        rel = RelatorioExportacao.objects.create(
            tipo=tipo,
            formato=FormatoExportacao.PDF,
            filtros={},
            unidade=dados_relatorios["unidade"],
            solicitado_por=dados_relatorios["user"],
        )
        _run_export_task(str(rel.id))
        rel.refresh_from_db()

        assert rel.status == "concluido", f"Falha em {tipo}: {rel.erro_mensagem}"
        assert rel.arquivo.name.endswith(".pdf")
        pdf_bytes = rel.arquivo.read()
        assert pdf_bytes.startswith(b"%PDF-1.")
        assert rel.total_registros >= 1

    def test_exportacao_xlsx_gera_planilha_openpyxl_valida(self, dados_relatorios):
        rel = RelatorioExportacao.objects.create(
            tipo=TipoRelatorio.CONTAS_MEDICAS,
            formato=FormatoExportacao.XLSX,
            filtros={},
            unidade=dados_relatorios["unidade"],
            solicitado_por=dados_relatorios["user"],
        )
        _run_export_task(str(rel.id))
        rel.refresh_from_db()

        assert rel.status == "concluido", rel.erro_mensagem
        assert rel.arquivo.name.endswith(".xlsx")
        wb = openpyxl.load_workbook(io.BytesIO(rel.arquivo.read()), read_only=True)
        ws = wb.active
        rows = list(ws.iter_rows(values_only=True))
        assert len(rows) >= 2  # cabeçalho + pelo menos 1 conta
        assert any("REL-001" in str(cell) for row in rows[1:] for cell in row if cell is not None)

    def test_exportacao_csv_gera_arquivo_utf8_bom_ponto_e_virgula(self, dados_relatorios):
        rel = RelatorioExportacao.objects.create(
            tipo=TipoRelatorio.ITENS_GLOSADOS,
            formato=FormatoExportacao.CSV,
            filtros={},
            unidade=dados_relatorios["unidade"],
            solicitado_por=dados_relatorios["user"],
        )
        _run_export_task(str(rel.id))
        rel.refresh_from_db()

        assert rel.status == "concluido", rel.erro_mensagem
        assert rel.arquivo.name.endswith(".csv")
        raw = rel.arquivo.read()
        text = raw.decode("utf-8-sig")
        assert ";" in text
        assert "88888883" in text

    def test_alias_retrocompativel_gerar_pdf_relatorio_mantido_e_limite_max_linhas(
        self, dados_relatorios, monkeypatch
    ):
        assert relatorio_tasks.MAX_LINHAS == 50_000
        monkeypatch.setattr(relatorio_tasks, "MAX_LINHAS", 0)

        rel = RelatorioExportacao.objects.create(
            tipo=TipoRelatorio.CONTAS_MEDICAS,
            formato=FormatoExportacao.PDF,
            filtros={},
            unidade=dados_relatorios["unidade"],
            solicitado_por=dados_relatorios["user"],
        )
        relatorio_tasks.gerar_pdf_relatorio(str(rel.id))
        rel.refresh_from_db()

        assert rel.status == "erro"
        assert "Limite" in rel.erro_mensagem or "excedido" in rel.erro_mensagem
