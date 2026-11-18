from rest_framework import serializers

from .models import SinonimoBusca


class SinonimoBuscaSerializer(serializers.ModelSerializer):
    class Meta:
        model = SinonimoBusca
        fields = ('id', 'termo', 'expansao', 'ativo', 'criado_em')
        read_only_fields = ('id', 'criado_em')
