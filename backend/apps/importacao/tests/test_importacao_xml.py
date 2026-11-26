import hashlib
import hmac
import json
from decimal import Decimal
from pathlib import Path

import pytest
from django.conf import settings
from django.core.files.base import ContentFile
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db.models import Sum
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, TipoItem
from apps.glosas.models import Glosa
from apps.importacao.models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    StatusImportacao,
    TipoArquivo,
)
from apps.importacao.parsers.xml_parser import ParseError, ValidationError, XMLParser
from apps.importacao.tasks import processar_xml
from apps.unidades.models import Convenio, Unidade

SYNTHETIC_TISS_XML = """<?xml version="1.0" encoding="UTF-8"?>
<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <ans:operadoraParaPrestador>
    <ans:demonstrativosRetorno>
      <ans:demonstrativoAnaliseConta>
        <ans:cabecalhoDemonstrativo>
          <ans:registroANS>999991</ans:registroANS>
          <ans:numeroDemonstrativo>DEMO9001</ans:numeroDemonstrativo>
          <ans:nomeOperadora>OPERADORA SINTETICA SAUDE SA</ans:nomeOperadora>
          <ans:numeroCNPJ>00000000000191</ans:numeroCNPJ>
          <ans:dataEmissao>2026-07-15</ans:dataEmissao>
        </ans:cabecalhoDemonstrativo>
        <ans:dadosPrestador>
          <ans:dadosContratado>
            <ans:cnpjContratado>11111111000191</ans:cnpjContratado>
          </ans:dadosContratado>
          <ans:CNES>9990001</ans:CNES>
        </ans:dadosPrestador>
        <ans:dadosConta>
          <ans:dadosProtocolo>
            <ans:numeroLotePrestador>LOTE-SINT-01</ans:numeroLotePrestador>
            <ans:numeroProtocolo>PROT-SINT-2026</ans:numeroProtocolo>
            <ans:dataProtocolo>2026-07-10</ans:dataProtocolo>
            <ans:situacaoProtocolo>4</ans:situacaoProtocolo>
            <ans:valorInformadoProtocolo>10572.28</ans:valorInformadoProtocolo>
            <ans:valorProcessadoProtocolo>10572.28</ans:valorProcessadoProtocolo>
            <ans:valorLiberadoProtocolo>477.80</ans:valorLiberadoProtocolo>
            <ans:relacaoGuias>
              <ans:numeroGuiaPrestador>700001</ans:numeroGuiaPrestador>
              <ans:numeroGuiaOperadora>G700001</ans:numeroGuiaOperadora>
              <ans:senha>SENHA-SINT-01</ans:senha>
              <ans:numeroCarteira>9999000011112222</ans:numeroCarteira>
              <ans:dataInicioFat>2026-07-01</ans:dataInicioFat>
              <ans:dataFimFat>2026-07-02</ans:dataFimFat>
              <ans:situacaoGuia>4</ans:situacaoGuia>
              <ans:valorInformadoGuia>10572.28</ans:valorInformadoGuia>
              <ans:valorProcessadoGuia>10572.28</ans:valorProcessadoGuia>
              <ans:valorLiberadoGuia>477.80</ans:valorLiberadoGuia>
              <ans:detalhesGuia>
                <ans:sequencialItem>1</ans:sequencialItem>
                <ans:dataRealizacao>2026-07-01</ans:dataRealizacao>
                <ans:procedimento>
                  <ans:codigoTabela>22</ans:codigoTabela>
                  <ans:codigoProcedimento>10101038</ans:codigoProcedimento>
                  <ans:descricaoProcedimento>CONSULTA EM PRONTO SOCORRO SINTETICA</ans:descricaoProcedimento>
                </ans:procedimento>
                <ans:valorInformado>427.8</ans:valorInformado>
                <ans:qtdExecutada>1</ans:qtdExecutada>
                <ans:valorProcessado>427.8</ans:valorProcessado>
                <ans:valorLiberado>427.8</ans:valorLiberado>
              </ans:detalhesGuia>
              <ans:detalhesGuia>
                <ans:sequencialItem>2</ans:sequencialItem>
                <ans:dataRealizacao>2026-07-01</ans:dataRealizacao>
                <ans:procedimento>
                  <ans:codigoTabela>19</ans:codigoTabela>
                  <ans:codigoProcedimento>0000171520</ans:codigoProcedimento>
                  <ans:descricaoProcedimento>FIO SINTETICO ABSORVIVEL</ans:descricaoProcedimento>
                </ans:procedimento>
                <ans:valorInformado>81.48</ans:valorInformado>
                <ans:qtdExecutada>2</ans:qtdExecutada>
                <ans:valorProcessado>81.48</ans:valorProcessado>
                <ans:valorLiberado>50.00</ans:valorLiberado>
              </ans:detalhesGuia>
              <ans:detalhesGuia>
                <ans:sequencialItem>3</ans:sequencialItem>
                <ans:dataRealizacao>2026-07-02</ans:dataRealizacao>
                <ans:procedimento>
                  <ans:codigoTabela>19</ans:codigoTabela>
                  <ans:codigoProcedimento>88888883</ans:codigoProcedimento>
                  <ans:descricaoProcedimento>OPME SINTETICO</ans:descricaoProcedimento>
                </ans:procedimento>
                <ans:valorInformado>10063.0</ans:valorInformado>
                <ans:qtdExecutada>1</ans:qtdExecutada>
                <ans:valorProcessado>10063.0</ans:valorProcessado>
                <ans:valorLiberado>0.00</ans:valorLiberado>
                <ans:relacaoGlosa>
                  <ans:valorGlosa>10063.00</ans:valorGlosa>
                  <ans:tipoGlosa>2003</ans:tipoGlosa>
                </ans:relacaoGlosa>
              </ans:detalhesGuia>
            </ans:relacaoGuias>
            <ans:relacaoGuias>
              <ans:numeroGuiaPrestador>700002</ans:numeroGuiaPrestador>
              <ans:numeroGuiaOperadora>G700002</ans:numeroGuiaOperadora>
              <ans:senha>SENHA-SINT-02</ans:senha>
              <ans:numeroCarteira>9999000033334444</ans:numeroCarteira>
              <ans:dataInicioFat>2026-07-03</ans:dataInicioFat>
              <ans:dataFimFat>2026-07-03</ans:dataFimFat>
              <ans:situacaoGuia>4</ans:situacaoGuia>
              <ans:valorInformadoGuia>0.00</ans:valorInformadoGuia>
              <ans:valorProcessadoGuia>0.00</ans:valorProcessadoGuia>
              <ans:valorLiberadoGuia>0.00</ans:valorLiberadoGuia>
              <ans:detalhesGuia>
                <ans:sequencialItem>1</ans:sequencialItem>
                <ans:dataRealizacao>2026-07-03</ans:dataRealizacao>
                <ans:procedimento>
                  <ans:codigoTabela>20</ans:codigoTabela>
                  <ans:codigoProcedimento>90012345</ans:codigoProcedimento>
                  <ans:descricaoProcedimento>CEFAZOLINA 1G SOLUCAO INJETAVEL</ans:descricaoProcedimento>
                </ans:procedimento>
                <ans:valorInformado>0.00</ans:valorInformado>
                <ans:qtdExecutada>1</ans:qtdExecutada>
                <ans:valorProcessado>0.00</ans:valorProcessado>
                <ans:valorLiberado>0.00</ans:valorLiberado>
              </ans:detalhesGuia>
            </ans:relacaoGuias>
          </ans:dadosProtocolo>
        </ans:dadosConta>
      </ans:demonstrativoAnaliseConta>
    </ans:demonstrativosRetorno>
  </ans:operadoraParaPrestador>
</ans:mensagemTISS>
"""


@pytest.fixture
def synthetic_xml_file(tmp_path) -> Path:
    fixture_file = (
        Path(settings.BASE_DIR) / "tests" / "fixtures" / "synthetic_tiss_demonstrativo.xml"
    )
    if fixture_file.is_file():
        return fixture_file
    out = tmp_path / "synthetic_tiss_demonstrativo.xml"
    out.write_text(SYNTHETIC_TISS_XML, encoding="utf-8")
    return out


@pytest.fixture
def unidade_xml(db):
    return Unidade.objects.create(
        nome="Hospital Sintético XML",
        cnpj="33333333000133",
        codigo_sus="300003",
    )


@pytest.fixture
def convenio_xml(db):
    return Convenio.objects.create(
        nome="Operadora Sintética Saúde",
        registro_ans="999991",
        tipo="operadora",
    )


@pytest.fixture
def usuario_xml(unidade_xml):
    user = Usuario.objects.create_user(
        username="analista_xml",
        email="analista_xml@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    user.unidades.add(unidade_xml)
    return user


@pytest.mark.django_db
class TestXMLParserAndSecurity:
    """AC-03 & AC-05: Decimais TISS sem inflação 100x, glosas implícitas, int32 sequencial e anti-XXE."""

    def test_xml_tiss_decimais_glosa_implicita_lowercase_e_linha_sequencial(
        self, synthetic_xml_file
    ):
        parser = XMLParser(None)
        items = list(parser.parse(str(synthetic_xml_file)))
        assert len(items) == 4

        # Item 1: '427.8' -> Decimal('427.80'), sem inflar para 4278
        i1 = items[0]
        assert i1["conta"] == "700001"
        assert i1["codigo_item"] == "10101038"
        assert i1["valor_total"] == Decimal("427.80")
        assert i1["valor_liberado"] == Decimal("427.80")
        assert i1["valor_glosado"] == Decimal("0.00")
        assert i1["tipo_item"] == TipoItem.TAXA_DIARIA

        # Item 2: '81.48' - '50.00' sem relacaoGlosa -> glosa implícita Decimal('31.48') preservada!
        i2 = items[1]
        assert i2["codigo_item"] == "0000171520"
        assert i2["valor_total"] == Decimal("81.48")
        assert i2["valor_liberado"] == Decimal("50.00")
        assert i2["valor_glosado"] == Decimal("31.48")
        assert i2["tipo_item"] == TipoItem.MATERIAL_COMUM

        # Item 3: '10063.0' com relacaoGlosa explícita 2003
        i3 = items[2]
        assert i3["codigo_item"] == "88888883"
        assert i3["valor_total"] == Decimal("10063.00")
        assert i3["valor_liberado"] == Decimal("0.00")
        assert i3["valor_glosado"] == Decimal("10063.00")
        assert i3["motivo_glosa"] == "2003"
        assert i3["tipo_item"] == TipoItem.AGREGADO_MAT_MED_OPME

        # Item 4: valor_total == 0.00 + tabela 20 medicamento + guia 700002 (que estourava int32 com hash)
        i4 = items[3]
        assert i4["conta"] == "700002"
        assert i4["valor_total"] == Decimal("0.00")
        assert i4["tipo_item"] == TipoItem.MEDICAMENTO

        # linha_origem sequencial 1..4 (nunca hash > 2.147.483.647)
        assert [item["linha_origem"] for item in items] == [1, 2, 3, 4]

    def test_processar_xml_postgres_persiste_contas_glosas_hmac_e_retry_idempotente(
        self, unidade_xml, convenio_xml, usuario_xml, synthetic_xml_file
    ):
        xml_bytes = synthetic_xml_file.read_bytes()
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_xml,
            convenio=convenio_xml,
            tipo_arquivo=TipoArquivo.XML,
            nome_original="synthetic_tiss.xml",
            hash_sha256=hashlib.sha256(xml_bytes).hexdigest(),
            tamanho_bytes=len(xml_bytes),
            status=StatusImportacao.RECEBIDO,
            usuario=usuario_xml,
        )
        importacao.arquivo_original.save("synthetic_tiss.xml", ContentFile(xml_bytes), save=True)

        processar_xml(str(importacao.id))
        # Executa segunda vez simulando retry do Celery (deve ser idempotente)
        processar_xml(str(importacao.id))
        importacao.refresh_from_db()

        assert importacao.total_linhas == 4
        assert importacao.linhas_ok == 4
        assert importacao.linhas_erro == 0
        assert importacao.soma_valor_processado == Decimal("10572.28")
        assert importacao.soma_valor_liberado == Decimal("477.80")
        assert importacao.soma_valor_glosa == Decimal("10094.48")
        assert importacao.linhas_agregado_opme == 1
        assert importacao.valor_agregado_opme_glosa == Decimal("10063.00")

        itens = ItemConta.objects.filter(conta__arquivo_importacao=importacao).order_by(
            "linha_origem"
        )
        assert itens.count() == 4
        assert list(itens.values_list("linha_origem", flat=True)) == [1, 2, 3, 4]
        assert set(itens.values_list("tipo_item", flat=True)).issubset(set(TipoItem.values))

        # Sem vazamento de numeroCarteira em dados_brutos
        for item in itens:
            raw_str = json.dumps(item.dados_brutos, ensure_ascii=False)
            assert "9999000011112222" not in raw_str
            assert "9999000033334444" not in raw_str

        # Conta 700001 recalculada e paciente_ref com HMAC-SHA256 de 64 chars
        conta_1 = ContaMedica.objects.get(unidade=unidade_xml, numero_conta="700001")
        assert conta_1.valor_apresentado == Decimal("10572.28")
        assert conta_1.valor_glosado == Decimal("10094.48")
        assert len(conta_1.paciente_ref) == 64
        expected_hmac = hmac.new(
            settings.PATIENT_HASH_SALT.encode(),
            b"G700001",
            hashlib.sha256,
        ).hexdigest()
        assert conta_1.paciente_ref == expected_hmac

        # Glosas criadas automaticamente (implícita 31.48 + explícita 10063.00)
        glosas = Glosa.objects.filter(item__conta__arquivo_importacao=importacao)
        assert glosas.count() == 2
        assert glosas.aggregate(s=Sum("valor_glosado"))["s"] == Decimal("10094.48")

    def test_xml_rejeita_xxe_e_billion_laughs_via_defusedxml(self, tmp_path):
        xxe_xml = tmp_path / "xxe.xml"
        xxe_xml.write_text(
            """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE foo [
  <!ELEMENT foo ANY >
  <!ENTITY xxe SYSTEM "file:///etc/passwd" >
]>
<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas">
  <ans:demonstrativoAnaliseConta>&xxe;</ans:demonstrativoAnaliseConta>
</ans:mensagemTISS>""",
            encoding="utf-8",
        )
        parser = XMLParser(None)
        with pytest.raises(ParseError):
            list(parser.parse(str(xxe_xml)))

        bomb_body = SYNTHETIC_TISS_XML.replace('<?xml version="1.0" encoding="UTF-8"?>\n', "")
        bomb_xml = tmp_path / "bomb.xml"
        bomb_xml.write_text(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            "<!DOCTYPE ans:mensagemTISS [\n"
            ' <!ENTITY lol "lol">\n'
            ' <!ENTITY lol1 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">\n'
            "]>\n" + bomb_body,
            encoding="utf-8",
        )
        with pytest.raises(ParseError):
            list(parser.parse(str(bomb_xml)))

    def test_xml_linha_invalida_faz_yield_validation_error_sem_abortar(
        self, unidade_xml, convenio_xml, usuario_xml, tmp_path
    ):
        # Primeiro item sem codigoProcedimento, segundo item válido
        xml_com_erro = SYNTHETIC_TISS_XML.replace(
            "<ans:codigoProcedimento>10101038</ans:codigoProcedimento>",
            "<ans:codigoProcedimento></ans:codigoProcedimento>",
        )
        xml_file = tmp_path / "parcial.xml"
        xml_file.write_text(xml_com_erro, encoding="utf-8")

        parser = XMLParser(None)
        resultados = list(parser.parse(str(xml_file)))
        erros = [r for r in resultados if isinstance(r, ValidationError)]
        validos = [r for r in resultados if isinstance(r, dict)]
        assert len(erros) == 1
        assert len(validos) == 3

        raw = xml_file.read_bytes()
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_xml,
            convenio=convenio_xml,
            tipo_arquivo=TipoArquivo.XML,
            nome_original="parcial.xml",
            hash_sha256=hashlib.sha256(raw).hexdigest(),
            tamanho_bytes=len(raw),
            status=StatusImportacao.RECEBIDO,
            usuario=usuario_xml,
        )
        importacao.arquivo_original.save("parcial.xml", ContentFile(raw), save=True)
        processar_xml(str(importacao.id))
        importacao.refresh_from_db()

        assert importacao.linhas_ok == 3
        assert importacao.linhas_erro == 1
        assert LinhaImportacaoErro.objects.filter(arquivo=importacao).count() == 1

    def test_upload_xml_via_endpoint_cria_e_processa_importacao(
        self, unidade_xml, convenio_xml, usuario_xml, synthetic_xml_file
    ):
        client = APIClient()
        refresh = RefreshToken.for_user(usuario_xml)
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")

        uploaded = SimpleUploadedFile(
            "synthetic_tiss.xml",
            synthetic_xml_file.read_bytes(),
            content_type="application/xml",
        )
        resp = client.post(
            "/api/v1/importacoes/upload/",
            {
                "file": uploaded,
                "unidade_id": unidade_xml.id,
                "convenio_id": convenio_xml.id,
            },
            format="multipart",
        )
        assert resp.status_code == status.HTTP_202_ACCEPTED
        assert resp.data["tipo_arquivo"] == "xml"
