"""Critérios de aceite da Feature 015 — Multi-tenancy por usuário / abolição de perfis.

Testes RED (TDD): devem FALHAR até o backend ser implementado.
Não implementar modelos, views ou permissões aqui — apenas testes de aceitação.
"""

from decimal import Decimal
import uuid

import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta
from apps.importacao.models import ArquivoImportacao
from apps.relatorios.models import RelatorioExportacao
from apps.unidades.models import Unidade


def _auth_client(user: Usuario) -> APIClient:
    client = APIClient()
    refresh = RefreshToken.for_user(user)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}", HTTP_HOST="localhost")
    return client


# ---------------------------------------------------------------------------
# Fixtures (dados sensíveis anonimizados / LGPD — nenhum CPF/nome real)
# ---------------------------------------------------------------------------

@pytest.fixture
def unidade_a(db):
    return Unidade.objects.create(
        nome="Hospital Santa Thereza (AC)",
        cnpj="11111111000191",
        codigo_sus="AC0001",
    )


@pytest.fixture
def unidade_b(db):
    return Unidade.objects.create(
        nome="Palmas Medical (AC)",
        cnpj="22222222000192",
        codigo_sus="AC0002",
    )


@pytest.fixture
def usuario_raiz(db, unidade_a):
    user = Usuario.objects.create_user(
        username="raiz_ac",
        email="raiz_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.eh_raiz = True
    user.save()
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_operador_a(db, unidade_a):
    """Usuário não-raiz com perfil antigo faturamento_glosa (AC-01)."""
    user = Usuario.objects.create_user(
        username="operador_a_ac",
        email="operador_a_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_operador_b(db, unidade_a):
    """Usuário não-raiz com perfil antigo consulta (AC-03 / AC-21)."""
    user = Usuario.objects.create_user(
        username="operador_b_ac",
        email="operador_b_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.CONSULTA,
    )
    user.unidades.add(unidade_a)
    return user


@pytest.fixture
def usuario_multi(db, unidade_a, unidade_b):
    """Usuário com acesso a ambas as unidades para isolamento hospitalar (AC-21)."""
    user = Usuario.objects.create_user(
        username="multi_ac",
        email="multi_ac@hospital.com",
        password="SenhaForte123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_a, unidade_b)
    return user


# ---------------------------------------------------------------------------
# AC-01 — Acesso pleno operacional (sem gate por perfil)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestAcessoPlenoOperacional:
    """AC-01: usuário não-raiz com perfil antigo consegue ler contas e alterar categoria de item."""

    def test_nao_raiz_ler_contas_sem_403(self, usuario_operador_a, unidade_a):
        conta = ContaMedica.objects.create(
            unidade=unidade_a,
            numero_conta=f"CTA-{uuid.uuid4().hex[:8]}",
            numero_guia=f"GUI-{uuid.uuid4().hex[:8]}",
            paciente_ref="hash_paciente_anonimizado_001",
            valor_apresentado=Decimal("1200.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("50.00"),
            valor_pago=Decimal("1050.00"),
            status_conta="com_glosa",
            data_atendimento="2026-01-10",
        )

        client = _auth_client(usuario_operador_a)
        resp = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp.status_code == 200

        results = resp.data.get("results", resp.data)
        assert any(c["id"] == str(conta.id) for c in results)

    def test_nao_raiz_alterar_categoria_item_sem_403(self, usuario_operador_a, unidade_a):
        conta = ContaMedica.objects.create(
            unidade=unidade_a,
            numero_conta=f"CTA-{uuid.uuid4().hex[:8]}",
            numero_guia=f"GUI-{uuid.uuid4().hex[:8]}",
            paciente_ref="hash_paciente_anonimizado_002",
            valor_apresentado=Decimal("800.00"),
            valor_glosado=Decimal("0.00"),
            valor_pago=Decimal("800.00"),
            data_atendimento="2026-01-11",
        )
        item = ItemConta.objects.create(
            conta=conta,
            linha_origem=1,
            codigo_item=f"OPM-{uuid.uuid4().hex[:6]}",
            descricao="ITEM OPME ANONIMIZADO",
            quantidade=1,
            valor_total=Decimal("800.00"),
            valor_liberado=Decimal("800.00"),
            tipo_item="opme",
        )

        client = _auth_client(usuario_operador_a)
        resp = client.post(
            f"/api/v1/contas/{conta.id}/itens/{item.id}/categoria/",
            {"tipo_item": "nao_opme"},
            format="json",
        )
        assert resp.status_code == 200


# ---------------------------------------------------------------------------
# AC-02 — Somente raiz cria usuários
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestGateRaizUsuarios:
    """AC-02: não-raiz → 403; raiz → 201 em POST /api/v1/auth/usuarios/."""

    def test_nao_raiz_nao_cria_ou_lista_usuarios(self, usuario_raiz, usuario_operador_a, unidade_a):
        client_nao_raiz = _auth_client(usuario_operador_a)
        client_raiz = _auth_client(usuario_raiz)

        payload = {
            "email": f"novo_{uuid.uuid4().hex[:6]}@hospital.com",
            "username": f"novo_{uuid.uuid4().hex[:6]}",
            "first_name": "Novo",
            "last_name": "Colaborador",
            "password": "SenhaForte123!",
            "password_confirm": "SenhaForte123!",
            "unidades": [str(unidade_a.id)],
        }

        resp_post_fail = client_nao_raiz.post("/api/v1/auth/usuarios/", payload, format="json")
        assert resp_post_fail.status_code == 403

        resp_get_fail = client_nao_raiz.get("/api/v1/auth/usuarios/")
        assert resp_get_fail.status_code == 403

        resp_post_ok = client_raiz.post("/api/v1/auth/usuarios/", payload, format="json")
        assert resp_post_ok.status_code == 201

        resp_get_ok = client_raiz.get("/api/v1/auth/usuarios/")
        assert resp_get_ok.status_code == 200


# ---------------------------------------------------------------------------
# AC-03 — Isolamento por owner (anti-IDOR)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestIsolamentoPorOwner:
    """AC-03: artefatos do usuário A não são visíveis nem acessíveis pelo usuário B."""

    def test_relatorio_de_nao_aparece_para_outro_usuario(self, usuario_operador_a, usuario_operador_b, unidade_a):
        arquivo = ArquivoImportacao.objects.create(
            owner=usuario_operador_a,
            unidade=unidade_a,
            nome_original="importacao_anonima.xml",
            status="concluido",
        )

        relatorio_a = RelatorioExportacao.objects.create(
            owner=usuario_operador_a,
            unidade=unidade_a,
            tipo="contas_medicas",
            formato="xlsx",
            status="concluido",
            solicitado_por=usuario_operador_a,
            arquivo=None,
        )

        client_b = _auth_client(usuario_operador_b)

        resp_b_list = client_b.get("/api/v1/relatorios/")
        assert resp_b_list.status_code == 200
        results = resp_b_list.data.get("results") if isinstance(resp_b_list.data, dict) else resp_b_list.data
        ids_visiveis = [str(r["id"]) for r in (results or []) if isinstance(r, dict)]
        assert str(relatorio_a.id) not in ids_visiveis

        resp_b_get = client_b.get(f"/api/v1/relatorios/{relatorio_a.id}/")
        assert resp_b_get.status_code == 404

    def test_arquivo_importacao_nao_aparece_para_outro_usuario(self, usuario_operador_a, usuario_operador_b, unidade_a):
        arquivo_a = ArquivoImportacao.objects.create(
            owner=usuario_operador_a,
            unidade=unidade_a,
            nome_original="lote_a_anonimo.xml",
            status="processando",
        )

        client_b = _auth_client(usuario_operador_b)
        resp = client_b.get("/api/v1/importacoes/")
        assert resp.status_code == 200
        results = resp.data.get("results") if isinstance(resp.data, dict) else resp.data
        ids_visiveis = [str(r["id"]) for r in (results or []) if isinstance(r, dict)]
        assert str(arquivo_a.id) not in ids_visiveis


# ---------------------------------------------------------------------------
# AC-21 — Isolamento por hospital (unidade)
# ---------------------------------------------------------------------------

@pytest.mark.django_db
class TestIsolamentoPorHospital:
    """AC-21: selecionar unidade A vs B não vaza dados entre hospitais."""

    def test_unidade_a_nao_vazapara_unidade_b(self, usuario_multi, unidade_a, unidade_b):
        conta_a = ContaMedica.objects.create(
            unidade=unidade_a,
            numero_conta=f"CTA-A-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-A-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_hospital_a",
            valor_apresentado=Decimal("1000.00"),
            valor_glosado=Decimal("100.00"),
            valor_recuperado=Decimal("20.00"),
            valor_pago=Decimal("920.00"),
            status_conta="com_glosa",
            data_atendimento="2026-01-01",
        )
        conta_b = ContaMedica.objects.create(
            unidade=unidade_b,
            numero_conta=f"CTA-B-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-B-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_hospital_b",
            valor_apresentado=Decimal("2000.00"),
            valor_glosado=Decimal("200.00"),
            valor_recuperado=Decimal("40.00"),
            valor_pago=Decimal("1840.00"),
            status_conta="com_glosa",
            data_atendimento="2026-01-02",
        )

        client = _auth_client(usuario_multi)

        resp_a = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        results_a = resp_a.data.get("results", resp_a.data)
        numeros_a = [c["numero_conta"] for c in results_a]
        assert conta_a.numero_conta in numeros_a
        assert conta_b.numero_conta not in numeros_a

        resp_b = client.get(f"/api/v1/contas/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        results_b = resp_b.data.get("results", resp_b.data)
        numeros_b = [c["numero_conta"] for c in results_b]
        assert conta_b.numero_conta in numeros_b
        assert conta_a.numero_conta not in numeros_b

    def test_agregacao_kpis_por_unidade_isolada(self, usuario_multi, unidade_a, unidade_b):
        ContaMedica.objects.create(
            unidade=unidade_a,
            numero_conta=f"CTA-KPI-A-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-KPI-A-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_kpi_a",
            valor_apresentado=Decimal("5000.00"),
            valor_glosado=Decimal("500.00"),
            valor_recuperado=Decimal("100.00"),
            valor_pago=Decimal("4600.00"),
            status_conta="com_glosa",
            data_atendimento="2026-02-01",
        )
        ContaMedica.objects.create(
            unidade=unidade_b,
            numero_conta=f"CTA-KPI-B-{uuid.uuid4().hex[:6]}",
            numero_guia=f"GUI-KPI-B-{uuid.uuid4().hex[:6]}",
            paciente_ref="hash_kpi_b",
            valor_apresentado=Decimal("3000.00"),
            valor_glosado=Decimal("300.00"),
            valor_recuperado=Decimal("60.00"),
            valor_pago=Decimal("2760.00"),
            status_conta="com_glosa",
            data_atendimento="2026-02-02",
        )

        client = _auth_client(usuario_multi)

        resp_a = client.get(f"/api/v1/contas/?unidade_id={unidade_a.id}")
        assert resp_a.status_code == 200
        agregado_a = resp_a.data.get("agregado", resp_a.data)
        if isinstance(agregado_a, dict):
            totais_a = {
                k: agregado_a.get(k)
                for k in ("total_apresentado", "total_glosado", "total_recuperado", "total_pago", "qtd_contas")
                if k in agregado_a
            }
            assert totais_a.get("qtd_contas", 0) >= 1

        resp_b = client.get(f"/api/v1/contas/?unidade_id={unidade_b.id}")
        assert resp_b.status_code == 200
        agregado_b = resp_b.data.get("agregado", resp_b.data)
        if isinstance(agregado_b, dict):
            totais_b = {
                k: agregado_b.get(k)
                for k in ("total_apresentado", "total_glosado", "total_recuperado", "total_pago", "qtd_contas")
                if k in agregado_b
            }
            assert totais_b.get("qtd_contas", 0) >= 1

        # Garante que os totais diferem entre unidades (sem vazamento de dados).
        assert resp_a.data != resp_b.data
