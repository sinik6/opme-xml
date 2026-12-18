from datetime import date
from decimal import Decimal

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.importacao.models import ArquivoImportacao, StatusImportacao, TipoArquivo
from apps.importacao.parsers.pdf_parser import PDFParser
from apps.importacao.parsers.xlsx_parser import ParseError
from apps.pagamentos.models import OrigemRecebimento, RecebimentoConvenio
from apps.unidades.models import Convenio, Unidade

SYNTHETIC_PDF_LINES = [
    "\f",
    "Emitido em:   12/08/2025 10:41:09 Página 1 de 2",
    "Prestador: 1024639 HOSPITAL PALMAS MEDICAL  LTDA Fatura: 494842 Referência: 2/2025",
    "DEMONSTRATIVO DE ANÁLISE DA CONTA MÉDICA",
    "1. Registro ANS:",
    "999999",
    "2. Nome da Operadora:",
    "PLANSAUDE",
    "3. CNPJ Operadora:",
    "26894022000136",
    "4. Número do Demonstrativo",
    "1",
    "5. Data Emissão do Demonstrativo:",
    "12/08/2025",
    "Dados do Prestador",
    "5. Código Prestador / CNPJ / CPF:",
    "1024639",
    "6. Nome:",
    "HOSPITAL PALMAS MEDICAL  LTDA",
    "8. Código CNES:",
    "7373120",
    "Dados da Conta",
    "9. Número da Fatura/ Processo:",
    "494842",
    "11. Data de Envio do Lote:",
    "23/04/2025",
    "10. Número do Lote:",
    "8642601",
    "Dados do Lote",
    "12. Número da Guia/Senha:",
    "002092696",
    "13. Nome do Beneficiário:",
    "PACIENTE CONFIDENCIAL TESTE",
    "14. Código do Beneficiário:",
    "1860973528075",
    "15. Data Realização 16. Descrição do Serviço 17.Tab. 18. Cód. Serv. 19. Grau Part. 20. Qtd Exec. 21. Vlr Proc. 22. Vlr Lib 23. Vlr Glosa 24. Cód Glosa",
    "02/11/2024 EXTENSOR 1 0000133980 0 0,00 35,55 0,00 35,55 2012",
    "02/11/2024 APENDICECTOMIA POR VIDEOLAPAROSCOPIA 1 31003583 0 1,00 1.525,45 1.525,45 0,00",
    "\f",
    "Emitido em:   12/08/2025 10:41:09 Página 2 de 2",
    "Prestador: 1024639 HOSPITAL PALMAS MEDICAL  LTDA Fatura: 494842 Referência: 2/2025",
    "DEMONSTRATIVO DE ANÁLISE DA CONTA MÉDICA",
    "02/11/2024 KIT GASTROSTOMIA 1 0000257164 0 1,00 1.656,00 1.656,00 0,00",
    "Total da Guia 25. Valor Processado Guia (R$): 3.217,00 26. Valor Liberado Guia (R$): 3.181,45 27. Valor Glosa Guia (R$) 35,55",
    "Total do Lote: 28. Valor Processado Fatura (R$): 3.217,00 29. Valor Liberado Fatura (R$): 3.181,45 30. Valor Glosa Fatura (R$): 35,55",
    "Total da Fatura: 31. Valor Processado Fatura (R$): 3.217,00 32. Valor Liberado Fatura (R$): 3.181,45 33. Valor Glosa Fatura (R$): 35,55",
    "34. Observações:",
    "PROTOCOLADO PELA IMPORTAÇÃO DE LOTES DE GUIAS ENVIADOS PELO PRESTADOR.",
    "Total Geral: 36. Valor Processado (R$): 3.217,00 37. Valor Liberado Geral (R$) 3.181,45 38. Valor Glosa Geral (R$): 35,55 35. Valor Protocolo (R$): 3.217,00",
]


def _build_pdf_bytes(lines: list[str]) -> bytes:
    """Gera um PDF real mínimo e válido contendo as linhas fornecidas."""
    import html

    from weasyprint import HTML

    clean_lines = [html.escape(line) for line in lines if line != "\f"]
    body = "<br/>".join(clean_lines)
    html_doc = f"<html><body style='font-size:8px;font-family:monospace'>{body}</body></html>"
    return HTML(string=html_doc).write_pdf()


@pytest.mark.django_db
class TestPDFParser:
    def test_parse_linhas_extrai_referencia_e_todos_os_campos_sem_pii(self):
        parser = PDFParser(None)
        itens = list(parser.parse_linhas(SYNTHETIC_PDF_LINES))

        assert len(itens) == 3
        first = itens[0]
        assert first["conta"] == "2092696"
        assert first["senha"] == "002092696"
        assert first["competencia"] == "02/2025"
        assert first["protocolo"] == "494842"
        assert first["lote"] == "8642601"
        assert first["data_envio"] == date(2025, 4, 23)
        assert first["data_protocolo"] == date(2025, 4, 23)
        assert first["data_atendimento"] == date(2024, 11, 2)
        assert first["demonstrativo_numero"] == "1"
        assert first["demonstrativo_data"] == "2025-08-12"
        assert first["operadora_cnpj"] == "26894022000136"
        assert first["prestador_cnpj"] == "1024639"
        assert first["prestador_cnes"] == "7373120"
        assert first["codigo_item"] == "0000133980"
        assert first["descricao"] == "EXTENSOR"
        assert first["valor_total"] == Decimal("35.55")
        assert first["valor_liberado"] == Decimal("0.00")
        assert first["valor_glosado"] == Decimal("35.55")
        assert first["motivo_glosa"] == "2012"

        # LGPD: PII de beneficiário nunca entra no payload
        serializado = str(itens)
        assert "PACIENTE CONFIDENCIAL TESTE" not in serializado
        assert "1860973528075" not in serializado

        conf = parser.conferencia.como_dict()
        assert conf["bate"] is True
        assert conf["paginas"] == 2
        assert conf["guias"] == 1
        assert conf["lotes"] == 1
        assert conf["itens"] == 3
        assert conf["total_fatura_impresso"]["valor_processado"] == "3217.00"
        assert conf["total_fatura_extraido"]["valor_glosa"] == "35.55"

    def test_parse_linhas_detecta_divergencia_nos_totais(self):
        linhas_div = list(SYNTHETIC_PDF_LINES)
        linhas_div[-3] = (
            "Total da Fatura: 31. Valor Processado Fatura (R$): 9.999,00 "
            "32. Valor Liberado Fatura (R$): 3.181,45 33. Valor Glosa Fatura (R$): 35,55"
        )
        parser = PDFParser(None)
        list(parser.parse_linhas(linhas_div))
        assert parser.conferencia.como_dict()["bate"] is False
        assert parser.conferencia.divergencias[0]["nivel"] == "fatura"

    def test_parse_linhas_rejeita_pdf_sem_cabecalho(self):
        parser = PDFParser(None)
        with pytest.raises(ParseError, match="Demonstrativo"):
            list(parser.parse_linhas(["\f", "Documento qualquer sem estrutura"]))


@pytest.mark.django_db
class TestImportacaoPDFEndpoint:
    def _auth_client(self):
        unidade = Unidade.objects.create(nome="Hospital Palmas", cnpj="25016319000136")
        convenio = Convenio.objects.create(
            nome="SERVIR", registro_ans="999999", cnpj="26894022000136", ativo=True
        )
        user = Usuario.objects.create_user(
            username="fat_pdf",
            email="fat_pdf@example.com",
            password="StrongPass123!@#",
            perfil=Perfil.FATURAMENTO_GLOSA,
        )
        user.unidades.add(unidade)
        client = APIClient()
        token = str(RefreshToken.for_user(user).access_token)
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        return client, unidade, convenio

    def test_upload_pdf_valido_processa_contas_itens_glosas_e_recebimentos(self, settings):
        settings.CELERY_TASK_ALWAYS_EAGER = True
        client, unidade, convenio = self._auth_client()
        pdf_bytes = _build_pdf_bytes(SYNTHETIC_PDF_LINES)
        upload = SimpleUploadedFile("02-25 hst.pdf", pdf_bytes, content_type="application/pdf")

        resp = client.post(
            "/api/v1/importacoes/upload/",
            {"file": upload, "unidade_id": unidade.id, "convenio_id": convenio.id},
            format="multipart",
        )
        assert resp.status_code == status.HTTP_202_ACCEPTED
        assert resp.data["tipo_arquivo"] == "pdf"

        imp = ArquivoImportacao.objects.get(id=resp.data["importacao_id"])
        assert imp.tipo_arquivo == TipoArquivo.PDF
        assert imp.status == StatusImportacao.CONCLUIDO
        assert imp.competencia_referencia == "2025-02"
        assert imp.data_referencia_liquidacao == date(2025, 8, 12)
        assert imp.total_linhas == 3
        assert imp.linhas_ok == 3
        assert imp.soma_valor_processado == Decimal("3217.00")
        assert imp.soma_valor_liberado == Decimal("3181.45")
        assert imp.soma_valor_glosa == Decimal("35.55")
        assert imp.payload_anomalias_mapeamento["pdf_demonstrativo"]["fatura"] == "494842"
        assert imp.payload_anomalias_mapeamento["pdf_demonstrativo"]["conferencia"]["bate"] is True

        conta = ContaMedica.objects.get(arquivo_importacao=imp)
        assert conta.numero_conta == "2092696"
        assert conta.numero_guia == "002092696"
        assert conta.competencia == "02/2025"
        assert conta.data_envio == date(2025, 4, 23)
        assert conta.valor_apresentado == Decimal("3217.00")
        assert conta.valor_glosado == Decimal("35.55")
        assert conta.valor_pago == Decimal("3181.45")

        assert ItemConta.objects.filter(conta=conta).count() == 3
        assert Glosa.objects.filter(conta=conta).count() == 1
        rec = RecebimentoConvenio.objects.get(conta=conta)
        assert rec.origem == OrigemRecebimento.INGESTAO_PDF_TISS
        assert rec.valor_recebido == Decimal("3181.45")

    def test_upload_pdf_falso_bloqueado(self):
        client, unidade, convenio = self._auth_client()
        fake = SimpleUploadedFile("falso.pdf", b"nao eh um pdf", content_type="application/pdf")
        resp = client.post(
            "/api/v1/importacoes/upload/",
            {"file": fake, "unidade_id": unidade.id, "convenio_id": convenio.id},
            format="multipart",
        )
        assert resp.status_code == status.HTTP_400_BAD_REQUEST

    def test_detectar_mapeamento_pdf(self):
        client, unidade, convenio = self._auth_client()
        resp = client.post(
            "/api/v1/importacoes/mapeamentos/detectar/",
            {"tipo_arquivo": "pdf", "unidade_id": unidade.id, "convenio_id": convenio.id},
            format="json",
        )
        assert resp.status_code == status.HTTP_200_OK
        assert resp.data["score"] == 1.0
        assert "competencia (Referência)" in resp.data["campos_contexto"]


def _build_scanned_pdf_bytes(lines: list[str]) -> bytes:
    """Gera um PDF 100% imagem (sem camada de texto) para testar OCR real via Tesseract."""
    import io

    from pdf2image import convert_from_bytes

    nativo = _build_pdf_bytes(lines)
    imagens = convert_from_bytes(nativo, dpi=220)
    try:
        buf = io.BytesIO()
        imagens[0].save(
            buf,
            format="PDF",
            save_all=True,
            append_images=imagens[1:],
            resolution=220.0,
        )
        return buf.getvalue()
    finally:
        for img in imagens:
            img.close()


@pytest.mark.django_db
class TestPDFOcrTesseract:
    def test_precisa_ocr_detecta_vazio_curto_e_cid_corrompido(self):
        from apps.importacao.parsers.pdf_ocr import precisa_ocr

        assert precisa_ocr("") is True
        assert precisa_ocr("   \n  ") is True
        assert precisa_ocr("Página 1") is True
        assert precisa_ocr("(cid:12)(cid:13)(cid:14)(cid:15)(cid:16)(cid:17) abc") is True
        assert (
            precisa_ocr(
                "Prestador: 1024639 HOSPITAL PALMAS MEDICAL LTDA Fatura: 494842 Referência: 2/2025"
            )
            is False
        )

    def test_parse_linhas_aceita_rotulo_e_valor_na_mesma_linha(self):
        linhas_inline = [
            "\f",
            "Prestador: 1024639 HOSPITAL PALMAS MEDICAL LTDA Fatura: 494842 Referência: 2/2025",
            "1. Registro ANS: 999999",
            "9. Número da Fatura/ Processo: 494842",
            "10. Número do Lote: 8642601",
            "11. Data de Envio do Lote: 23/04/2025",
            "12. Número da Guia/Senha: 002092696",
            "02/11/2024 EXTENSOR 1 0000133980 0 0,00 35,55 0,00 35,55 2012",
        ]
        parser = PDFParser(None)
        itens = list(parser.parse_linhas(linhas_inline))
        assert len(itens) == 1
        assert itens[0]["conta"] == "2092696"
        assert itens[0]["lote"] == "8642601"
        assert itens[0]["valor_glosado"] == Decimal("35.55")

    def test_ocr_tesseract_le_pdf_imagem_e_detecta_operadora(self, tmp_path):
        from pypdf import PdfReader

        from apps.importacao.parsers.pdf_ocr import ocr_disponivel
        from apps.importacao.services.operator_detector import detectar_operadora_arquivo

        if not ocr_disponivel():
            pytest.skip("Tesseract/Poppler não disponível neste ambiente.")

        Convenio.objects.create(
            nome="PLANSAUDE", registro_ans="999999", cnpj="26894022000136", ativo=True
        )
        pdf_bytes = _build_scanned_pdf_bytes(SYNTHETIC_PDF_LINES)

        # Garante que o PDF de teste não possui texto nativo extraível pelo pypdf
        import io

        assert all(not (p.extract_text() or "").strip() for p in PdfReader(io.BytesIO(pdf_bytes)).pages)

        det = detectar_operadora_arquivo(pdf_bytes, formato="pdf")
        assert det.convenio_id is not None
        assert det.registro_ans_detectado == "999999"

        pdf_path = tmp_path / "escaneado.pdf"
        pdf_path.write_bytes(pdf_bytes)

        parser = PDFParser(None)
        itens = list(parser.parse(str(pdf_path)))
        assert len(itens) == 3
        assert parser.conferencia.paginas_ocr >= 1
        assert parser.conferencia.itens == 3
        assert itens[0]["conta"] == "2092696"
        assert itens[0]["valor_total"] == Decimal("35.55")

    def test_parser_tenta_forcar_ocr_quando_texto_nativo_nao_e_reconhecido(self, tmp_path, monkeypatch):
        from apps.importacao.parsers import pdf_parser

        pdf_path = tmp_path / "ilegivel.pdf"
        pdf_path.write_bytes(_build_pdf_bytes(["Texto qualquer longo o suficiente mas sem cabecalho TISS valido 1234567890"]))

        chamadas: list[bool] = []

        def fake_extrair(arquivo_path: str, *, forcar_ocr: bool = False, stats=None):
            chamadas.append(forcar_ocr)
            if not forcar_ocr:
                yield "\f"
                yield "Texto qualquer longo o suficiente mas sem cabecalho TISS valido 1234567890"
            else:
                if stats is not None:
                    stats["paginas_ocr"] = 1
                yield from SYNTHETIC_PDF_LINES

        monkeypatch.setattr(pdf_parser, "extrair_linhas_pdf", fake_extrair)
        monkeypatch.setattr(pdf_parser, "ocr_disponivel", lambda: True)

        parser = PDFParser(None)
        itens = list(parser.parse(str(pdf_path)))
        assert chamadas == [False, True]
        assert len(itens) == 3
        assert parser.conferencia.paginas_ocr == 1
