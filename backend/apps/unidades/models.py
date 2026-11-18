from typing import Any

from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class Unidade(models.Model):
    id = models.BigAutoField(primary_key=True)
    nome = models.CharField(_("nome"), max_length=200)
    cnpj = models.CharField(_("CNPJ"), max_length=18, unique=True)
    codigo_sus = models.CharField(_("Código SUS"), max_length=20, blank=True)
    endereco = models.TextField(_("endereço"), blank=True)
    telefone = models.CharField(_("telefone"), max_length=20, blank=True)
    email = models.EmailField(_("e-mail"), blank=True)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "unidades"
        verbose_name = _("unidade")
        verbose_name_plural = _("unidades")
        ordering = ("nome",)

    def __str__(self) -> str:
        return self.nome


class Convenio(models.Model):
    id = models.BigAutoField(primary_key=True)
    nome = models.CharField(_("nome"), max_length=200)
    registro_ans = models.CharField(
        _("Registro ANS"),
        max_length=20,
        unique=True,
        null=True,
        blank=True,
    )
    cnpj = models.CharField(_("CNPJ"), max_length=18, blank=True)
    tipo = models.CharField(
        _("tipo"),
        max_length=50,
        choices=[
            ("operadora", "Operadora de Plano"),
            ("sus", "SUS"),
            ("particular", "Particular"),
            ("outro", "Outro"),
        ],
        default="operadora",
    )
    ativo = models.BooleanField(_("ativo"), default=True)
    observacoes = models.TextField(_("observações"), blank=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "convenios"
        verbose_name = _("convênio")
        verbose_name_plural = _("convênios")
        ordering = ("nome",)

    def __str__(self) -> str:
        return self.nome

    def clean(self) -> None:
        super().clean()
        if self.registro_ans is not None:
            cleaned = str(self.registro_ans).strip()
            self.registro_ans = cleaned or None

    def save(self, *args: Any, **kwargs: Any) -> None:
        if self.registro_ans is not None:
            cleaned = str(self.registro_ans).strip()
            self.registro_ans = cleaned or None
        super().save(*args, **kwargs)
