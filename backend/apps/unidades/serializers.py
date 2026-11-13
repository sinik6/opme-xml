from rest_framework import serializers

from .models import Convenio, Unidade


class UnidadeSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unidade
        fields = ['id', 'nome', 'cnpj', 'codigo_sus', 'endereco', 'telefone', 'email', 'ativo', 'criado_em', 'atualizado_em']
        read_only_fields = ['id', 'criado_em', 'atualizado_em']

class UnidadeListSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unidade
        fields = ['id', 'nome', 'cnpj', 'ativo']

class ConvenioSerializer(serializers.ModelSerializer):
    class Meta:
        model = Convenio
        fields = ['id', 'nome', 'registro_ans', 'cnpj', 'tipo', 'ativo', 'observacoes', 'criado_em', 'atualizado_em']
        read_only_fields = ['id', 'criado_em', 'atualizado_em']

class ConvenioListSerializer(serializers.ModelSerializer):
    class Meta:
        model = Convenio
        fields = ['id', 'nome', 'registro_ans', 'tipo', 'ativo']