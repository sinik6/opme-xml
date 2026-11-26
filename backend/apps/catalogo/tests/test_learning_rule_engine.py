from decimal import Decimal

import pytest

from apps.catalogo.models import (
    ClassificacaoAprendida,
    RegraClassificacao,
    TipoItem,
    TipoRegra,
)
from apps.catalogo.services.classificador import ClassificadorAvancado
from apps.contas.models import ContaMedica, ItemConta


@pytest.mark.django_db
class TestLearningRuleEngineOPME:
    def test_classificador_consulta_classificacao_aprendida_camada_0(self, unidade_hospital):
        """Camada 0: Se um item foi corrigido e aprendido em ClassificacaoAprendida, o motor reconhece com score 100 imediatamente."""
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            numero_conta="LRN-01",
            numero_guia="GUIA-LRN-01",
            paciente_ref="hash_lrn",
        )
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item="CUSTOM-999",
            descricao="PARAFUSO DE INTERFERENCIA ABSORVIVEL POLILACTICO",
            tipo_item=TipoItem.OUTRO.value,
            valor_total=Decimal("1500.00"),
        )

        # Registra aprendizado em ClassificacaoAprendida
        ClassificacaoAprendida.objects.create(
            codigo_item="CUSTOM-999",
            descricao_normalizada=item.descricao_normalizada,
            tipo_item=TipoItem.OPME.value,
            origem="manual",
            contador_usos=2,
        )

        classificador = ClassificadorAvancado()
        resultado = classificador.classificar(item)

        assert resultado.tipo == TipoItem.OPME.value
        assert resultado.score == 100
        assert resultado.origem in ("aprendizado_manual", "classificacao_aprendida")
        assert not resultado.precisa_revisao

    def test_regra_classificacao_bloqueio_falso_positivo(self, unidade_hospital):
        """Regras determinísticas administrativas com bloqueio_falso_positivo impedem que itens comuns virem OPME."""
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            numero_conta="LRN-02",
            numero_guia="GUIA-LRN-02",
            paciente_ref="hash_lrn2",
        )
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=2,
            codigo_item="SER-01",
            descricao="SERINGA COM PARAFUSO LUER LOCK DESCARTAVEL",
            tipo_item=TipoItem.OUTRO.value,
            valor_total=Decimal("10.00"),
        )

        # Regra que bloqueia falso-positivo quando contiver LUER LOCK
        RegraClassificacao.objects.create(
            tipo_regra=TipoRegra.PALAVRA_CHAVE,
            padrao="LUER LOCK",
            tipo_resultado=TipoItem.MATERIAL_COMUM.value,
            prioridade=999,
            bloqueio_falso_positivo=True,
            ativo=True,
        )

        classificador = ClassificadorAvancado()
        resultado = classificador.classificar(item)

        assert resultado.tipo == TipoItem.MATERIAL_COMUM.value
        assert not resultado.precisa_revisao
