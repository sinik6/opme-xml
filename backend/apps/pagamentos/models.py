import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class Pagamento(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        'contas.ContaMedica',
        on_delete=models.CASCADE,
        related_name='pagamentos',
        verbose_name=_('conta')
    )
    data_pagamento = models.DateField(_('data do pagamento'), db_index=True)
    valor_pago = models.DecimalField(_('valor pago'), max_digits=18, decimal_places=2)
    referencia_lote = models.CharField(_('referência do lote'), max_length=100, blank=True)
    observacao = models.TextField(_('observação'), blank=True)
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='pagamentos_registrados'
    )
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'pagamentos'
        verbose_name = _('pagamento')
        verbose_name_plural = _('pagamentos')
        ordering: ClassVar[list[str]] = ['-data_pagamento', '-criado_em']
        indexes: ClassVar[list[models.Index]] = [
            models.Index(fields=['conta', 'data_pagamento']),
        ]

    def __str__(self):
        return f"Pagamento {self.valor_pago} - {self.conta.numero_conta} ({self.data_pagamento})"


class PrevisaoPagamento(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        'contas.ContaMedica',
        on_delete=models.CASCADE,
        related_name='previsoes_pagamento',
        verbose_name=_('conta')
    )
    data_prevista = models.DateField(_('data prevista'))
    valor_previsto = models.DecimalField(_('valor previsto'), max_digits=18, decimal_places=2)
    descricao = models.CharField(_('descrição'), max_length=200, blank=True)
    realizada = models.BooleanField(_('realizada'), default=False)
    pagamento_realizado = models.ForeignKey(
        Pagamento,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='previsao_origem'
    )
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)

    class Meta:
        db_table = 'previsoes_pagamento'
        verbose_name = _('previsão de pagamento')
        verbose_name_plural = _('previsões de pagamento')
        ordering: ClassVar[list[str]] = ['data_prevista']
