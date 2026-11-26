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


class IsUsuarioRaiz(BasePermission):
    """Permite acesso apenas ao usuário raiz (eh_raiz=True)."""

    message = "Apenas o usuário raiz pode gerenciar contas."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and bool(getattr(user, "eh_raiz", False))


class OwnerScopedMixin:
    """Filtra o queryset estritamente pelos artefatos do usuário logado (anti-IDOR/BOLA)."""

    owner_lookup: str = "owner"

    def get_queryset(self):
        qs = super().get_queryset()
        if not is_active_authenticated(self.request.user):
            return qs.none()
        return qs.filter(**{self.owner_lookup: self.request.user})

    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)


class IsActiveAuthenticated(BasePermission):
    """Permite acesso apenas a usuários autenticados e ativos."""

    message = "Conta de usuário inativa ou não autenticada."

    def has_permission(self, request, view) -> bool:
        return is_active_authenticated(request.user)


class IsAdminPerfil(BasePermission):
    """Permite acesso a usuários ativos com perfil administrativo pleno."""

    message = "Apenas administradores podem executar esta ação."

    def has_permission(self, request, view) -> bool:
        user = request.user
        return is_active_authenticated(user) and (
            user.perfil == Perfil.ADMINISTRADOR or getattr(user, "perfil_efetivo", None) == Perfil.ADMINISTRADOR
        )


class IsAdminOrReadOnly(BasePermission):
    """Leitura para usuários ativos autenticados; escrita com perfil pleno."""

    message = "Apenas administradores podem alterar este recurso."

    def has_permission(self, request, view) -> bool:
        user = request.user
        if not is_active_authenticated(user):
            return False
        if request.method in SAFE_METHODS:
            return True
        return user.perfil == Perfil.ADMINISTRADOR or getattr(user, "perfil_efetivo", None) == Perfil.ADMINISTRADOR


class IsFaturamentoOuAdmin(BasePermission):
    """Acesso pleno operacional aos usuários ativos."""

    message = "Permissão restrita aos perfis operacionais ativos."

    def has_permission(self, request, view) -> bool:
        return is_active_authenticated(request.user)


class IsFaturamentoOuAdminOrReadOnly(BasePermission):
    """Acesso pleno operacional aos usuários ativos (RN-015-01)."""

    message = "Acesso restrito a usuários autenticados ativos."

    def has_permission(self, request, view) -> bool:
        return is_active_authenticated(request.user)


class PodeImportar(BasePermission):
    """Exige usuário ativo com permissão de importação (acesso pleno ativo)."""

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
