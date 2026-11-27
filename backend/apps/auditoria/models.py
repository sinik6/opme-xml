import uuid
from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _


class AuditLog(models.Model):
    """
    Log de auditoria para alterações em campos sensíveis.
    Registra: usuário, modelo, objeto, campo, valor_anterior, valor_novo, ip, user_agent, timestamp.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='audit_logs',
        verbose_name=_('usuário')
    )
    modelo = models.CharField(_('modelo'), max_length=100)  # ex: 'contas.ItemConta', 'glosas.Glosa'
    objeto_id = models.UUIDField(_('ID do objeto'))
    campo = models.CharField(_('campo alterado'), max_length=100)  # ex: 'tipo_item', 'motivo_glosa'
    valor_anterior = models.JSONField(_('valor anterior'), null=True, blank=True)
    valor_novo = models.JSONField(_('valor novo'), null=True, blank=True)
    ip = models.GenericIPAddressField(_('IP'), null=True, blank=True)
    user_agent = models.TextField(_('User Agent'), null=True, blank=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True, db_index=True)

    class Meta:
        db_table = 'auditoria_auditlog'
        verbose_name = _('log de auditoria')
        verbose_name_plural = _('logs de auditoria')
        ordering = ('-criado_em',)
        indexes = [
            models.Index(fields=['usuario', 'modelo']),
            models.Index(fields=['objeto_id']),
            models.Index(fields=['-criado_em']),
        ]

    def __str__(self):
        return f"AuditLog({self.modelo}#{self.objeto_id}.{self.campo} by {self.usuario_id})"