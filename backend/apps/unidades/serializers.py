from rest_framework import serializers

from .models import Convenio, Unidade


class UnidadeSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unidade
        fields = (
            "id",
            "nome",
            "cnpj",
            "codigo_sus",
            "endereco",
            "telefone",
            "email",
            "ativo",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")


class UnidadeListSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unidade
        fields = ("id", "nome", "cnpj", "ativo")


class ConvenioSerializer(serializers.ModelSerializer):
    registro_ans = serializers.CharField(
        max_length=20,
        required=False,
        allow_blank=True,
        allow_null=True,
    )

    class Meta:
        model = Convenio
        fields = (
            "id",
            "nome",
            "registro_ans",
            "cnpj",
            "tipo",
            "ativo",
            "observacoes",
            "criado_em",
            "atualizado_em",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em")

    def validate_registro_ans(self, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = str(value).strip()
        if not cleaned:
            return None
        qs = Convenio.objects.filter(registro_ans=cleaned)
        if self.instance is not None:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError("Já existe um convênio com este Registro ANS.")
        return cleaned


class ConvenioListSerializer(serializers.ModelSerializer):
    class Meta:
        model = Convenio
        fields = ("id", "nome", "registro_ans", "tipo", "ativo")
