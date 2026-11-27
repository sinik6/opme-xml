from datetime import date, datetime
from decimal import Decimal
from unittest.mock import patch

import pytest
import weasyprint

from apps.relatorios.pdf_renderer import PDFRenderer

ALL_REPORT_TYPES = [
    "contas_medicas",
    "itens_glosados",
    "opme_procedimento",
    "glosa_motivo",
    "glosa_convenio_unidade",
    "recuperacao_glosa",
    "recebimentos",
    "itens_classificar",
    "erros_importacao",
]


def _sample_rows_by_tipo() -> dict[str, list[dict]]:
    return {
        "contas_medicas": [
            {
                "numero_conta": "12345",
                "numero_guia": "0012345",
                "paciente_ref": "a" * 16,
                "data_atendimento": date(2026, 5, 15),
                "status_conta": "com_glosa",
                "valor_apresentado": "10000.00",
                "valor_glosado": "2000.00",
                "valor_recuperado": "500.00",
                "valor_pago": "7500.00",
            },
            {
                "numero_conta": "67890",
                "numero_guia": "0067890",
                "paciente_ref": "b" * 16,
                "data_atendimento": None,
                "status_conta": "processada",
                "valor_apresentado": "5000.00",
                "valor_glosado": "0.00",
                "valor_recuperado": "0.00",
                "valor_pago": "5000.00",
            },
        ],
        "itens_glosados": [
            {
                "conta__numero_conta": "12345",
                "codigo_item": "88888883",
                "descricao": "OPME SINTETICO",
                "tipo_item": "agregado_mat_med_opme",
                "quantidade": "2.000",
                "valor_unitario": "6800.00",
                "valor_total": "13600.00",
                "valor_liberado": "0.00",
                "valor_glosado": "13600.00",
                "valor_recuperado": "0.00",
                "motivo_glosa": "2003",
                "justificativa": "Glosa técnica",
            },
            {
                "conta__numero_conta": None,
                "codigo_item": "0000171520",
                "descricao": "FIO CIRURGICO",
                "tipo_item": "material_comum",
                "quantidade": "1.000",
                "valor_unitario": "81.48",
                "valor_total": "81.48",
                "valor_liberado": "50.00",
                "valor_glosado": "31.48",
                "valor_recuperado": "10.00",
                "motivo_glosa": "1705",
                "justificativa": "",
            },
        ],
        "opme_procedimento": [
            {
                "procedimento__codigo_tuss": "30715016",
                "procedimento__descricao": "ARTRODESE DE COLUNA",
                "codigo_item": "88888883",
                "descricao": "CAGE LOMBAR",
                "valor_total": "13600.00",
                "valor_glosado": "13600.00",
            },
            {
                "procedimento__codigo_tuss": None,
                "procedimento__descricao": None,
                "codigo_item": "88888882",
                "descricao": "PARAFUSO SEM PROCEDIMENTO",
                "valor_total": "1200.00",
                "valor_glosado": "200.00",
            },
        ],
        "glosa_motivo": [
            {
                "motivo__codigo": "2003",
                "motivo__descricao": "Material não coberto",
                "valor_glosado": "13600.00",
                "valor_recuperado": "3400.00",
            },
            {
                "motivo__codigo": None,
                "motivo__descricao": None,
                "valor_glosado": "500.00",
                "valor_recuperado": "0.00",
            },
        ],
        "glosa_convenio_unidade": [
            {
                "item__conta__unidade__nome": "Hospital Sintético",
                "item__conta__convenio__nome": "SERVIR",
                "qtd": 2,
                "valor_glosado": "14100.00",
                "valor_recuperado": "3400.00",
            },
            {
                "item__conta__unidade__nome": "Hospital Sintético",
                "item__conta__convenio__nome": None,
                "qtd": 1,
                "valor_glosado": "100.00",
                "valor_recuperado": "0.00",
            },
        ],
        "recuperacao_glosa": [
            {
                "status": "recuperada_parcial",
                "qtd": 2,
                "valor_glosado": "14100.00",
                "valor_recuperado": "3400.00",
                "perda_liquida": "10700.00",
            }
        ],
        "recebimentos": [
            {
                "conta__numero_conta": "12345",
                "conta__numero_guia": "0012345",
                "conta__unidade__nome": "Hospital Sintético",
                "conta__convenio__nome": "SERVIR",
                "data_recebimento": date(2026, 6, 15),
                "valor_recebido": "7500.00",
                "referencia_lote": "LOTE-001",
            },
            {
                "conta__numero_conta": "67890",
                "conta__numero_guia": "0012346",
                "conta__unidade__nome": "Hospital Sintético",
                "conta__convenio__nome": None,
                "data_recebimento": "2026-06-20",
                "valor_recebido": "5000.00",
                "referencia_lote": None,
            },
        ],
        "itens_classificar": [
            {
                "conta__numero_conta": "12345",
                "codigo_item": "99990001",
                "descricao": "ITEM PENDENTE REVISAO",
                "classificacao_origem": "nao_classificado",
                "classificacao_score": 25,
                "classificacao_motivo": "Baixa similaridade",
                "conta__data_atendimento": datetime(2026, 6, 1, 10, 30),
            }
        ],
        "erros_importacao": [
            {
                "arquivo__nome_original": "planilha_erro.xlsx",
                "linha_numero": 14,
                "coluna": "Valor Processado Item",
                "campo_sistema": "valor_total",
                "motivo": "Valor decimal inválido",
                "valor_encontrado": "ABC",
            },
            {
                "arquivo__nome_original": None,
                "linha_numero": 2,
                "coluna": "Conta",
                "campo_sistema": "conta",
                "motivo": "Campo obrigatório ausente",
                "valor_encontrado": "",
            },
        ],
    }


class TestPDFRendererRealWeasyPrint:
    """AC-03 & AC-06: Renderização real Jinja2 + WeasyPrint sem mocks globais, anti-XSS e anti-SSRF/LFI."""

    def test_weasyprint_nao_esta_mockado(self):
        assert not hasattr(weasyprint, "_mock_name"), (
            "weasyprint jamais deve ser substituído por Mock global em sys.modules"
        )

    @pytest.mark.parametrize("tipo", ALL_REPORT_TYPES)
    def test_renderiza_todos_9_templates_com_dados_reais_datas_e_nulls(self, tipo):
        renderer = PDFRenderer()
        meta = {
            "unidade_nome": "Hospital Sintético Palmas",
            "periodo": "01/05/2026 a 30/06/2026",
            "gerado_em": "18/11/2026 10:00",
            "relatorio_id": "rel-uuid-9999",
            "importacao_hash": "abcdef0123456789",
        }
        rows = _sample_rows_by_tipo()[tipo]
        context = renderer.build_context(tipo, rows, {"apenas_com_glosa": True}, meta)

        pdf_bytes = renderer.render(tipo, context)
        assert isinstance(pdf_bytes, bytes)
        assert pdf_bytes.startswith(b"%PDF-1.")
        assert len(pdf_bytes) > 800

    @pytest.mark.parametrize("tipo", ALL_REPORT_TYPES)
    def test_renderiza_todos_9_templates_com_dataset_vazio(self, tipo):
        renderer = PDFRenderer()
        meta = {
            "unidade_nome": "Todas",
            "periodo": "Não informado",
            "gerado_em": "18/11/2026 10:00",
            "relatorio_id": "rel-empty-0001",
            "importacao_hash": "N/A",
        }
        context = renderer.build_context(tipo, [], {}, meta)
        pdf_bytes = renderer.render(tipo, context)
        assert pdf_bytes.startswith(b"%PDF-1.")

    def test_contas_medicas_context_calcula_saldo_total_corretamente(self):
        renderer = PDFRenderer()
        rows = _sample_rows_by_tipo()["contas_medicas"]
        context = renderer.build_context("contas_medicas", rows, {}, {})
        assert "saldo" in context["totals"]
        # (10000 - 2000 + 500 - 7500) + (5000 - 0 + 0 - 5000) = 1000.00
        assert Decimal(str(context["totals"]["saldo"])) == Decimal("1000.00")

    def test_rodape_css_page_interpola_metadados_sem_chaves_jinja_literais(self):
        renderer = PDFRenderer()
        meta = {
            "unidade_nome": "Unidade Teste Rodapé",
            "periodo": "2026",
            "gerado_em": "18/11/2026",
            "relatorio_id": "id-interpolado-123",
            "importacao_hash": "hash-abc",
        }
        captured_css_strings: list[str] = []
        real_css = weasyprint.CSS

        def spy_css(*args, **kwargs):
            if "string" in kwargs:
                captured_css_strings.append(kwargs["string"])
            elif args and isinstance(args[0], str):
                captured_css_strings.append(args[0])
            return real_css(*args, **kwargs)

        context = renderer.build_context("contas_medicas", [], {}, meta)
        with patch("apps.relatorios.pdf_renderer.CSS", side_effect=spy_css):
            renderer.render("contas_medicas", context)

        combined_css = "\n".join(captured_css_strings)
        assert "{{ meta." not in combined_css, "Placeholders Jinja2 não podem ficar literais em @page CSS"
        assert "id-interpolado-123" in combined_css

    def test_bloqueio_xss_html_injection_em_filtros_aplicados_sem_safe(self):
        renderer = PDFRenderer()
        malicious_filter = '<script>alert(1)</script><link rel="attachment" href="file:///app/.env">'
        context = renderer.build_context(
            "contas_medicas",
            [],
            {"busca": malicious_filter},
            {"unidade_nome": "Hosp"},
        )
        template = renderer.jinja_env.get_template("contas_medicas.html")
        rendered_html = template.render(**context)

        assert "<script>alert(1)</script>" not in rendered_html
        assert '<link rel="attachment"' not in rendered_html
        assert "&lt;script&gt;" in rendered_html
        assert "&lt;link" in rendered_html

    def test_url_fetcher_restritivo_bloqueia_ssrf_http_e_lfi_file_externo(self):
        renderer = PDFRenderer()
        captured_fetchers = []
        real_html = weasyprint.HTML

        def spy_html(*args, **kwargs):
            captured_fetchers.append(kwargs.get("url_fetcher"))
            return real_html(*args, **kwargs)

        context = renderer.build_context("contas_medicas", [], {}, {})
        with patch("apps.relatorios.pdf_renderer.HTML", side_effect=spy_html):
            renderer.render("contas_medicas", context)

        assert captured_fetchers and captured_fetchers[0] is not None, (
            "PDFRenderer.render deve passar url_fetcher explícito ao weasyprint.HTML"
        )
        fetcher = captured_fetchers[0]

        urls_proibidas = [
            "file:///etc/passwd",
            "file:///app/.env",
            "http://169.254.169.254/latest/meta-data/",
            "https://evil.example.com/payload.png",
            "ftp://evil.example.com/secret",
        ]
        for bad_url in urls_proibidas:
            with pytest.raises(ValueError, match=".*"):
                fetcher(bad_url)
