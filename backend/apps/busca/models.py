from django.db import models
from django.utils.translation import gettext_lazy as _


class SinonimoBusca(models.Model):
    id = models.BigAutoField(primary_key=True)
    termo = models.CharField(_("termo"), max_length=100, unique=True)
    expansao = models.CharField(_("expansão"), max_length=200)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)

    class Meta:
        db_table = "sinonimos_busca"
        verbose_name = _("sinônimo de busca")
        verbose_name_plural = _("sinônimos de busca")

    def __str__(self) -> str:
        return f"{self.termo} → {self.expansao}"


class IndiceBusca(models.Model):
    id = models.BigAutoField(primary_key=True)
    entidade_tipo = models.CharField(_("tipo da entidade"), max_length=50)
    entidade_id = models.UUIDField(_("ID da entidade"))
    texto_indexado = models.TextField(_("texto indexado"))
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)

    class Meta:
        db_table = "indices_busca"
        verbose_name = _("índice de busca")
        verbose_name_plural = _("índices de busca")
        indexes = [  # noqa: RUF012
            models.Index(fields=["entidade_tipo", "entidade_id"]),
        ]

    def __str__(self) -> str:
        return f"{self.entidade_tipo}:{self.entidade_id}"
