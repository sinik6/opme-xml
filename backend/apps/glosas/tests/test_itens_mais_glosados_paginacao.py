"""Feature 019 — Contrato de `totais` nas respostas paginadas de itens-mais-glosados.

Cobertura:
- AC-019-06: `GET /api/v1/glosas/itens-mais-glosados/` paginado DEVE incluir o bloco
  `totais` com agregados GLOBAIS (não apenas da página atual).
- Mesmo contrato para `GET /api/v1/glosas/itens-mais-glosados/{codigo_item}/contas/`.
- Regressão: competência obrigatória (400 quando ausente).

Caminhos: GET /api/v1/glosas/itens-mais-glosados[...] com `unidade_id` no query param.
Auth: JWT via RefreshToken.for_user (padrão da Feature 013/015).
LGPD: paciente_ref como hash, nenhum dado real de paciente.
"""

from decimal import Decimal
import uuid

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta
from apps.glosas.models import Glosa, MotivoGlosa, StatusGlosa
from apps.unidades.models import Unidade


# ---------------------------------------------------------------------------
# Helpers / auth (mesmo padrão de test_gestao_pareto.py)
# ---------------------------------------------------------------------------

def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


@pytest.fixture
def unidade_a(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza (AC)",
        cnpj="11111111000191",
        codigo_sus="AC0001",
    )


@pytest.fixture
def usuario_operador_a(db, unidade_a):
    user = Usuario.objects.create_user(
        username=f"oper_imgl_{uuid.uuid4().hex[:6]}",
        email=f"oper_imgl_{uuid.uuid4().hex[:6]}@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def motivo(db):
    return MotivoGlosa.objects.create(
        codigo="T199",
        descricao="Valor apresentado a maior (anonimizado)",
        categoria="preco_tabela",
        ativo=True,
    )


def _criar_conta(unidade, numero_conta, numero_guia, paciente_ref, competencia="01/2026"):
    return ContaMedica.objects.create(
        unidade=unidade,
        numero_conta=numero_conta,
        numero_guia=numero_guia,
        paciente_ref=paciente_ref,
        competencia=competencia,
        valor_apresentado=Decimal("0.00"),
        valor_glosado=Decimal("0.00"),
        valor_recuperado=Decimal("0.00"),
        valor_pago=Decimal("0.00"),
        status_conta="com_glosa",
        data_atendimento="2026-01-10",
    )


def _criar_item(conta, codigo_item, descricao, tipo_item="opme"):
    return ItemConta.objects.create(
        conta=conta,
        linha_origem=1,
        codigo_item=codigo_item,
        descricao=descricao,
        descricao_normalizada=descricao.upper(),
        tipo_item=tipo_item,
        quantidade=1,
        valor_unitario=Decimal("1000.00"),
        valor_total=Decimal("1000.00"),
        valor_glosado=Decimal("0.00"),
        valor_recuperado=Decimal("0.00"),
    )


def _criar_glosa(conta, item, motivo, valor_glosado, valor_recuperado, data_glosa):
    return Glosa.objects.create(
        conta=conta,
        item=item,
        data_glosa=data_glosa,
        valor_glosado=valor_glosado,
        motivo=motivo,
        codigo_motivo=motivo.codigo,
        descricao_motivo=motivo.descricao,
        status=StatusGlosa.APLICADA,
        valor_recuperado=valor_recuperado,
        justificativa="justificativa anonimizada",
    )


# ---------------------------------------------------------------------------
# AC-019-06 — totais GLOBAIS na resposta paginada
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestItensMaisGlosadosPaginacao:
    def test_resposta_paginada_contem_totais_globais(
        self, usuario_operador_a, unidade_a, motivo
    ):
        """Com paginação ativa (page_size < total de itens), `totais` soma TODOS os itens."""
        conta = _criar_conta(
            unidade_a, f"CTA-GL1-{uuid.uuid4().hex[:6]}",
            f"GUI-GL1-{uuid.uuid4().hex[:6]}", "hash_imgl_1",
        )
        item_x = _criar_item(conta, "ITM-IMG-X", "STENT ANONIMIZADO X")
        item_y = _criar_item(conta, "ITM-IMG-Y", "PLACA ANONIMIZADA Y", tipo_item="material_comum")
        item_z = _criar_item(conta, "ITM-IMG-Z", "CAGE ANONIMIZADO Z")

        # X: 2 ocorrências (500 + 300); Y: 1000; Z: 200 → global = 2000.00
        _criar_glosa(conta, item_x, motivo, Decimal("500.00"), Decimal("100.00"), "2026-01-10")
        _criar_glosa(conta, item_x, motivo, Decimal("300.00"), Decimal("0.00"), "2026-01-11")
        _criar_glosa(conta, item_y, motivo, Decimal("1000.00"), Decimal("0.00"), "2026-01-12")
        _criar_glosa(conta, item_z, motivo, Decimal("200.00"), Decimal("50.00"), "2026-01-13")

        client = _auth_client(usuario_operador_a)
        resp = client.get(
            f"/api/v1/glosas/itens-mais-glosados/"
            f"?competencia=01/2026&unidade_id={unidade_a.id}&page_size=2"
        )
        assert resp.status_code == 200, resp.data
        data = resp.data

        # Paginação ativa: apenas 2 grupos na página
        assert data["count"] == 3
        assert len(data["results"]) == 2

        # Bloco `totais` presente e GLOBAL (soma das 3 páginas, não da página atual)
        assert "totais" in data, "totais ausente na resposta paginada (AC-019-06)"
        totais = data["totais"]
        assert totais["total_itens_unicos"] == 3
        assert totais["total_ocorrencias"] == 4
        assert Decimal(str(totais["valor_glosado_total"])) == Decimal("2000.00")
        assert Decimal(str(totais["valor_recuperado_total"])) == Decimal("150.00")
        assert Decimal(str(totais["glosa_liquida_total"])) == Decimal("1850.00")

    def test_contas_por_item_contem_totais_globais(
        self, usuario_operador_a, unidade_a, motivo
    ):
        """Sub-endpoint paginado também expõe `totais.total_contas` global."""
        conta_1 = _criar_conta(
            unidade_a, f"CTA-CI1-{uuid.uuid4().hex[:6]}",
            f"GUI-CI1-{uuid.uuid4().hex[:6]}", "hash_ci_1",
        )
        conta_2 = _criar_conta(
            unidade_a, f"CTA-CI2-{uuid.uuid4().hex[:6]}",
            f"GUI-CI2-{uuid.uuid4().hex[:6]}", "hash_ci_2",
        )
        item_1 = _criar_item(conta_1, "ITM-SHARED-001", "FIO GUIA ANONIMIZADO")
        item_2 = _criar_item(conta_2, "ITM-SHARED-001", "FIO GUIA ANONIMIZADO")

        _criar_glosa(conta_1, item_1, motivo, Decimal("700.00"), Decimal("0.00"), "2026-01-10")
        _criar_glosa(conta_2, item_2, motivo, Decimal("900.00"), Decimal("100.00"), "2026-01-11")

        client = _auth_client(usuario_operador_a)
        resp = client.get(
            f"/api/v1/glosas/itens-mais-glosados/ITM-SHARED-001/contas/"
            f"?competencia=01/2026&unidade_id={unidade_a.id}&page_size=1"
        )
        assert resp.status_code == 200, resp.data
        data = resp.data

        assert data["count"] == 2
        assert len(data["results"]) == 1

        assert "totais" in data, "totais ausente no sub-endpoint paginado (AC-019-06)"
        totais = data["totais"]
        assert totais["total_contas"] == 2
        assert Decimal(str(totais["valor_glosado_total"])) == Decimal("1600.00")
        assert Decimal(str(totais["valor_recuperado_total"])) == Decimal("100.00")

    def test_sem_competencia_retorna_400(self, usuario_operador_a, unidade_a):
        """Regressão: competência é obrigatória (contrato atual do backend)."""
        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/glosas/itens-mais-glosados/?unidade_id={unidade_a.id}")
        assert resp.status_code == 400, resp.data
