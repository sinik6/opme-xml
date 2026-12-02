from decimal import Decimal

from django.db.models import Count, DecimalField, ExpressionWrapper, F, Q, Sum
from django.db.models.functions import Abs, Coalesce
from rest_framework import serializers

from .models import (
    ArquivoImportacao,
    LinhaImportacaoErro,
    MapeamentoColuna,
)


class ArquivoImportacaoSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(source="convenio.nome", read_only=True, default=None)
    status_display = serializers.CharField(source="get_status_display", read_only=True)
    tipo_arquivo_display = serializers.CharField(source="get_tipo_arquivo_display", read_only=True)
    usuario_nome = serializers.CharField(source="usuario.get_full_name", read_only=True)
    owner_nome = serializers.CharField(source="owner.get_full_name", read_only=True, default="")
    progresso_percentual = serializers.SerializerMethodField()
    conferencia = serializers.SerializerMethodField()

    class Meta:
        model = ArquivoImportacao
        fields = (
            "id",
            "unidade",
            "unidade_nome",
            "convenio",
            "convenio_nome",
            "tipo_arquivo",
            "tipo_arquivo_display",
            "nome_original",
            "hash_sha256",
            "reimportacao_de",
            "tamanho_bytes",
            "status",
            "status_display",
            "total_linhas",
            "linhas_ok",
            "linhas_erro",
            "soma_valor_processado",
            "soma_valor_liberado",
            "soma_valor_glosa",
            "linhas_possivel_duplicidade",
            "linhas_agregado_opme",
            "valor_agregado_opme_glosa",
            "divergencias_codigo_operadora",
            "divergencias_rrg_soma",
            "linhas_sem_rrg",
            "linhas_sem_justificativa",
            "usuario",
            "usuario_nome",
            "owner",
            "owner_nome",
            "criado_em",
            "iniciado_em",
            "concluido_em",
            "progresso_percentual",
            "conferencia",
        )
        read_only_fields = (
            "id",
            "hash_sha256",
            "reimportacao_de",
            "tamanho_bytes",
            "status",
            "total_linhas",
            "linhas_ok",
            "linhas_erro",
            "soma_valor_processado",
            "soma_valor_liberado",
            "soma_valor_glosa",
            "linhas_possivel_duplicidade",
            "linhas_agregado_opme",
            "valor_agregado_opme_glosa",
            "divergencias_codigo_operadora",
            "divergencias_rrg_soma",
            "linhas_sem_rrg",
            "linhas_sem_justificativa",
            "usuario",
            "owner",
            "criado_em",
            "iniciado_em",
            "concluido_em",
        )

    def get_progresso_percentual(self, obj):
        return obj.progresso_percentual

    def _obter_metricas_sql(self, obj) -> dict:
        cache_attr = "_metricas_conferencia_cache"
        cached = getattr(obj, cache_attr, None)
        if cached is not None:
            return cached

        from apps.contas.models import ItemConta

        zero = Decimal("0.00")
        diff_expr = ExpressionWrapper(
            Abs(
                (Coalesce(F("valor_total"), zero) - Coalesce(F("valor_liberado"), zero))
                - Coalesce(F("valor_glosado"), zero)
            ),
            output_field=DecimalField(max_digits=18, decimal_places=2),
        )
        agg = (
            ItemConta.objects.filter(conta__arquivo_importacao=obj)
            .annotate(diff_regra=diff_expr)
            .aggregate(
                vp=Coalesce(
                    Sum("valor_total"),
                    zero,
                    output_field=DecimalField(max_digits=18, decimal_places=2),
                ),
                vl=Coalesce(
                    Sum("valor_liberado"),
                    zero,
                    output_field=DecimalField(max_digits=18, decimal_places=2),
                ),
                vg=Coalesce(
                    Sum("valor_glosado"),
                    zero,
                    output_field=DecimalField(max_digits=18, decimal_places=2),
                ),
                divergencias_regra=Count("id", filter=Q(diff_regra__gt=Decimal("0.01"))),
            )
        )
        setattr(obj, cache_attr, agg)
        return agg

    def get_conferencia(self, obj):
        banco = self._calcular_totais_banco(obj)
        divergencias = self._calcular_divergencias(obj)
        bate_valores = (
            Decimal(banco["valor_processado"]) == (obj.soma_valor_processado or Decimal("0.00"))
            and Decimal(banco["valor_liberado"]) == (obj.soma_valor_liberado or Decimal("0.00"))
            and Decimal(banco["valor_glosa"]) == (obj.soma_valor_glosa or Decimal("0.00"))
            and divergencias["regra_processado_menos_liberado_igual_glosa"] == 0
            and obj.linhas_erro == 0
        )
        return {
            "arquivo": {
                "valor_processado": f"{(obj.soma_valor_processado or Decimal('0.00')):.2f}",
                "valor_liberado": f"{(obj.soma_valor_liberado or Decimal('0.00')):.2f}",
                "valor_glosa": f"{(obj.soma_valor_glosa or Decimal('0.00')):.2f}",
            },
            "banco": banco,
            "divergencias": divergencias,
            "bate": bate_valores,
        }

    def _calcular_totais_banco(self, obj):
        agg = self._obter_metricas_sql(obj)
        return {
            "valor_processado": f"{(agg['vp'] or Decimal('0.00')):.2f}",
            "valor_liberado": f"{(agg['vl'] or Decimal('0.00')):.2f}",
            "valor_glosa": f"{(agg['vg'] or Decimal('0.00')):.2f}",
        }

    def _calcular_divergencias(self, obj):
        agg = self._obter_metricas_sql(obj)
        return {
            "regra_processado_menos_liberado_igual_glosa": int(agg["divergencias_regra"] or 0),
            "codigo_operadora": obj.divergencias_codigo_operadora,
            "rrg_soma": obj.divergencias_rrg_soma,
        }


class ArquivoImportacaoListSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(source="convenio.nome", read_only=True, default=None)
    status_display = serializers.CharField(source="get_status_display", read_only=True)
    owner_nome = serializers.CharField(source="owner.get_full_name", read_only=True, default="")
    progresso_percentual = serializers.SerializerMethodField()

    class Meta:
        model = ArquivoImportacao
        fields = (
            "id",
            "unidade",
            "unidade_nome",
            "convenio",
            "convenio_nome",
            "tipo_arquivo",
            "nome_original",
            "reimportacao_de",
            "status",
            "status_display",
            "total_linhas",
            "linhas_ok",
            "linhas_erro",
            "soma_valor_processado",
            "soma_valor_glosa",
            "owner",
            "owner_nome",
            "progresso_percentual",
            "criado_em",
        )

    def get_progresso_percentual(self, obj):
        return obj.progresso_percentual


class ImportacaoUploadSerializer(serializers.Serializer):
    file = serializers.FileField()
    unidade_id = serializers.IntegerField()
    convenio_id = serializers.IntegerField(required=False, allow_null=True)
    force = serializers.BooleanField(default=False, write_only=True)

    def validate_file(self, value):
        if not value.name.lower().endswith((".xlsx", ".xml", ".pdf")):
            raise serializers.ValidationError("Apenas arquivos .xlsx, .xml ou .pdf são permitidos.")
        if value.size > 100 * 1024 * 1024:
            raise serializers.ValidationError("Arquivo muito grande (máx. 100MB).")
        if value.name.lower().endswith(".pdf"):
            # Valida assinatura binária: extensão .pdf não basta (anti content-spoofing)
            value.seek(0)
            cabecalho = value.read(1024)
            value.seek(0)
            if not cabecalho.lstrip().startswith(b"%PDF-"):
                raise serializers.ValidationError("Arquivo .pdf inválido (assinatura %PDF ausente).")
        return value


class LinhaImportacaoErroSerializer(serializers.ModelSerializer):
    class Meta:
        model = LinhaImportacaoErro
        fields = (
            "id",
            "linha_numero",
            "coluna",
            "campo_sistema",
            "motivo",
            "valor_encontrado",
            "criado_em",
        )


class MapeamentoColunaSerializer(serializers.ModelSerializer):
    unidade_nome = serializers.CharField(source="unidade.nome", read_only=True)
    convenio_nome = serializers.CharField(source="convenio.nome", read_only=True, default=None)
    tipo_arquivo_display = serializers.CharField(source="get_tipo_arquivo_display", read_only=True)
    owner_nome = serializers.CharField(source="owner.get_full_name", read_only=True, default="")

    class Meta:
        model = MapeamentoColuna
        fields = (
            "id",
            "unidade",
            "unidade_nome",
            "convenio",
            "convenio_nome",
            "tipo_arquivo",
            "tipo_arquivo_display",
            "nome",
            "ativo",
            "owner",
            "owner_nome",
            "mapeamento",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em", "owner")

    def validate_mapeamento(self, value):
        """Garante que todos os campos obrigatórios estão mapeados."""
        if not isinstance(value, dict) or not value:
            raise serializers.ValidationError("O mapeamento deve ser um objeto JSON não vazio.")

        mapeados = set(value.values())
        faltando = []
        if "conta" not in mapeados:
            faltando.append("conta")
        if "senha" not in mapeados:
            faltando.append("senha")
        if "codigo_item" not in mapeados and "codigo_procedimento" not in mapeados:
            faltando.append("codigo_item")
        if "descricao" not in mapeados and "descricao_procedimento" not in mapeados:
            faltando.append("descricao")
        if "valor_total" not in mapeados:
            faltando.append("valor_total")

        if faltando:
            raise serializers.ValidationError(
                f"Mapeamento deve incluir campos obrigatórios: {', '.join(faltando)}"
            )
        return value
