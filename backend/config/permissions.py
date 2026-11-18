from typing import Any

from rest_framework.exceptions import PermissionDenied
from rest_framework.permissions import SAFE_METHODS, BasePermission

from apps.accounts.models import Perfil


def is_active_authenticated(user: Any) -> bool:
    """Verifica se o usuário está autenticado e ativo em ambos os campos."""
    return bool(
        user
        and getattr(user, "is_authenticated", False)
        and getattr(user, "is_active", False)
        and getattr(user, "ativo", True)
    )


class IsActiveAuthenticated(BasePermission):
    """Permite acesso apenas a usuários autenticados e ativos."""

    message = "Conta de usuário inativa ou não autenticada."

    def has_permission(self, request, view) -> bool:
        return is_active_authenticated(request.user)


class IsAdminPerfil(BasePermission):
    """Permite acesso exclusivamente ao perfil ADMINISTRADOR ativo."""

    message = "Apenas administradores podem executar esta ação."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and user.perfil == Perfil.ADMINISTRADOR


class IsAdminOrReadOnly(BasePermission):
    """Leitura para usuários ativos autenticados; escrita restrita a ADMINISTRADOR."""

    message = "Apenas administradores podem alterar este recurso."

    def has_permission(self, request, view) -> bool:
        user = request.user
        if not is_active_authenticated(user):
            return False
        if request.method in SAFE_METHODS:
            return True
        return user.perfil == Perfil.ADMINISTRADOR


class IsFaturamentoOuAdmin(BasePermission):
    """Exige perfil ADMINISTRADOR ou FATURAMENTO_GLOSA (mesmo para leitura)."""

    message = "Permissão restrita aos perfis Faturamento/Glosa ou Administrador."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and user.perfil in (
            Perfil.ADMINISTRADOR,
            Perfil.FATURAMENTO_GLOSA,
        )


class IsFaturamentoOuAdminOrReadOnly(BasePermission):
    """
    SAFE_METHODS liberados para qualquer usuário autenticado ativo (incluindo CONSULTA).
    Mutações (POST, PUT, PATCH, DELETE) exigem ADMINISTRADOR ou FATURAMENTO_GLOSA.
    """

    message = "Perfil Consulta possui acesso somente leitura."

    def has_permission(self, request, view) -> bool:
        user = request.user
        if not is_active_authenticated(user):
            return False
        if request.method in SAFE_METHODS:
            return True
        return user.perfil in (Perfil.ADMINISTRADOR, Perfil.FATURAMENTO_GLOSA)


class PodeImportar(BasePermission):
    """Exige usuário ativo com permissão de importação (ADMINISTRADOR ou FATURAMENTO_GLOSA)."""

    message = "Sem permissão para importar arquivos."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and bool(user.pode_importar())


def validar_acesso_unidade(user: Any, unidade_or_id: Any) -> None:
    """
    Valida se `user` possui acesso à unidade informada (instância ou PK).
    Lança `PermissionDenied` (HTTP 403) em caso de violação anti-BOLA/IDOR.
    """
    if not is_active_authenticated(user):
        raise PermissionDenied("Usuário não autenticado ou inativo.")
    if user.perfil == Perfil.ADMINISTRADOR:
        return
    if unidade_or_id is None:
        raise PermissionDenied("Sem permissão para esta unidade.")
    unidade_id = getattr(unidade_or_id, "pk", unidade_or_id)
    if not user.tem_acesso_unidade(unidade_id):
        raise PermissionDenied("Sem permissão para esta unidade.")


def filtrar_queryset_por_unidade(queryset, user: Any, lookup: str = "unidade"):
    """Filtra um QuerySet pelas unidades permitidas do usuário (exceto ADMINISTRADOR)."""
    if not is_active_authenticated(user):
        return queryset.none()
    if user.perfil == Perfil.ADMINISTRADOR:
        return queryset
    return queryset.filter(**{f"{lookup}__in": user.unidades.all()})


class UnidadeScopedMixin:
    """Mixin opcional para ViewSets com filtro automático anti-BOLA por unidade."""

    unidade_lookup: str = "unidade"

    def get_queryset(self):
        qs = super().get_queryset()
        return filtrar_queryset_por_unidade(qs, self.request.user, self.unidade_lookup)


# Aliases para compatibilidade entre módulos
IsAdministrador = IsAdminPerfil
IsAdminProfile = IsAdminPerfil
PodeEditar = IsFaturamentoOuAdmin
filtrar_por_unidades_usuario = filtrar_queryset_por_unidade
