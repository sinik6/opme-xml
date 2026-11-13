import uuid

from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class TipoItem(models.TextChoices):
    OPME = 'opme', _('OPME')
    MEDICAMENTO = 'medicamento', _('Medicamento')
    MATERIAL_COMUM = 'material_comum', _('Material Médico Comum')
    TAXA_DIARIA = 'taxa_diaria', _('Taxa/Diária')
    AGREGADO_MAT_MED_OPME = 'agregado_mat_med_opme', _('Agregado MAT/MED/OPME')
    OUTRO = 'outro', _('Outro')

class TipoRegra(models.TextChoices):
    PREFIXO_CODIGO = 'prefixo_codigo', _('Prefixo de Código')
    TABELA = 'tabela', _('Tabela (TUSS/TNUMM/CBHPM)')
    PALAVRA_CHAVE = 'palavra_chave', _('Palavra-chave')
    REGEX = 'regex', _('Regex')
    REGISTRO_ANVISA = 'registro_anvisa', _('Registro ANVISA')
    CODIGO_EXATO = 'codigo_exato', _('Código Exato')

class CatalogoItem(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo = models.CharField(_('código'), max_length=50, unique=True, db_index=True)
    descricao_padrao = models.CharField(_('descrição padrão'), max_length=500)
    descricao_normalizada = models.CharField(_('descrição normalizada'), max_length=500, db_index=True)
    tipo_item = models.CharField(
        _('tipo do item'),
        max_length=30,
        choices=TipoItem.choices,
        default=TipoItem.OUTRO
    )
    eh_opme = models.BooleanField(_('é OPME'), default=False)
    registro_anvisa = models.CharField(_('registro ANVISA'), max_length=50, blank=True, db_index=True)
    fabricante = models.CharField(_('fabricante'), max_length=200, blank=True)
    sinonimos = models.JSONField(_('sinônimos/abreviações'), default=list, blank=True)
    ativo = models.BooleanField(_('ativo'), default=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'catalogo_itens'
        verbose_name = _('item do catálogo')
        verbose_name_plural = _('itens do catálogo')
        ordering = ['codigo']
        indexes = [
            models.Index(fields=['tipo_item', 'ativo']),
            models.Index(fields=['fabricante']),
        ]

    def __str__(self):
        return f"{self.codigo} - {self.descricao_padrao[:50]}"


class RegraClassificacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    tipo_regra = models.CharField(
        _('tipo de regra'),
        max_length=20,
        choices=TipoRegra.choices
    )
    padrao = models.CharField(_('padrão'), max_length=500)
    tipo_resultado = models.CharField(
        _('tipo resultado'),
        max_length=30,
        choices=TipoItem.choices
    )
    prioridade = models.PositiveIntegerField(_('prioridade'), default=0)
    ativo = models.BooleanField(_('ativo'), default=True)
    descricao = models.CharField(_('descrição'), max_length=200, blank=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'regras_classificacao'
        verbose_name = _('regra de classificação')
        verbose_name_plural = _('regras de classificação')
        ordering = ['-prioridade', 'tipo_regra']
        indexes = [
            models.Index(fields=['tipo_regra', 'ativo']),
        ]

    def __str__(self):
        return f"{self.get_tipo_regra_display()}: {self.padrao} → {self.tipo_resultado}"


class ClassificacaoAprendida(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo_item = models.CharField(_('código do item'), max_length=50, db_index=True)
    descricao_normalizada = models.CharField(_('descrição normalizada'), max_length=500, db_index=True)
    tipo_item = models.CharField(
        _('tipo do item'),
        max_length=30,
        choices=TipoItem.choices
    )
    origem = models.CharField(_('origem'), max_length=50, choices=[
        ('manual', 'Correção Manual'),
        ('regra_criada', 'Regra Criada Automaticamente'),
    ])
    contador_usos = models.PositiveIntegerField(_('vezes aplicada'), default=1)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)

    class Meta:
        db_table = 'classificacoes_aprendidas'
        verbose_name = _('classificação aprendida')
        verbose_name_plural = _('classificações aprendidas')
        unique_together = [['codigo_item', 'descricao_normalizada', 'tipo_item']]
        indexes = [
            models.Index(fields=['codigo_item', 'tipo_item']),
        ]

    def __str__(self):
        return f"{self.codigo_item} → {self.tipo_item} ({self.origem})"