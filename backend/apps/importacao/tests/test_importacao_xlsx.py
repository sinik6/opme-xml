import hashlib
import hmac
import io
import json
from decimal import Decimal
from pathlib import Path

import openpyxl
import pytest
from django.conf import settings
from django.core.files.base import ContentFile
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db.models import Sum
from rest_framework import status
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import Perfil, Usuario
from apps.contas.models import ContaMedica, ItemConta, StatusConta, TipoItem
from apps.glosas.models import Glosa
from apps.importacao.models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    StatusImportacao,
)
from apps.importacao.tasks import processar_xlsx
from apps.unidades.models import Convenio, Unidade


def _find_optional_file(relative_parts: tuple[str, ...]) -> Path | None:
    candidates = [
        Path(settings.BASE_DIR).joinpath(*relative_parts),
        Path(settings.BASE_DIR).parent.joinpath(*relative_parts),
        Path("/").joinpath(*relative_parts),
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


REAL_XLSX_PATH = _find_optional_file(
    ("tests", "fixtures", "auditar_glosas_dados_confirmados_itens_2026_11_13_b7837e1db0.xlsx")
)
GOLDEN_JSON_PATH = _find_optional_file(
    ("tests", "fixtures", "golden", "confirmados-itens_totais.json")
)


def _build_synthetic_xlsx_bytes(
    extra_pii_columns: bool = False, include_invalid_row: bool = False
) -> bytes:
    wb = openpyxl.Workbook()
    ws = wb.active
    ws.title = "Confirmados"

    headers = [
        "Prestador",
        "Atendimento",
        "Guia Prestador",
        "Número Conta",
        "Senha",
        "Nome Beneficiario (ELG)",
        "Cód. Procedimento",
        "Desc. Procedimento",
        "Qtd. Executada",
        "Motivo de Glosa Padronizado",
        "Valor Processado Item",
        "Valor Liberado Item",
        "Valor Glosa",
        "Glosa Item - Cód. Operadora",
        "Justificativa Item (Recurso)",
        "Valor Glosa Recuperada (RRG)",
        "Valor Glosa Mantida (RRG)",
        "Situação Item Tréplica",
        "ID Protocolo",
        "Número Protocolo Alerta",
        "Classificação Cancelamento ERP",
    ]
    if extra_pii_columns:
        headers.extend(["CPF Beneficiário", "Número Carteirinha", "Telefone Paciente", "E-mail"])
    ws.append(headers)

    base_rows = [
        [
            "HOSPITAL SINTETICO NORTE",
            "2026-07-01",
            "GP900001",
            "900001",
            "S900001",
            "PACIENTE SINTETICO ALFA",
            "40901122",
            "USG - ABDOME TOTAL",
            1,
            None,
            "250.50",
            "250.50",
            "0.00",
            None,
            None,
            None,
            None,
            None,
            "PROT-01",
            None,
            None,
        ],
        [
            "HOSPITAL SINTETICO NORTE",
            "02/07/2026",
            "GP900001",
            "900001",
            "S900001",
            "PACIENTE SINTETICO SOMA TESTE",
            "30724058",
            "ARTROPLASTIA TOTAL DE JOELHO (SOMA DE COMPONENTES)",
            1,
            "1705 - Valor acima do teto",
            "1.500,75",
            "1.000,00",
            "500,75",
            "1705|2003",
            "Conforme tabela contratual vigente",
            "300,00",
            "150,00",
            "Em análise",
            "PROT-01",
            "AL-100",
            None,
        ],
        [
            "HOSPITAL SINTETICO NORTE",
            "2026-07-02",
            "GP900001",
            "900001",
            "S900001",
            "PACIENTE SINTETICO ALFA",
            "88888883",
            "OPME",
            2,
            "2003 - Material não coberto",
            13600.00,
            0.00,
            13600.00,
            "2003",
            "Autorização prévia anexada ao prontuário",
            0.00,
            13600.00,
            "Mantida",
            "PROT-01",
            "AL-101",
            None,
        ],
        [
            "HOSPITAL SINTETICO NORTE",
            "2026-07-05",
            "GP900002",
            "900002",
            "S900002",
            "PACIENTE SINTETICO BETA",
            "0000171520",
            "FIO CIRURGICO SINTETICO",
            1,
            None,
            0,
            0,
            0,
            None,
            None,
            None,
            None,
            None,
            "PROT-02",
            None,
            None,
        ],
        [
            "HOSPITAL SINTETICO NORTE",
            "2026-07-05",
            "GP900002",
            "900002",
            "S900002",
            "PACIENTE SINTETICO BETA",
            "0000171521",
            "GAZE ESTERIL COMPRESSA",
            2,
            None,
            "81.48",
            "81.48",
            "0.00",
            None,
            None,
            None,
            None,
            None,
            "PROT-02",
            None,
            None,
        ],
        [
            "HOSPITAL SINTETICO NORTE",
            "2026-07-05",
            "GP900002",
            "900002",
            "S900002",
            "PACIENTE SINTETICO BETA",
            "0000171521",
            "GAZE ESTERIL COMPRESSA",
            2,
            None,
            "81.48",
            "81.48",
            "0.00",
            None,
            None,
            None,
            None,
            None,
            "PROT-02",
            None,
            None,
        ],
        [
            "TOTAL GERAL",
            None,
            None,
            None,
            None,
            None,
            None,
            None,
            8,
            None,
            15514.21,
            1413.46,
            14100.75,
            None,
            None,
            None,
            None,
            None,
            None,
            None,
            None,
        ],
    ]

    if include_invalid_row:
        # Insere linha inválida no meio (sem conta e com decimal inválido) sem abortar as demais
        base_rows.insert(
            2,
            [
                "HOSPITAL SINTETICO NORTE",
                "2026-07-02",
                "GP-ERR",
                None,
                "S-ERR",
                "PACIENTE SINTETICO ERRO",
                "40901122",
                "ITEM COM ERRO",
                1,
                None,
                "VALOR_INVALIDO",
                "0.00",
                "0.00",
                None,
                None,
                None,
                None,
                None,
                "PROT-ERR",
                None,
                None,
            ],
        )

    for row in base_rows:
        r = list(row)
        if extra_pii_columns:
            r.extend(
                ["123.456.789-00", "999988887777", "(63) 99999-0000", "paciente@sintetico.test"]
            )
        ws.append(r)

    buf = io.BytesIO()
    wb.save(buf)
    return buf.getvalue()


@pytest.fixture
def synthetic_xlsx_bytes() -> bytes:
    fixture_file = Path(settings.BASE_DIR) / "tests" / "fixtures" / "synthetic_contas_opme.xlsx"
    if fixture_file.is_file():
        return fixture_file.read_bytes()
    return _build_synthetic_xlsx_bytes()


@pytest.fixture
def unidades(db):
    u1 = Unidade.objects.create(
        nome="Kora Hub Norte — Hospital Palmas Medical",
        cnpj="11111111000111",
        codigo_sus="000002",
    )
    u2 = Unidade.objects.create(
        nome="Kora Hub Norte — Hospital Santa Thereza",
        cnpj="22222222000122",
        codigo_sus="000003",
    )
    return u1, u2


@pytest.fixture
def convenio_servir(db):
    return Convenio.objects.create(
        nome="SERVIR SINTETICO",
        registro_ans="445566",
        tipo="operadora",
    )


@pytest.fixture
def usuario_faturamento(unidades):
    u1, u2 = unidades
    user = Usuario.objects.create_user(
        username="analista_xlsx",
        email="analista_xlsx@hospital.test",
        password="StrongPassword!123",
        perfil=Perfil.FATURAMENTO_GLOSA,
    )
    user.unidades.add(u1, u2)
    return user


def _criar_importacao_xlsx(
    unidade, usuario, content: bytes, nome: str = "synthetic.xlsx", convenio=None
):
    file_hash = hashlib.sha256(content).hexdigest()
    importacao = ArquivoImportacao.objects.create(
        unidade=unidade,
        convenio=convenio,
        tipo_arquivo="xlsx",
        nome_original=nome,
        hash_sha256=file_hash,
        tamanho_bytes=len(content),
        status=StatusImportacao.RECEBIDO,
        usuario=usuario,
    )
    importacao.arquivo_original.save(nome, ContentFile(content), save=True)
    return importacao


@pytest.mark.django_db
class TestImportacaoXLSXSyntheticAndPipeline:
    """AC-03 & AC-04: Testes determinísticos obrigatórios sobre synthetic_contas_opme.xlsx."""

    def test_synthetic_xlsx_totais_procedimentos_total_soma_valor_zero_e_pipeline(
        self, unidades, convenio_servir, usuario_faturamento, synthetic_xlsx_bytes
    ):
        u1, _ = unidades
        importacao = _criar_importacao_xlsx(
            u1, usuario_faturamento, synthetic_xlsx_bytes, convenio=convenio_servir
        )

        processar_xlsx(str(importacao.id))
        importacao.refresh_from_db()

        # 6 linhas válidas; rodapé TOTAL GERAL ignorado; cirurgias/exames com TOTAL/SOMA preservados
        assert importacao.total_linhas == 6
        assert importacao.linhas_ok == 6
        assert importacao.linhas_erro == 0

        # Somas monetárias exatas (sem inflação 100x em strings ISO '250.50' / '81.48')
        assert importacao.soma_valor_processado == Decimal("15514.21")
        assert importacao.soma_valor_liberado == Decimal("1413.46")
        assert importacao.soma_valor_glosa == Decimal("14100.75")

        # Agregado OPME (código 88888883)
        assert importacao.linhas_agregado_opme == 1
        assert importacao.valor_agregado_opme_glosa == Decimal("13600.00")

        # Qualidade e duplicidades
        assert importacao.linhas_possivel_duplicidade == 1
        assert importacao.divergencias_codigo_operadora == 1
        assert importacao.divergencias_rrg_soma == 1

        itens = ItemConta.objects.filter(conta__arquivo_importacao=importacao)
        assert itens.count() == 6

        # Procedimentos com TOTAL e SOMA preservados + zeros à esquerda + valor_total == 0
        assert itens.filter(
            descricao__icontains="ABDOME TOTAL", valor_total=Decimal("250.50")
        ).exists()
        assert itens.filter(
            descricao__icontains="ARTROPLASTIA TOTAL", valor_total=Decimal("1500.75")
        ).exists()
        item_zero = itens.get(codigo_item="0000171520")
        assert item_zero.valor_total == Decimal("0.00")

        # TipoItem gravado estritamente em lowercase
        tipos_gravados = set(itens.values_list("tipo_item", flat=True))
        assert tipos_gravados.issubset(set(TipoItem.values)), (
            f"Tipos inválidos/uppercase: {tipos_gravados}"
        )
        assert itens.filter(tipo_item=TipoItem.AGREGADO_MAT_MED_OPME).count() == 1

        # Pipeline pós-importação: ContaMedica recalculada e Glosa criada automaticamente
        conta_900001 = ContaMedica.objects.get(unidade=u1, numero_conta="900001")
        assert conta_900001.valor_apresentado == Decimal("15351.25")
        assert conta_900001.valor_glosado == Decimal("14100.75")
        assert conta_900001.status_conta == StatusConta.COM_GLOSA

        conta_900002 = ContaMedica.objects.get(unidade=u1, numero_conta="900002")
        assert conta_900002.valor_apresentado == Decimal("162.96")
        assert conta_900002.valor_glosado == Decimal("0.00")
        assert conta_900002.status_conta == StatusConta.PROCESSADA

        glosas = Glosa.objects.filter(item__conta__arquivo_importacao=importacao)
        assert glosas.count() == 2
        assert glosas.aggregate(s=Sum("valor_glosado"))["s"] == Decimal("14100.75")

    def test_xlsx_linha_invalida_faz_yield_validation_error_sem_abortar_arquivo(
        self, unidades, usuario_faturamento
    ):
        u1, _ = unidades
        content = _build_synthetic_xlsx_bytes(include_invalid_row=True)
        importacao = _criar_importacao_xlsx(u1, usuario_faturamento, content, nome="com_erro.xlsx")

        processar_xlsx(str(importacao.id))
        importacao.refresh_from_db()

        assert importacao.linhas_ok == 6
        assert importacao.linhas_erro == 1
        assert importacao.total_linhas == 7
        assert LinhaImportacaoErro.objects.filter(arquivo=importacao).count() == 1
        assert ItemConta.objects.filter(conta__arquivo_importacao=importacao).count() == 6

    def test_lgpd_sanitizacao_pii_em_dados_brutos_e_hmac_sha256_paciente_ref(
        self, unidades, usuario_faturamento
    ):
        u1, _ = unidades
        content = _build_synthetic_xlsx_bytes(extra_pii_columns=True)
        importacao = _criar_importacao_xlsx(u1, usuario_faturamento, content, nome="lgpd.xlsx")

        processar_xlsx(str(importacao.id))

        denylist_substrings = (
            "nome",
            "beneficiario",
            "paciente",
            "cpf",
            "carteira",
            "carteirinha",
            "telefone",
            "email",
            "e-mail",
        )
        itens = ItemConta.objects.filter(conta__arquivo_importacao=importacao)
        assert itens.exists()

        for item in itens:
            raw_json = json.dumps(item.dados_brutos, ensure_ascii=False)
            assert "PACIENTE SINTETICO" not in raw_json
            assert "123.456.789-00" not in raw_json
            assert "999988887777" not in raw_json
            for key in item.dados_brutos:
                key_lower = key.lower()
                for proibido in denylist_substrings:
                    assert proibido not in key_lower, f"Coluna PII '{key}' vazou em dados_brutos"

        # Verifica pseudonimização HMAC-SHA256 de 64 caracteres hexadecimais com PATIENT_HASH_SALT
        assert hasattr(settings, "PATIENT_HASH_SALT") and settings.PATIENT_HASH_SALT
        conta_900001 = ContaMedica.objects.get(unidade=u1, numero_conta="900001")
        expected_hmac = hmac.new(
            settings.PATIENT_HASH_SALT.encode(),
            b"S900001",
            hashlib.sha256,
        ).hexdigest()
        assert len(conta_900001.paciente_ref) == 64
        assert conta_900001.paciente_ref == expected_hmac

    def test_upload_duplicidade_escopo_unidade_force_true_e_retry_idempotente(
        self, unidades, usuario_faturamento, synthetic_xlsx_bytes
    ):
        u1, u2 = unidades
        client = APIClient()
        refresh = RefreshToken.for_user(usuario_faturamento)
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")

        def _upload(unidade_id: int, force: bool | None = None):
            payload = {
                "file": SimpleUploadedFile(
                    "synthetic.xlsx",
                    synthetic_xlsx_bytes,
                    content_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                ),
                "unidade_id": str(unidade_id),
            }
            if force is not None:
                payload["force"] = "true" if force else "false"
            return client.post("/api/v1/importacoes/upload/", payload, format="multipart")

        # 1º upload na Unidade 1 -> 202
        r1 = _upload(u1.id)
        assert r1.status_code == status.HTTP_202_ACCEPTED
        imp1_id = r1.data["importacao_id"]

        # 2º upload mesmo arquivo na Unidade 1 sem force -> 409
        r2 = _upload(u1.id, force=False)
        assert r2.status_code == status.HTTP_409_CONFLICT
        assert r2.data["error"]["details"]["importacao_id"] == imp1_id

        # Upload do mesmo arquivo na Unidade 2 sem force -> permitido (escopo por unidade)
        r_u2 = _upload(u2.id, force=False)
        assert r_u2.status_code == status.HTTP_202_ACCEPTED

        # Reimportação na Unidade 1 com force=True -> 202 sem erro unique em hash_sha256
        r_force = _upload(u1.id, force=True)
        assert r_force.status_code == status.HTTP_202_ACCEPTED
        imp_force = ArquivoImportacao.objects.get(id=r_force.data["importacao_id"])
        assert str(imp_force.reimportacao_de_id) == imp1_id

        # Simula retry do Celery executando processar_xlsx novamente na mesma importação
        processar_xlsx(str(imp_force.id))
        imp_force.refresh_from_db()

        # Sem duplicação de itens nas contas da Unidade 1
        assert ItemConta.objects.filter(conta__unidade=u1).count() == 6
        assert ContaMedica.objects.filter(unidade=u1).aggregate(s=Sum("valor_apresentado"))[
            "s"
        ] == Decimal("15514.21")

    def test_conferencia_calcula_divergencias_via_sql_sem_n_plus_1(
        self, unidades, usuario_faturamento, synthetic_xlsx_bytes, django_assert_max_num_queries
    ):
        u1, _ = unidades
        importacao = _criar_importacao_xlsx(u1, usuario_faturamento, synthetic_xlsx_bytes)
        processar_xlsx(str(importacao.id))

        client = APIClient()
        refresh = RefreshToken.for_user(usuario_faturamento)
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {refresh.access_token}")

        with django_assert_max_num_queries(10):
            resp = client.get(f"/api/v1/importacoes/{importacao.id}/conferencia/")
        assert resp.status_code == status.HTTP_200_OK
        assert resp.data["divergencias"]["regra_processado_menos_liberado_igual_glosa"] == 0
        assert Decimal(resp.data["banco"]["valor_processado"]) == Decimal("15514.21")
        assert Decimal(resp.data["banco"]["valor_glosa"]) == Decimal("14100.75")


@pytest.mark.django_db
class TestImportacaoXLSXGoldenFileLocal:
    """AC-04: Conferência 100% exata contra confirmados-itens_totais.json quando o arquivo local existir."""

    @pytest.mark.skipif(
        REAL_XLSX_PATH is None or GOLDEN_JSON_PATH is None,
        reason="Arquivo real local não disponível em CI remoto",
    )
    def test_golden_file_491_linhas_conferencia_100_por_cento_exata(
        self, unidades, convenio_servir, usuario_faturamento
    ):
        u1, _ = unidades
        golden = json.loads(GOLDEN_JSON_PATH.read_text(encoding="utf-8"))
        content = REAL_XLSX_PATH.read_bytes()

        importacao = _criar_importacao_xlsx(
            u1,
            usuario_faturamento,
            content,
            nome="confirmados_golden.xlsx",
            convenio=convenio_servir,
        )
        processar_xlsx(str(importacao.id))
        importacao.refresh_from_db()

        assert importacao.total_linhas == golden["linhas_lidas"] == 491
        assert importacao.linhas_ok == golden["linhas_ok"] == 491
        assert importacao.linhas_erro == golden["linhas_erro"] == 0

        assert importacao.soma_valor_processado == Decimal(golden["soma_valor_processado"])
        assert importacao.soma_valor_liberado == Decimal(golden["soma_valor_liberado"])
        assert importacao.soma_valor_glosa == Decimal(golden["soma_valor_glosa"])

        assert importacao.linhas_agregado_opme == golden["agregado_opme_linhas"] == 20
        assert importacao.valor_agregado_opme_glosa == Decimal(golden["agregado_opme_glosa_total"])

        assert (
            importacao.divergencias_codigo_operadora == golden["divergencias_codigo_operadora"] == 9
        )
        assert importacao.divergencias_rrg_soma == golden["divergencias_rrg_soma"] == 5
        assert importacao.linhas_sem_rrg == golden["linhas_sem_rrg"] == 114
        assert importacao.linhas_sem_justificativa == golden["linhas_sem_justificativa"] == 313
        assert importacao.linhas_possivel_duplicidade in (71, golden["possivel_duplicidade"])

        itens = ItemConta.objects.filter(conta__arquivo_importacao=importacao)
        assert itens.count() == 491
        assert itens.filter(tipo_item=TipoItem.AGREGADO_MAT_MED_OPME).count() == 20

        # Totais em ContaMedica e Glosa populados
        totais_contas = ContaMedica.objects.filter(arquivo_importacao=importacao).aggregate(
            apresentado=Sum("valor_apresentado"),
            glosado=Sum("valor_glosado"),
        )
        assert totais_contas["apresentado"] == Decimal("478391.86")
        assert totais_contas["glosado"] == Decimal("397712.01")
        assert Glosa.objects.filter(item__conta__arquivo_importacao=importacao).count() > 0
