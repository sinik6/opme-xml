from django.contrib.auth.password_validation import validate_password
from django.db import transaction
from rest_framework import serializers
from rest_framework.exceptions import AuthenticationFailed
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.serializers import (
    TokenObtainPairSerializer,
    TokenRefreshSerializer,
)
from rest_framework_simplejwt.settings import api_settings
from rest_framework_simplejwt.tokens import RefreshToken

from .models import Perfil, Usuario, active_user_authentication_rule

FORBIDDEN_ME_FIELDS: frozenset[str] = frozenset(
    {
        "perfil",
        "unidades",
        "ativo",
        "is_active",
        "is_staff",
        "is_superuser",
        "groups",
        "user_permissions",
        "password",
    }
)


class UsuarioSerializer(serializers.ModelSerializer):
    unidades_nomes = serializers.SerializerMethodField()
    perfil_display = serializers.CharField(source="get_perfil_display", read_only=True)

    class Meta:
        model = Usuario
        fields = (
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "perfil",
            "perfil_display",
            "unidades",
            "unidades_nomes",
            "telefone",
            "ativo",
            "criado_em",
            "atualizado_em",
            "last_login",
            "date_joined",
        )
        read_only_fields = ("id", "criado_em", "atualizado_em", "last_login", "date_joined")

    def get_unidades_nomes(self, obj: Usuario) -> list[str]:
        return [u.nome for u in obj.unidades.all()]


class UsuarioCreateSerializer(serializers.ModelSerializer):
    password = serializers.CharField(
        write_only=True,
        required=True,
        validators=[validate_password],
        style={"input_type": "password"},
    )
    password_confirm = serializers.CharField(
        write_only=True,
        required=True,
        style={"input_type": "password"},
    )

    class Meta:
        model = Usuario
        fields = (
            "username",
            "email",
            "first_name",
            "last_name",
            "perfil",
            "unidades",
            "telefone",
            "password",
            "password_confirm",
        )

    def validate(self, data):
        if data["password"] != data["password_confirm"]:
            raise serializers.ValidationError({"password_confirm": "As senhas não conferem."})
        return data

    @transaction.atomic
    def create(self, validated_data):
        validated_data.pop("password_confirm", None)
        password = validated_data.pop("password")
        unidades = validated_data.pop("unidades", [])
        user = Usuario.objects.create_user(password=password, **validated_data)
        if unidades:
            user.unidades.set(unidades)
        return user


class UsuarioUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Usuario
        fields = ("first_name", "last_name", "perfil", "unidades", "telefone", "ativo")

    @transaction.atomic
    def update(self, instance: Usuario, validated_data):
        unidades = validated_data.pop("unidades", None)
        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        instance.save()
        if unidades is not None:
            instance.unidades.set(unidades)
        return instance


class MeUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Usuario
        fields = ("first_name", "last_name", "telefone")


class ChangePasswordSerializer(serializers.Serializer):
    old_password = serializers.CharField(required=True, style={"input_type": "password"})
    new_password = serializers.CharField(
        required=True,
        style={"input_type": "password"},
        validators=[validate_password],
    )
    new_password_confirm = serializers.CharField(required=True, style={"input_type": "password"})

    def validate(self, data):
        if data["new_password"] != data["new_password_confirm"]:
            raise serializers.ValidationError(
                {"new_password_confirm": "As novas senhas não conferem."}
            )
        return data


class MeSerializer(serializers.ModelSerializer):
    unidades_nomes = serializers.SerializerMethodField()
    perfil_display = serializers.CharField(source="get_perfil_display", read_only=True)
    permissoes = serializers.SerializerMethodField()

    class Meta:
        model = Usuario
        fields = (
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "perfil",
            "perfil_display",
            "unidades",
            "unidades_nomes",
            "telefone",
            "permissoes",
        )

    def get_unidades_nomes(self, obj: Usuario) -> list[str]:
        return list(obj.unidades.values_list("nome", flat=True))

    def get_permissoes(self, obj: Usuario) -> dict[str, bool]:
        return {
            "pode_editar": obj.pode_editar(),
            "pode_importar": obj.pode_importar(),
            "is_admin": obj.perfil == Perfil.ADMINISTRADOR,
        }


class CustomTokenObtainPairSerializer(TokenObtainPairSerializer):
    def validate(self, attrs):
        data = super().validate(attrs)
        if not active_user_authentication_rule(self.user):
            raise AuthenticationFailed(
                "Conta de usuário inativa.",
                "no_active_account",
            )
        return data


class CustomTokenRefreshSerializer(TokenRefreshSerializer):
    def validate(self, attrs):
        try:
            refresh = self.token_class(attrs["refresh"])
        except TokenError as exc:
            raise AuthenticationFailed(
                "Token inválido ou expirado.",
                "token_not_valid",
            ) from exc

        user_id = refresh.payload.get(api_settings.USER_ID_CLAIM)
        if user_id is None:
            raise AuthenticationFailed("Token inválido.", "token_not_valid")

        try:
            user = Usuario.objects.get(**{api_settings.USER_ID_FIELD: user_id})
        except Usuario.DoesNotExist as exc:
            raise AuthenticationFailed(
                "Conta de usuário não encontrada.",
                "no_active_account",
            ) from exc

        if not active_user_authentication_rule(user):
            raise AuthenticationFailed(
                "Conta de usuário inativa.",
                "no_active_account",
            )

        return super().validate(attrs)


class LogoutSerializer(serializers.Serializer):
    refresh = serializers.CharField(required=True)

    def save(self, **kwargs) -> None:
        raw_token = self.validated_data["refresh"]
        try:
            token = RefreshToken(raw_token)
            token.blacklist()
        except TokenError as exc:
            raise serializers.ValidationError(
                {"refresh": ["Token inválido ou expirado."]}
            ) from exc
