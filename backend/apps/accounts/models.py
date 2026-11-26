from typing import Any, ClassVar

from django.contrib.auth.models import AbstractUser
from django.db import models
from django.utils.translation import gettext_lazy as _


class Perfil(models.TextChoices):
    ADMINISTRADOR = "administrador", _("Administrador")
    FATURAMENTO_GLOSA = "faturamento_glosa", _("Faturamento/Glosa")
    CONSULTA = "consulta", _("Consulta (somente leitura)")


def active_user_authentication_rule(user: Any) -> bool:
    """Regra de autenticação JWT: exige usuário existente com `is_active` e `ativo` verdadeiros."""
    return bool(user is not None and user.is_active and getattr(user, "ativo", True))


class Usuario(AbstractUser):
    email = models.EmailField(_("e-mail"), unique=True)
    perfil = models.CharField(
        _("perfil"),
        max_length=30,
        choices=Perfil.choices,
        default=Perfil.ADMINISTRADOR,
    )
    eh_raiz = models.BooleanField(_("usuário raiz"), default=False)
    unidades = models.ManyToManyField(
        "unidades.Unidade",
        verbose_name=_("unidades permitidas"),
        blank=True,
        related_name="usuarios",
    )
    telefone = models.CharField(_("telefone"), max_length=20, blank=True)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)

    USERNAME_FIELD = "email"
    REQUIRED_FIELDS: ClassVar[list[str]] = ["username"]

    class Meta:
        db_table = "usuarios"
        verbose_name = _("usuário")
        verbose_name_plural = _("usuários")
        ordering = ("-criado_em",)

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self._initial_ativo = self.ativo
        self._initial_is_active = self.is_active

    def __str__(self) -> str:
        return self.email

    def save(self, *args: Any, **kwargs: Any) -> None:
        if self._state.adding:
            synced = bool(self.ativo and self.is_active)
            self.ativo = synced
            self.is_active = synced
        else:
            if self.ativo != self._initial_ativo and self.is_active == self._initial_is_active:
                self.is_active = self.ativo
            elif self.is_active != self._initial_is_active and self.ativo == self._initial_ativo:
                self.ativo = self.is_active
            else:
                self.is_active = bool(self.ativo)

        update_fields = kwargs.get("update_fields")
        if update_fields is not None:
            fields_set = set(update_fields)
            if "ativo" in fields_set or "is_active" in fields_set:
                fields_set.update({"ativo", "is_active"})
                kwargs["update_fields"] = list(fields_set)

        super().save(*args, **kwargs)
        self._initial_ativo = self.ativo
        self._initial_is_active = self.is_active

    @property
    def perfil_efetivo(self) -> str:
        """Acesso pleno operacional igualitário: todos os usuários ativos têm perfil pleno."""
        return Perfil.ADMINISTRADOR

    def tem_acesso_unidade(self, unidade_id: Any) -> bool:
        if not self.ativo or not self.is_active:
            return False
        if self.perfil == Perfil.ADMINISTRADOR or getattr(self, "eh_raiz", False):
            return True
        if unidade_id is None:
            return False
        pk = getattr(unidade_id, "pk", unidade_id)
        return self.unidades.filter(id=pk).exists()

    def pode_editar(self) -> bool:
        return bool(self.ativo and self.is_active)

    def pode_importar(self) -> bool:
        return bool(self.ativo and self.is_active)
