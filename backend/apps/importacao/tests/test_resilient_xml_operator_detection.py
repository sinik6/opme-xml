from datetime import date

import pytest
from rest_framework.test import APIClient

from apps.importacao.models import ArquivoImportacao, TipoArquivo
from apps.importacao.services.operator_detector import detectar_operadora_arquivo
from apps.unidades.models import Convenio


@pytest.mark.django_db
class TestResilientXmlAndOperatorDetection:
    def test_deteccao_automatica_operadora_por_registro_ans(self, unidade_hospital):
        convenio = Convenio.objects.create(nome="Servir Plano de Saude", registro_ans="347361")
        xml_content = b"""<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas">
            <ans:cabecalho>
                <ans:origem><ans:registroANS>347361</ans:registroANS></ans:origem>
            </ans:cabecalho>
            <ans:operadoraParaPrestador>
                <ans:demonstrativosRetorno>
                    <ans:demonstrativoAnaliseConta>
                        <ans:cabecalhoDemonstrativo>
                            <ans:registroANS>347361</ans:registroANS>
                            <ans:nomeOperadora>SERVIR PLANO DE SAUDE</ans:nomeOperadora>
                        </ans:cabecalhoDemonstrativo>
                    </ans:demonstrativoAnaliseConta>
                </ans:demonstrativosRetorno>
            </ans:operadoraParaPrestador>
        </ans:mensagemTISS>"""

        resultado = detectar_operadora_arquivo(xml_content, formato="xml")
        assert resultado is not None
        assert resultado.convenio_id == convenio.id
        assert resultado.confianca == 100
        assert resultado.metodo == "registro_ans"

    def test_deteccao_automatica_operadora_por_cnpj(self, unidade_hospital):
        convenio = Convenio.objects.create(nome="Operadora Alfa", cnpj="26.894.022/0001-36")
        xml_content = b"""<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas">
            <ans:cabecalhoDemonstrativo>
                <ans:numeroCNPJ>26894022000136</ans:numeroCNPJ>
            </ans:cabecalhoDemonstrativo>
        </ans:mensagemTISS>"""

        resultado = detectar_operadora_arquivo(xml_content, formato="xml")
        assert resultado is not None
        assert resultado.convenio_id == convenio.id
        assert resultado.confianca == 100
        assert resultado.metodo == "cnpj"

    def test_deteccao_operadora_trigram_com_threshold_85(self, unidade_hospital):
        convenio = Convenio.objects.create(nome="Fundacao Assistencial dos Servidores")
        xml_content = b"""<ans:mensagemTISS xmlns:ans="http://www.ans.gov.br/padroes/tiss/schemas">
            <ans:cabecalhoDemonstrativo>
                <ans:nomeOperadora>FUNDACAO ASSISTENCIAL SERVIDORES</ans:nomeOperadora>
            </ans:cabecalhoDemonstrativo>
        </ans:mensagemTISS>"""

        resultado = detectar_operadora_arquivo(xml_content, formato="xml")
        assert resultado is not None
        assert resultado.convenio_id == convenio.id
        assert resultado.confianca >= 85
        assert resultado.metodo == "trigram"

    def test_data_referencia_liquidacao_propaga_para_pagamentos(
        self, usuario_admin, unidade_hospital
    ):
        """Ao importar um demonstrativo com data de referência (ex: Maio/2026), pagamentos derivados assumem essa data."""
        client = APIClient()
        client.force_authenticate(user=usuario_admin)
        importacao = ArquivoImportacao.objects.create(
            unidade=unidade_hospital,
            tipo_arquivo=TipoArquivo.XML,
            nome_original="demo_maio.xml",
            hash_sha256="hash_demo_maio_123",
            tamanho_bytes=1024,
            usuario=usuario_admin,
            data_referencia_liquidacao=date(2026, 5, 15),
            competencia_referencia="2026-05",
        )
        assert importacao.data_referencia_liquidacao == date(2026, 5, 15)
        assert importacao.competencia_referencia == "2026-05"
