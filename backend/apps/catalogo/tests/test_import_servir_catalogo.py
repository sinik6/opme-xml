"""TDD RED — Feature: Importação de Catálogo Servir para Classificação OPME.

Testa o management command `import_servir_catalogo` (SPEC import-servir-catalogo).
AC-01..AC-05. Devem FALHAR até o comando ser implementado.
"""

import csv
import io

import pytest
from django.core.management import call_command

from apps.catalogo.models import CatalogoOPME, RegraClassificacao
from apps.contas.models import ContaMedica, ItemConta, TipoItem
from apps.unidades.models import Unidade

CSV_LINHAS = [
    # codigo, descricao, tipo, valor
    ("40901012", "PROTESE DE QUADRIL CIMENTADA TITANIO", "opme", "15000,00"),
    ("40901013", "PROTESE DE QUADRIL NAO CIMENTADA", "opme", "18500,00"),
    ("70201054", "CATETER NASAL", "material_comum", "15,89"),
    ("70201055", "SERINGA DESCARTAVEL", "material", "8,24"),
    ("80101001", "DIPIRONA 500MG", "medicamento", "5,00"),
    ("90001001", "DIARIA HOSPITALAR", "taxa_diaria", "350,00"),
    ("91001001", "AGREGADO MAT/MED/OPME", "agregado_mat_med_opme", "1200,00"),
    ("99999999", "ITEM GENERICO OUTRO", "outro", "10,00"),
    ("", "ITEM SEM CODIGO", "opme", "1,00"),
]


def _escrever_csv(tmp_path) -> str:
    path = tmp_path / "servir.csv"
    with open(path, "w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["codigo", "descricao", "tipo", "valor"])
        writer.writerows(CSV_LINHAS)
    return str(path)


def _novo_item_sem_glosa(unidade, codigo_item="40901012", descricao="PROTESE QUADRIL"):
    conta = ContaMedica.objects.create(
        unidade=unidade,
        numero_conta=f"CT-{codigo_item}",
        numero_guia=f"GUIA-{codigo_item}",
        paciente_ref="hash",
        valor_apresentado="100.00",
    )
    return ItemConta.objects.create(
        conta=conta,
        linha_origem=1,
        codigo_item=codigo_item,
        descricao=descricao,
        tipo_item=TipoItem.OUTRO.value,
        valor_total="100.00",
    )


@pytest.mark.django_db
class TestImportServirCatalogo:
    # AC-01 — importação completa e mapeamento de tipos
    def test_importa_todos_tipos_e_skip_tipo_nao_suportado_no_catalogo(self, tmp_path):
        arquivo = _escrever_csv(tmp_path)
        call_command(
            "import_servir_catalogo",
            arquivo,
            codigo_col="codigo",
            desc_col="descricao",
            tipo_col="tipo",
            valor_col="valor",
            batch_size=2,
        )

        # 8 linhas com código (1 sem código é skipped) -> 8 regras
        assert RegraClassificacao.objects.count() == 8
        # CatalogoOPME: apenas opme/material_comum/material/medicamento -> 5
        assert CatalogoOPME.objects.count() == 5

        # linha sem código não vira regra
        assert not RegraClassificacao.objects.filter(padrao="").exists()

        # valida uma regra
        regra = RegraClassificacao.objects.get(padrao="40901012")
        assert regra.tipo_resultado == TipoItem.OPME.value
        assert regra.prioridade == 100
        assert regra.ativo is True
        assert regra.dicionario_dinamico is True
        assert regra.origem_regra == "dicionario_usuario"

        # tipos não suportados só em RegraClassificacao, não em CatalogoOPME
        assert RegraClassificacao.objects.filter(padrao="90001001").exists()  # taxa_diaria
        assert not CatalogoOPME.objects.filter(codigo_tuss="90001001").exists()
        assert CatalogoOPME.objects.filter(codigo_tuss="40901012", tipo="opme").exists()

    # AC-02 — match exato (Camada 2)
    def test_match_exato_aplica_regra_dicionario(self, tmp_path, db):
        from apps.catalogo.services.dicionario_dinamico import aplicar_regras_dicionario

        unidade = Unidade.objects.create(nome="U", cnpj="11111111000111", codigo_sus="U0001")
        item = _novo_item_sem_glosa(unidade, codigo_item="40901012")
        arquivo = _escrever_csv(tmp_path)

        call_command(
            "import_servir_catalogo", arquivo,
            codigo_col="codigo", desc_col="descricao", tipo_col="tipo",
        )
        qs = ItemConta.objects.filter(id=item.id)
        atualizados = aplicar_regras_dicionario(qs)

        assert atualizados == 1
        item.refresh_from_db()
        assert item.tipo_item == TipoItem.OPME.value
        assert item.classificacao_origem == "dicionario_usuario"
        assert item.classificacao_score == 100

    # AC-03 — match fuzzy (Camada 3)
    def test_match_fuzzy_similarity_engine(self, tmp_path, db):
        from apps.catalogo.services.similarity_engine import SimilarityEngine

        arquivo = _escrever_csv(tmp_path)
        call_command(
            "import_servir_catalogo", arquivo,
            codigo_col="codigo", desc_col="descricao", tipo_col="tipo",
        )

        engine = SimilarityEngine()
        score, matches = engine.comparar("PROTESE DE QUADRIL CIMENTADA TITANIO", top_k=3)

        assert score >= 85.0
        assert matches
        assert matches[0]["codigo_tuss"] == "40901012"
        assert matches[0]["tipo"] == "opme"

    # AC-04 — dry-run não persiste
    def test_dry_run_nao_persiste(self, tmp_path, db):
        arquivo = _escrever_csv(tmp_path)
        call_command(
            "import_servir_catalogo", arquivo,
            codigo_col="codigo", desc_col="descricao", tipo_col="tipo", dry_run=True,
        )
        assert RegraClassificacao.objects.count() == 0
        assert CatalogoOPME.objects.count() == 0

    # AC-05 — idempotência (upsert)
    def test_idempotencia_upsert(self, tmp_path, db):
        arquivo = _escrever_csv(tmp_path)
        for _ in range(2):
            call_command(
                "import_servir_catalogo", arquivo,
                codigo_col="codigo", desc_col="descricao", tipo_col="tipo",
            )
        assert RegraClassificacao.objects.count() == 8
        assert CatalogoOPME.objects.count() == 5