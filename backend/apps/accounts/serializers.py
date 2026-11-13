from django.contrib.auth.password_validation import validate_password
from rest_framework import serializers

from .models import Perfil, Usuario


class UsuarioSerializer(serializers.ModelSerializer):
    unidades_nomes = serializers.SerializerMethodField()
    perfil_display = serializers.CharField(source='get_perfil_display', read_only=True)

    class Meta:
        model = Usuario
        fields = [
            'id', 'username', 'email', 'first_name', 'last_name',
            'perfil', 'perfil_display', 'unidades', 'unidades_nomes',
            'telefone', 'ativo', 'criado_em', 'atualizado_em',
            'last_login', 'date_joined',
        ]
        read_only_fields = ['id', 'criado_em', 'atualizado_em', 'last_login', 'date_joined']

    def get_unidades_nomes(self, obj):
        return list(obj.unidades.values_list('nome', flat=True))

class UsuarioCreateSerializer(serializers.ModelSerializer):
    password = serializers.CharField(
        write_only=True,
        required=True,
        validators=[validate_password],
        style={'input_type': 'password'}
    )
    password_confirm = serializers.CharField(write_only=True, style={'input_type': 'password'})

    class Meta:
        model = Usuario
        fields = ['username', 'email', 'first_name', 'last_name', 'perfil', 'unidades', 'telefone', 'password', 'password_confirm']

    def validate(self, data):
        if data['password'] != data['password_confirm']:
            raise serializers.ValidationError({"password_confirm": "As senhas não conferem."})
        return data

    def create(self, validated_data):
        validated_data.pop('password_confirm')
        password = validated_data.pop('password')
        user = Usuario.objects.create(**validated_data)
        user.set_password(password)
        user.save()
        return user

class UsuarioUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Usuario
        fields = ['first_name', 'last_name', 'perfil', 'unidades', 'telefone', 'ativo']

class ChangePasswordSerializer(serializers.Serializer):
    old_password = serializers.CharField(required=True, style={'input_type': 'password'})
    new_password = serializers.CharField(required=True, style={'input_type': 'password'}, validators=[validate_password])
    new_password_confirm = serializers.CharField(required=True, style={'input_type': 'password'})

    def validate(self, data):
        if data['new_password'] != data['new_password_confirm']:
            raise serializers.ValidationError({"new_password_confirm": "As novas senhas não conferem."})
        return data

class MeSerializer(serializers.ModelSerializer):
    unidades_nomes = serializers.SerializerMethodField()
    perfil_display = serializers.CharField(source='get_perfil_display', read_only=True)
    permissoes = serializers.SerializerMethodField()

    class Meta:
        model = Usuario
        fields = ['id', 'username', 'email', 'first_name', 'last_name', 'perfil', 'perfil_display', 'unidades', 'unidades_nomes', 'telefone', 'permissoes']

    def get_unidades_nomes(self, obj):
        return list(obj.unidades.values_list('nome', flat=True))

    def get_permissoes(self, obj):
        return {
            'pode_editar': obj.pode_editar(),
            'pode_importar': obj.pode_importar(),
            'is_admin': obj.perfil == Perfil.ADMINISTRADOR,
        }