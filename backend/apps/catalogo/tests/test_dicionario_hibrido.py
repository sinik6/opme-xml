"""Critérios de aceite da Feature 016 — Classificação de OPME (Motor Híbrido e Priorização Global OPME-first).

Testes RED (TDD): devem FALHAR até o backend ser implementado.
Não implementar modelos, views ou serviços aqui — apenas testes de aceitação.
"""

from decimal import Decimal
import uuid

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Usuario, Perfil
from apps.catalogo.models import RegraClassificacao, TipoItem, TipoRegra
from apps.contas.models import ContaMedica, ItemConta
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(
        HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost"
    )
    return client


@pytest.fixture
def unidade_a(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza (AC-016)",
        cnpj="30303030000130",
        codigo_sus="AC0160",
    )


@pytest.fixture
def unidade_b(db):
    return Unidade.objects.create(
        nome="Palmas Medical (AC-016)",
        cnpj="40404040000140",
        codigo_sus="AC0161",
    )


@pytest.fixture
def usuario_a(db, unidade_a):
    user = Usuario.objects.create_user(
        username="usuario_a_ac016",
        email="usuario_a_ac016@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_b(db, unidade_b):
    user = Usuario.objects.create_user(
        username="usuario_b_ac016",
        email="usuario_b_ac016@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_b)
    return user


def _criar_conta_e_item(
    unidade,
    usuario_tipo=TipoItem.OUTRO,
    codigo_item="ITEM-DIN-001",
    descricao="ITEM OPME ANONIMIZADO",
    conta=None,
    linha_origem=1,
):
    if conta is None:
        conta = ContaMedica.objects.create(
            unidade=unidade,
            numero_conta=f"CTA-DIN-{uuid.uuid4().hex[:8]}",
            numero_guia=f"GUI-DIN-{uuid.uuid4().hex[:8]}",
            paciente_ref="hash_paciente_anonimizado_din",
            valor_apresentado=Decimal("1200.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("50.00"),
            valor_pago=Decimal("1050.00"),
            status_conta="com_glosa",
            data_atendimento="2026-01-10",
        )
    item = ItemConta.objects.create(
        conta=conta,
        linha_origem=linha_origem,
        codigo_item=codigo_item,
        descricao=descricao,
        tipo_item=usuario_tipo,
        classificacao_origem="nao_classificado",
        classificacao_score=0,
        quantidade=1,
        valor_total=Decimal("1200.00"),
        valor_liberado=Decimal("1050.00"),
    )
    return conta, item


@pytest.mark.django_db
class TestMotorHibridoOPMEAC01601:
    """AC-016-01: Motor híbrido OPME — dicionário dinâmico via categoria/."""

    def test_corrigir_item_como_opme_persiste_regra_dicionario_usuario(
        self, usuario_a, unidade_a
    ):
        """Usuário corrige item como OPME via categoria/ → regra persiste com origem_regra='dicionario_usuario' e owner=usuario."""
        conta, item = _criar_conta_e_item(
            unidade_a, codigo_item="OPM-DIN-001", descricao="PARAFUSO PEDICULAR TITANIO"
        )

        client = _auth_client(usuario_a)
        resp = client.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )
        assert resp.status_code == 200

        # Item atualizado como OPME
        item.refresh_from_db()
        assert item.tipo_item == TipoItem.OPME

        # Regra persistida no dicionário dinâmico
        regra = RegraClassificacao.objects.filter(
            padrao=item.codigo_item, owner=usuario_a
        ).first()
        assert regra is not None, "Regra do dicionário dinâmico não foi persistida"
        assert regra.origem_regra == "dicionario_usuario"
        assert regra.owner == usuario_a
        assert regra.tipo_resultado == TipoItem.OPME

    def test_regra_dicionario_aplicada_automaticamente_reclassificacao(
        self, usuario_a, unidade_a
    ):
        """Regra do dicionário é aplicada automaticamente em reclassificação (score 100)."""
        conta, item = _criar_conta_e_item(
            unidade_a, codigo_item="OPM-DIN-002", descricao="PARAFUSO PEDICULAR TITANIO"
        )

        client = _auth_client(usuario_a)
        # Corrige como OPME
        resp = client.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )
        assert resp.status_code == 200

        # Reclassifica o mesmo item (simula reimportação com mesmo código/descrição)
        item.tipo_item = TipoItem.OUTRO
        item.classificacao_score = 0
        item.classificacao_origem = "nao_classificado"
        item.save()

        resp_reclass = client.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )
        assert resp_reclass.status_code == 200
        item.refresh_from_db()
        assert item.tipo_item == TipoItem.OPME
        assert item.classificacao_score == 100
        assert item.classificacao_origem == "manual"

    def test_isolamento_owner_regra_dicionario(self, usuario_a, usuario_b, unidade_a, unidade_b):
        """Regra criada por usuario_a não é visível para usuario_b (isolamento por owner)."""
        conta, item = _criar_conta_e_item(
            unidade_a, codigo_item="OPM-DIN-003", descricao="PARAFUSO PEDICULAR TITANIO"
        )

        client_a = _auth_client(usuario_a)
        client_a.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )

        # Usuario_b não vê a regra de usuario_a
        assert not RegraClassificacao.objects.filter(
            padrao=item.codigo_item, owner=usuario_b
        ).exists()

    def test_isolamento_unidade_categoria(self, usuario_a, usuario_b, unidade_a, unidade_b):
        """Categoria de item só acessível dentro da unidade do usuário (CONST-012)."""
        conta_a, item_a = _criar_conta_e_item(
            unidade_a, codigo_item="OPM-UNID-A", descricao="ITEM UNIDADE A"
        )
        conta_b, item_b = _criar_conta_e_item(
            unidade_b, codigo_item="OPM-UNID-B", descricao="ITEM UNIDADE B"
        )

        client_a = _auth_client(usuario_a)
        # Usuario_a só acessa itens da unidade_a
        resp_a = client_a.post(
            f"/api/v1/contas/{conta_a.id}/itens/{item_a.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )
        assert resp_a.status_code == 200

        # Tentativa de acessar item de unidade_b deve falhar (404 ou 403)
        resp_cross = client_a.post(
            f"/api/v1/contas/{conta_b.id}/itens/{item_b.id}/categoria/",
            {"tipo_item": "opme"},
            format="json",
        )
        assert resp_cross.status_code in (403, 404)


@pytest.mark.django_db
class TestCadastroManualDicionarioAC01602:
    """AC-016-02: Cadastro manual de termos OPME via POST /api/v1/catalogo/dicionario/."""

    def test_cadastro_manual_termo_opme_persiste_regra(self, usuario_a, unidade_a):
        """POST /api/v1/catalogo/dicionario/ cria regra persistida com origem_regra='dicionario_usuario'."""
        client = _auth_client(usuario_a)
        payload = {
            "codigo_item": "OPM-MANUAL-01",
            "descricao_normalizada": "PARAFUSO PEDICULAR TITANIO MODIFICADO",
            "tipo_item": "opme",
            "scope": "codigo",
        }
        resp = client.post("/api/v1/catalogo/dicionario/", payload, format="json")
        assert resp.status_code == 201

        regra = RegraClassificacao.objects.filter(
            padrao="OPM-MANUAL-01", owner=usuario_a
        ).first()
        assert regra is not None
        assert regra.origem_regra == "dicionario_usuario"
        assert regra.owner == usuario_a
        assert regra.tipo_resultado == TipoItem.OPME

    def test_cadastro_manual_conflito_retorna_409(self, usuario_a, unidade_a):
        """Cadastro duplicado de mesma combinação código/descrição retorna 409 Conflict."""
        client = _auth_client(usuario_a)
        payload = {
            "codigo_item": "OPM-MANUAL-02",
            "descricao_normalizada": "CATETER CARDIOVASCULAR ANONIMIZADO",
            "tipo_item": "opme",
            "scope": "codigo",
        }
        resp1 = client.post("/api/v1/catalogo/dicionario/", payload, format="json")
        assert resp1.status_code == 201

        resp2 = client.post("/api/v1/catalogo/dicionario/", payload, format="json")
        assert resp2.status_code == 409

    def test_cadastro_manual_sem_codigo_ou_descricao_retorna_422(self, usuario_a, unidade_a):
        """Cadastro sem código e sem descrição retorna 422 Unprocessable Entity."""
        client = _auth_client(usuario_a)
        resp = client.post(
            "/api/v1/catalogo/dicionario/",
            {"tipo_item": "opme", "scope": "codigo"},
            format="json",
        )
        assert resp.status_code == 422


@pytest.mark.django_db
class TestOPMEFirstAC01603:
    """AC-016-03: Foco global OPME-first — listagem de itens de conta prioriza itens OPME primeiro."""

    def test_listagem_itens_prioriza_opme_primeiro(self, usuario_a, unidade_a):
        """Estado padrão: itens OPME aparecem antes dos demais itens (ordenação OPME DESC)."""
        conta, item_opme = _criar_conta_e_item(
            unidade_a, usuario_tipo=TipoItem.OPME, codigo_item="OPM-FIRST-01",
            descricao="PARAFUSO PEDICULAR TITANIO",
        )
        _criar_conta_e_item(
            unidade_a, usuario_tipo=TipoItem.MATERIAL_COMUM, codigo_item="MAT-FIRST-01",
            descricao="LUVAS DE LATEX DESCARTAVEIS",
            conta=conta,
        )
        _criar_conta_e_item(
            unidade_a, usuario_tipo=TipoItem.OUTRO, codigo_item="OUT-FIRST-01",
            descricao="SORO FISIOLOGICO 500ML",
            conta=conta,
        )

        client = _auth_client(usuario_a)
        resp = client.get(f"/api/v1/contas/{conta.id}/", HTTP_HOST="localhost")
        assert resp.status_code == 200

        dados = resp.data
        itens = dados.get("itens", [])
        assert len(itens) >= 3

        # Itens OPME devem aparecer primeiro
        tipos_ordenados = [it["tipo_item"] for it in itens]
        primeiro_opme_idx = tipos_ordenados.index(TipoItem.OPME)
        # Nenhum item não-OPME aparece antes do primeiro OPME
        assert primeiro_opme_idx == 0, (
            f"Esperava OPME primeiro, ordem obtida: {tipos_ordenados}"
        )

    def test_listagem_itens_opme_first_respeita_unidade(self, usuario_a, usuario_b, unidade_a, unidade_b):
        """OPME-first é aplicado dentro do escopo da unidade do usuário (sem vazamento entre unidades)."""
        conta_a, item_opme_a = _criar_conta_e_item(
            unidade_a, usuario_tipo=TipoItem.OPME, codigo_item="OPM-UNID-A-01",
            descricao="PARAFUSO UNIDADE A",
        )
        conta_b, item_opme_b = _criar_conta_e_item(
            unidade_b, usuario_tipo=TipoItem.OPME, codigo_item="OPM-UNID-B-01",
            descricao="PARAFUSO UNIDADE B",
        )

        client_a = _auth_client(usuario_a)
        resp_a = client_a.get(f"/api/v1/contas/{conta_a.id}/", HTTP_HOST="localhost")
        assert resp_a.status_code == 200

        dados_a = resp_a.data
        itens_a = dados_a.get("itens", [])
        ids_itens_a = [it["id"] for it in itens_a]
        assert str(item_opme_a.id) in ids_itens_a
        assert str(item_opme_b.id) not in ids_itens_a, (
            "Item de unidade_b vazou para listagem de unidade_a"
        )

