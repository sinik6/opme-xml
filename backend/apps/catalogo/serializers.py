from rest_framework import serializers

from .models import (
    CatalogoItem,
    CatalogoOPME,
    ClassificacaoAprendida,
    ClassificacaoRevisao,
    RegraClassificacao,
    TipoItem,
)


class CatalogoItemSerializer(serializers.ModelSerializer):
    tipo_item_display = serializers.CharField(source="get_tipo_item_display", read_only=True)

    class Meta:
        model = CatalogoItem
        fields = (
            "id",
            "codigo",
            "descricao_padrao",
            "descricao_normalizada",
            "tipo_item",
            "tipo_item_display",
            "eh_opme",
            "registro_anvisa",
            "fabricante",
            "sinonimos",
            "ativo",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em", "descricao_normalizada")


class CatalogoOPMESerializer(serializers.ModelSerializer):
    tipo_display = serializers.CharField(source="get_tipo_display", read_only=True)
    vigencia_display = serializers.SerializerMethodField()

    class Meta:
        model = CatalogoOPME
        fields = (
            "id",
            "codigo_tuss",
            "descricao",
            "tipo",
            "tipo_display",
            "palavras_chave",
            "embedding",
            "vigencia_inicio",
            "vigencia_fim",
            "vigencia_display",
            "ativo",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")

    def get_vigencia_display(self, obj):
        if obj.vigencia_fim:
            return f"{obj.vigencia_inicio} a {obj.vigencia_fim}"
        return f"Desde {obj.vigencia_inicio}"


class RegraClassificacaoSerializer(serializers.ModelSerializer):
    tipo_regra_display = serializers.CharField(source="get_tipo_regra_display", read_only=True)
    tipo_resultado_display = serializers.CharField(
        source="get_tipo_resultado_display", read_only=True
    )

    class Meta:
        model = RegraClassificacao
        fields = (
            "id",
            "tipo_regra",
            "tipo_regra_display",
            "padrao",
            "tipo_resultado",
            "tipo_resultado_display",
            "prioridade",
            "ativo",
            "descricao",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")


class DicionarioDinamicoSerializer(serializers.ModelSerializer):
    """Serializer para cadastro/consulta de regras do dicionário dinâmico (Feature 016).

    Expõe `codigo_item` (mapeia para `padrao`), `descricao_normalizada` (mapeia
    para `descricao`), `tipo_item` (mapeia para `tipo_resultado`) e `scope`.
    Campos `owner`, `origem_regra` e `dicionario_dinamico` são definidos no
    backend e são somente leitura.
    """

    codigo_item = serializers.CharField(source="padrao", max_length=50, required=False, allow_blank=True)
    descricao_normalizada = serializers.CharField(source="descricao", max_length=500, required=False, allow_blank=True)
    tipo_item = serializers.ChoiceField(source="tipo_resultado", choices=TipoItem.choices)
    scope = serializers.ChoiceField(
        choices=[("codigo", "código"), ("descricao", "descrição")],
        required=False,
        allow_blank=True,
        write_only=True,
    )

    class Meta:
        model = RegraClassificacao
        fields = (
            "id",
            "codigo_item",
            "descricao_normalizada",
            "tipo_item",
            "scope",
            "owner",
            "origem_regra",
            "dicionario_dinamico",
            "ativo",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "owner",
            "origem_regra",
            "dicionario_dinamico",
            "ativo",
            "criado_em",
            "atualizado_em",
        )

    def create(self, validated_data):
        # `scope` é somente para entrada, não é campo do modelo
        validated_data.pop("scope", None)
        return super().create(validated_data)


class ClassificacaoAprendidaSerializer(serializers.ModelSerializer):
    tipo_item_display = serializers.CharField(source="get_tipo_item_display", read_only=True)

    class Meta:
        model = ClassificacaoAprendida
        fields = (
            "id",
            "codigo_item",
            "descricao_normalizada",
            "tipo_item",
            "tipo_item_display",
            "origem",
            "contador_usos",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")


class ClassificacaoRevisaoSerializer(serializers.ModelSerializer):
    status_display = serializers.CharField(source="get_status_display", read_only=True)
    tipo_sugerido_display = serializers.CharField(
        source="get_tipo_sugerido_display", read_only=True
    )
    tipo_confirmado_display = serializers.CharField(
        source="get_tipo_confirmado_display", read_only=True
    )
    usuario_revisor_nome = serializers.CharField(
        source="usuario_revisor.get_full_name", read_only=True
    )
    catalogo_match_codigo = serializers.CharField(
        source="catalogo_match.codigo_tuss", read_only=True
    )
    item_conta_codigo = serializers.CharField(source="item_conta.codigo_item", read_only=True)

    class Meta:
        model = ClassificacaoRevisao
        fields = (
            "id",
            "item_conta",
            "item_conta_codigo",
            "codigo_item",
            "descricao",
            "codigo_tabela",
            "catalogo_match",
            "catalogo_match_codigo",
            "regex_matches",
            "similaridade_score",
            "similaridade_top3",
            "score_final",
            "tipo_sugerido",
            "tipo_sugerido_display",
            "tipo_confirmado",
            "tipo_confirmado_display",
            "usuario_revisor",
            "usuario_revisor_nome",
            "revisado_em",
            "status",
            "status_display",
            "classificacao_origem",
            "score_breakdown",
            "observacao_revisor",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "item_conta",
            "codigo_item",
            "descricao",
            "codigo_tabela",
            "catalogo_match",
            "regex_matches",
            "similaridade_score",
            "similaridade_top3",
            "score_final",
            "tipo_sugerido",
            "criado_em",
            "atualizado_em",
        )


class ClassificacaoRevisaoAprovarSerializer(serializers.Serializer):
    tipo_confirmado = serializers.ChoiceField(
        choices=[
            ("opme", "OPME"),
            ("material_comum", "Material Comum"),
            ("medicamento", "Medicamento"),
            ("taxa_diaria", "Taxa/Diária"),
            ("agregado_mat_med_opme", "Agregado MAT/MED/OPME"),
            ("outro", "Outro"),
        ]
    )
    observacao = serializers.CharField(required=False, allow_blank=True)
