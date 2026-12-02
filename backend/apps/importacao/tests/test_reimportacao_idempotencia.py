from decimal import Decimal

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa
from apps.importacao.models import ArquivoImportacao
from apps.pagamentos.models import RecebimentoConvenio
from apps.unidades.models import Convenio, Unidade


@pytest.mark.django_db
@override_settings(CELERY_TASK_ALWAYS_EAGER=True)
def test_reimportacao_bloqueia_duplicata_e_nao_dobra_valores():
    unidade = Unidade.objects.create(nome="HST", cnpj="22222222222222")
    Convenio.objects.create(nome="SERVIR", registro_ans="999999", ativo=True)
    user = Usuario.objects.create_user(
        username="auditor_reimp",
        email="auditor_reimp@opme.local",
        password="TestPassword123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    client = APIClient()
    client.force_authenticate(user=user)

    xml_bytes = b"""<?xml version="1.0" encoding="ISO-8859-1"?>
<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas">
  <ans:operadoraParaPrestador>
    <ans:demonstrativoAnaliseConta>
      <ans:dadosPrestador><ans:codigoPrestadorNaOperadora>1</ans:codigoPrestadorNaOperadora></ans:dadosPrestador>
      <ans:dadosConta>
        <ans:dadosProtocolo>
          <ans:numeroProtocolo>9001</ans:numeroProtocolo>
          <ans:relacaoGuias>
            <ans:numeroGuiaPrestador>GUIA-1</ans:numeroGuiaPrestador>
            <ans:numeroGuiaOperadora>GUIA-1</ans:numeroGuiaOperadora>
            <ans:dataRealizacao>2025-02-10</ans:dataRealizacao>
            <ans:detalhesGuia>
              <ans:dataRealizacao>2025-02-10</ans:dataRealizacao>
              <ans:procedimento>
                <ans:codigoTabela>22</ans:codigoTabela>
                <ans:codigoProcedimento>40301002</ans:codigoProcedimento>
                <ans:descricaoProcedimento>STENT TESTE</ans:descricaoProcedimento>
              </ans:procedimento>
              <ans:quantidadeExecutada>1</ans:quantidadeExecutada>
              <ans:valorInformado>1000.00</ans:valorInformado>
              <ans:valorProcessado>1000.00</ans:valorProcessado>
              <ans:valorLiberado>700.00</ans:valorLiberado>
              <ans:valorGlosa>300.00</ans:valorGlosa>
            </ans:detalhesGuia>
          </ans:relacaoGuias>
        </ans:dadosProtocolo>
      </ans:dadosConta>
    </ans:demonstrativoAnaliseConta>
  </ans:operadoraParaPrestador>
</ans:mensagemTISS>"""

    # 1. Primeira importação -> 202
    r1 = client.post(
        "/api/v1/importacoes/upload/",
        {
            "file": SimpleUploadedFile("demo.xml", xml_bytes, content_type="application/xml"),
            "unidade_id": unidade.id,
        },
        format="multipart",
    )
    assert r1.status_code == status.HTTP_202_ACCEPTED

    conta = ContaMedica.objects.get(unidade=unidade)
    assert conta.valor_apresentado == Decimal("1000.00")
    assert conta.valor_liberado_calculado if hasattr(conta, "valor_liberado_calculado") else True
    assert conta.valor_glosado == Decimal("300.00")
    assert conta.valor_pago == Decimal("700.00")
    assert ItemConta.objects.filter(conta=conta).count() == 1
    assert RecebimentoConvenio.objects.filter(conta=conta).count() == 1

    # 2. Tentativa duplicada sem force -> 409 Conflict
    r2 = client.post(
        "/api/v1/importacoes/upload/",
        {
            "file": SimpleUploadedFile("demo.xml", xml_bytes, content_type="application/xml"),
            "unidade_id": unidade.id,
        },
        format="multipart",
    )
    assert r2.status_code == status.HTTP_409_CONFLICT

    # 3. Reimportação explícita (force=true) -> não pode dobrar valores!
    r3 = client.post(
        "/api/v1/importacoes/upload/",
        {
            "file": SimpleUploadedFile("demo.xml", xml_bytes, content_type="application/xml"),
            "unidade_id": unidade.id,
            "force": "true",
        },
        format="multipart",
    )
    assert r3.status_code == status.HTTP_202_ACCEPTED

    conta.refresh_from_db()
    assert conta.valor_apresentado == Decimal("1000.00")
    assert conta.valor_glosado == Decimal("300.00")
    assert conta.valor_pago == Decimal("700.00")
    assert ItemConta.objects.filter(conta=conta).count() == 1
    assert Glosa.objects.filter(conta=conta).count() == 1
    assert RecebimentoConvenio.objects.filter(conta=conta).count() == 1
    assert ArquivoImportacao.objects.filter(unidade=unidade).count() == 2
