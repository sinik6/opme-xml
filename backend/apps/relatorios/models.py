import uuid

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _


class TipoRelatorio(models.TextChoices):
    CONTAS_MEDICAS = 'contas_medicas', _('Contas Médicas')
    ITENS_GLOSADOS = 'itens_glosados', _('Itens Glosados')
    OPME_PROCEDIMENTO = 'opme_procedimento', _('OPME por Procedimento')
    GLOSA_MOTIVO = 'glosa_motivo', _('Glosa por Motivo')
    GLOSA_CONVENIO_UNIDADE = 'glosa_convenio_unidade', _('Glosa por Convênio/Unidade')
    RECUPERACAO_GLOSA = 'recuperacao_glosa', _('Recuperação de Glosa')
    RECEBIMENTOS = 'recebimentos', _('Recebimentos SERVIR')
    ITENS_CLASSIFICAR = 'itens_classificar', _('Itens a Classificar')
    ERROS_IMPORTACAO = 'erros_importacao', _('Erros de Importação')

class FormatoExportacao(models.TextChoices):
    XLSX = 'xlsx', _('XLSX')
    CSV = 'csv', _('CSV')
    PDF = 'pdf', _('PDF')

class RelatorioExportacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    tipo = models.CharField(_('tipo'), max_length=30, choices=TipoRelatorio.choices)
    formato = models.CharField(_('formato'), max_length=10, choices=FormatoExportacao.choices)
    filtros = models.JSONField(_('filtros aplicados'), default=dict)
    unidade = models.ForeignKey(
        'unidades.Unidade',
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        verbose_name=_('unidade')
    )
    arquivo = models.FileField(_('arquivo gerado'), upload_to='relatorios/%Y/%m/', null=True, blank=True)
    status = models.CharField(_('status'), max_length=20, choices=[
        ('pendente', 'Pendente'),
        ('processando', 'Processando'),
        ('concluido', 'Concluído'),
        ('erro', 'Erro'),
    ], default='pendente')
    erro_mensagem = models.TextField(_('mensagem de erro'), blank=True)
    total_registros = models.PositiveIntegerField(_('total de registros'), default=0)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name='relatorios_exportados',
        verbose_name=_('proprietário')
    )
    solicitado_por = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='relatorios_solicitados'
    )
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    concluido_em = models.DateTimeField(_('concluído em'), null=True, blank=True)

    class Meta:
        db_table = 'relatorios_exportacao'
        verbose_name = _('relatório de exportação')
        verbose_name_plural = _('relatórios de exportação')
        ordering = ['-criado_em']  # noqa: RUF012

    def save(self, *args, **kwargs):
        if not self.owner and self.solicitado_por:
            self.owner = self.solicitado_por
        elif not self.solicitado_por and self.owner:
            self.solicitado_por = self.owner
        super().save(*args, **kwargs)

    def __str__(self):
        return f"{self.get_tipo_display()} ({self.formato.upper()}) - {self.criado_em:%d/%m/%Y %H:%M}"


class FiltroSalvo(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    nome = models.CharField(_('nome'), max_length=100)
    descricao = models.TextField(_('descrição'), blank=True)
    endpoint = models.CharField(_('endpoint'), max_length=100)
    parametros = models.JSONField(_('parâmetros'))
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='filtros_salvos'
    )
    compartilhado = models.BooleanField(_('compartilhado'), default=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='filtros_salvos_owner',
        verbose_name=_('proprietário')
    )
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)

    class Meta:
        db_table = 'filtros_salvos'
        verbose_name = _('filtro salvo')
        verbose_name_plural = _('filtros salvos')
        ordering = ['-criado_em']  # noqa: RUF012

    def __str__(self):
        return self.nome