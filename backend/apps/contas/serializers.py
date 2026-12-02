from typing import Any

from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from .models import (
    ClassificacaoOrigem,
    ContaMedica,
    ItemConta,
    Procedimento,
    TipoItem,
)


class ProcedimentoSerializer(serializers.ModelSerializer):
    class Meta:
        model = Procedimento
        fields = (
            "id",
            "conta",
            "codigo_tuss",
            "descricao",
            "data_realizacao",
            "medico_ref",
            "valor",
            "criado_em",
        )
        read_only_fields = ("id", "criado_em")


class ItemContaSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    tipo_item_display = serializers.CharField(source="get_tipo_item_display", read_only=True)
    classificacao_origem_display = serializers.CharField(
        source="get_classificacao_origem_display", read_only=True
    )
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ItemConta
        fields = (
            "id",
            "conta",
            "conta_numero",
            "procedimento",
            "linha_origem",
            "codigo_tabela",
            "codigo_item",
            "descricao",
            "descricao_normalizada",
            "tipo_item",
            "tipo_item_display",
            "classificacao_origem",
            "classificacao_origem_display",
            # "classificacao_score" REMOVIDO - apenas info interna backend/logs (INV-09)
            "classificacao_motivo",
            "registro_anvisa",
            "lote",
            "fabricante",
            "quantidade",
            "valor_unitario",
            "valor_total",
            "valor_liberado",
            "valor_glosado",
            "valor_recuperado",
            "glosa_liquida",
            "data_utilizacao",
            "possivel_duplicidade",
            "ordem_repeticao",
            "valor_rrg",
            "valor_mantido",
            "codigo_operadora",
            "motivo_glosa",
            "justificativa",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "criado_em",
            "atualizado_em",
            "descricao_normalizada",
            "glosa_liquida",
        )


class ItemContaListSerializer(serializers.ModelSerializer):
    conta_numero = serializers.CharField(source="conta.numero_conta", read_only=True)
    tipo_item_display = serializers.CharField(source="get_tipo_item_display", read_only=True)
    classificacao_origem_display = serializers.CharField(
        source="get_classificacao_origem_display", read_only=True
    )
    glosa_liquida = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    eh_opme = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = ItemConta
        fields = (
            "id",
            "conta",
            "conta_numero",
            "linha_origem",
            "codigo_item",
            "descricao",
            "tipo_item",
            "tipo_item_display",
            "classificacao_origem",
            "classificacao_origem_display",
            # "classificacao_score" REMOVIDO - apenas info interna backend/logs (INV-09)
            "classificacao_motivo",
            "codigo_tabela",
            "lote",
            "fabricante",
            "quantidade",
            "valor_unitario",
            "valor_total",
            "valor_liberado",
            "valor_glosado",
            "valor_recuperado",
            "glosa_liquida",
            "eh_opme",
            "data_utilizacao",
            "possivel_duplicidade",
            "registro_anvisa",
            "codigo_operadora",
            "motivo_glosa",
            "justificativa",
        )
        read_only_fields = ("id", "glosa_liquida", "eh_opme")

    def get_eh_opme(self, obj: ItemConta) -> bool:
        return (obj.tipo_item or "").lower() == TipoItem.OPME


class ContaMedicaSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="convenio.nome", read_only=True, allow_null=True, default=None
    )
    arquivo_importacao = serializers.SerializerMethodField()
    arquivo_importacao_id = serializers.UUIDField(read_only=True, allow_null=True)
    arquivo_importacao_nome = serializers.CharField(
        source="arquivo_importacao.nome_original",
        read_only=True,
        allow_null=True,
        default=None,
    )
    status_display = serializers.CharField(source="get_status_conta_display", read_only=True)
    saldo = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)
    itens = serializers.SerializerMethodField(read_only=True)
    procedimentos = ProcedimentoSerializer(many=True, read_only=True)
    total_itens = serializers.SerializerMethodField()

    class Meta:
        model = ContaMedica
        fields = (
            "id",
            "unidade",
            "unidade_nome",
            "convenio",
            "convenio_nome",
            "arquivo_importacao",
            "arquivo_importacao_id",
            "arquivo_importacao_nome",
            "numero_conta",
            "numero_guia",
            "paciente_ref",
            "data_atendimento",
            "data_internacao",
            "data_alta",
            "data_envio",
            "status_conta",
            "status_display",
            "valor_apresentado",
            "valor_glosado",
            "valor_recuperado",
            "valor_pago",
            "saldo",
            "observacoes",
            "itens",
            "procedimentos",
            "total_itens",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = (
            "id",
            "arquivo_importacao",
            "arquivo_importacao_id",
            "arquivo_importacao_nome",
            "criado_em",
            "atualizado_em",
            "saldo",
        )

    @extend_schema_field(serializers.DictField(allow_null=True))
    def get_arquivo_importacao(self, obj: ContaMedica) -> dict[str, Any] | None:
        arq = obj.arquivo_importacao
        if arq is None:
            return None
        return {
            "id": str(arq.id),
            "nome_original": arq.nome_original,
            "tipo_arquivo": arq.tipo_arquivo,
            "status": arq.status,
        }

    @extend_schema_field(serializers.IntegerField())
    def get_total_itens(self, obj: ContaMedica) -> int:
        prefetched = getattr(obj, "_prefetched_objects_cache", {})
        if "itens" in prefetched:
            return len(prefetched["itens"])
        return obj.itens.count()

    def get_itens(self, obj: ContaMedica) -> list[dict]:
        """Serializa itens, filtrando por categoria quando informada no contexto.

        Aplica ordenação OPME-first por padrão (INV-10 / AC-016-03).
        """
        from django.db.models import Case, When, Value, IntegerField

        categoria = self.context.get("categoria")
        itens_qs = obj.itens.all()
        if categoria == "opme":
            itens_qs = itens_qs.filter(tipo_item=TipoItem.OPME)
        elif categoria == "demais":
            itens_qs = itens_qs.exclude(tipo_item=TipoItem.OPME)
        itens_qs = itens_qs.annotate(
            opme_first=Case(
                When(tipo_item=TipoItem.OPME, then=Value(0)),
                default=Value(1),
                output_field=IntegerField(),
            )
        ).order_by("opme_first", "linha_origem", "id")
        return ItemContaListSerializer(itens_qs, many=True, context=self.context).data


class ContaMedicaListSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(
        source="convenio.nome", read_only=True, allow_null=True, default=None
    )
    status_display = serializers.CharField(source="get_status_conta_display", read_only=True)
    saldo = serializers.DecimalField(max_digits=18, decimal_places=2, read_only=True)

    class Meta:
        model = ContaMedica
        fields = (
            "id",
            "unidade",
            "unidade_nome",
            "convenio",
            "convenio_nome",
            "numero_conta",
            "numero_guia",
            "paciente_ref",
            "data_atendimento",
            "status_conta",
            "status_display",
            "valor_apresentado",
            "valor_glosado",
            "valor_recuperado",
            "valor_pago",
            "saldo",
            "criado_em",
        )
        read_only_fields = ("id", "saldo", "criado_em")
