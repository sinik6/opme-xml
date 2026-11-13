from django.db import models
from django.utils.translation import gettext_lazy as _


class SinonimoBusca(models.Model):
    id = models.BigAutoField(primary_key=True)
    termo = models.CharField(_('termo'), max_length=100, unique=True)
    expansao = models.CharField(_('expansão'), max_length=200)
    ativo = models.BooleanField(_('ativo'), default=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)

    class Meta:
        db_table = 'sinonimos_busca'
        verbose_name = _('sinônimo de busca')
        verbose_name_plural = _('sinônimos de busca')

    def __str__(self):
        return f"{self.termo} → {self.expansao}"