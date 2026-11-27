import re
import unicodedata
import uuid
from decimal import Decimal
from typing import ClassVar

from django.contrib.postgres.indexes import GinIndex
from django.contrib.postgres.search import SearchVectorField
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

class ClassificacaoOrigem(models.TextChoices):
    CATALOGO = 'catalogo', _('Catálogo Mestre')
    REGRA_TABELA = 'regra_tabela', _('Regra por Tabela/Faixa')
    REGRA_ANVISA = 'regra_anvisa', _('Registro ANVISA')
    REGRA_PALAVRA_CHAVE = 'regra_palavra_chave', _('Palavra-chave/Regex')
    REGRA_SIMILARIDADE = 'regra_similaridade', _('Similaridade Textual')
    MANUAL = 'manual', _('Classificação Manual')
    REGRA_CODIGO_AGREGADO = 'regra_codigo_agregado', _('Código de Agregado')
    REGRA_CODIGO_INTERNO = 'regra_codigo_interno', _('Código Interno')
    REGRA_CODIGO_PROCEDIMENTO = 'regra_codigo_procedimento', _('Código de Procedimento')
    NAO_CLASSIFICADO = 'nao_classificado', _('Não Classificado')

class StatusConta(models.TextChoices):
    RECEBIDA = 'recebida', _('Recebida')
    PROCESSADA = 'processada', _('Processada')
    COM_GLOSA = 'com_glosa', _('Com Glosa')
    EM_RECURSO = 'em_recurso', _('Em Recurso')
    QUITADA = 'quitada', _('Quitada')
    CANCELADA = 'cancelada', _('Cancelada')

class ContaMedica(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    unidade = models.ForeignKey(
        'unidades.Unidade',
        on_delete=models.PROTECT,
        related_name='contas',
        verbose_name=_('unidade')
    )
    convenio = models.ForeignKey(
        'unidades.Convenio',
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='contas',
        verbose_name=_('convênio')
    )
    arquivo_importacao = models.ForeignKey(
        'importacao.ArquivoImportacao',
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='contas',
        verbose_name=_('arquivo de importação')
    )
    numero_conta = models.CharField(_('número da conta'), max_length=50)
    numero_guia = models.CharField(_('número da guia/senha'), max_length=50)
    paciente_ref = models.CharField(_('referência do paciente (hash)'), max_length=64)
    data_atendimento = models.DateField(_('data de atendimento'), null=True, blank=True)
    data_internacao = models.DateField(_('data de internação'), null=True, blank=True)
    data_alta = models.DateField(_('data de alta'), null=True, blank=True)
    data_envio = models.DateField(_('data de envio'), null=True, blank=True)
    competencia = models.CharField(_('competência (MM/AAAA)'), max_length=7, blank=True, db_index=True)
    referencia_recebimento = models.CharField(
        _('referência de recebimento (MM/AAAA)'), max_length=7, blank=True, null=True, db_index=True
    )
    status_conta = models.CharField(
        _('status da conta'),
        max_length=20,
        choices=StatusConta.choices,
        default=StatusConta.RECEBIDA
    )
    valor_apresentado = models.DecimalField(_('valor apresentado'), max_digits=18, decimal_places=2, default=0)
    valor_glosado = models.DecimalField(_('valor glosado'), max_digits=18, decimal_places=2, default=0)
    valor_recuperado = models.DecimalField(_('valor recuperado'), max_digits=18, decimal_places=2, default=0)
    valor_pago = models.DecimalField(_('valor pago'), max_digits=18, decimal_places=2, default=0)
    observacoes = models.TextField(_('observações'), blank=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'contas_medicas'
        verbose_name = _('conta médica')
        verbose_name_plural = _('contas médicas')
        ordering: ClassVar[list[str]] = ['-data_atendimento', '-criado_em']
        constraints = (
            models.UniqueConstraint(
                fields=['unidade', 'convenio', 'numero_conta', 'numero_guia'],
                nulls_distinct=False,
                name='unique_conta_por_unidade_convenio',
            ),
        )
        indexes = (
            models.Index(fields=['unidade', 'convenio', 'data_atendimento']),
            models.Index(fields=['status_conta']),
            models.Index(fields=['numero_conta']),
        )

    def __str__(self):
        return f"{self.numero_conta}/{self.numero_guia} ({self.unidade.nome})"

    @property
    def saldo(self):
        apresentado = self.valor_apresentado if self.valor_apresentado is not None else Decimal('0.00')
        glosado = self.valor_glosado if self.valor_glosado is not None else Decimal('0.00')
        recuperado = self.valor_recuperado if self.valor_recuperado is not None else Decimal('0.00')
        pago = self.valor_pago if self.valor_pago is not None else Decimal('0.00')
        return apresentado - glosado + recuperado - pago

    def recalcular_totais(self):
        from django.db.models import Sum
        agg = self.itens.aggregate(
            apresentado=Sum('valor_total'),
            glosado=Sum('valor_glosado'),
            recuperado=Sum('valor_recuperado'),
        )
        self.valor_apresentado = agg['apresentado'] or Decimal('0.00')
        self.valor_glosado = agg['glosado'] or Decimal('0.00')
        self.valor_recuperado = agg['recuperado'] or Decimal('0.00')
        update_fields = ['valor_apresentado', 'valor_glosado', 'valor_recuperado', 'atualizado_em']
        if self.status_conta in (StatusConta.RECEBIDA, StatusConta.PROCESSADA, StatusConta.COM_GLOSA):
            self.status_conta = StatusConta.COM_GLOSA if self.valor_glosado > Decimal('0.00') else StatusConta.PROCESSADA
            update_fields.append('status_conta')
        self.save(update_fields=update_fields)


class Procedimento(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        ContaMedica,
        on_delete=models.CASCADE,
        related_name='procedimentos',
        verbose_name=_('conta')
    )
    codigo_tuss = models.CharField(_('código TUSS'), max_length=20)
    descricao = models.CharField(_('descrição'), max_length=500)
    data_realizacao = models.DateField(_('data de realização'), null=True, blank=True)
    medico_ref = models.CharField(_('médico (ref)'), max_length=64, blank=True)
    valor = models.DecimalField(_('valor'), max_digits=18, decimal_places=2, default=0)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'procedimentos'
        verbose_name = _('procedimento')
        verbose_name_plural = _('procedimentos')
        ordering: ClassVar[list[str]] = ['data_realizacao', 'codigo_tuss']
        indexes = (
            models.Index(fields=['conta', 'codigo_tuss']),
        )

    def __str__(self):
        return f"{self.codigo_tuss} - {self.descricao}"


class ItemConta(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        ContaMedica,
        on_delete=models.CASCADE,
        related_name='itens',
        verbose_name=_('conta')
    )
    procedimento = models.ForeignKey(
        Procedimento,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='itens',
        verbose_name=_('procedimento')
    )
    linha_origem = models.PositiveIntegerField(_('linha de origem no arquivo'), default=1)
    dados_brutos = models.JSONField(_('dados brutos da linha'), default=dict, blank=True)
    
    codigo_tabela = models.CharField(_('código da tabela'), max_length=20, default='TUSS')
    codigo_item = models.CharField(_('código do item'), max_length=50)
    descricao = models.CharField(_('descrição'), max_length=500)
    descricao_normalizada = models.CharField(_('descrição normalizada'), max_length=500, db_index=True)
    
    tipo_item = models.CharField(
        _('tipo do item'),
        max_length=30,
        choices=TipoItem.choices,
        default=TipoItem.OUTRO,
        db_index=True
    )
    
    classificacao_origem = models.CharField(
        _('origem da classificação'),
        max_length=30,
        choices=ClassificacaoOrigem.choices,
        default=ClassificacaoOrigem.NAO_CLASSIFICADO
    )
    classificacao_score = models.PositiveSmallIntegerField(_('score de classificação'), default=0)
    classificacao_motivo = models.TextField(_('motivo da classificação'), blank=True)
    
    registro_anvisa = models.CharField(_('registro ANVISA'), max_length=50, blank=True, db_index=True)
    lote = models.CharField(_('lote'), max_length=50, blank=True)
    fabricante = models.CharField(_('fabricante'), max_length=200, blank=True)
    
    quantidade = models.DecimalField(_('quantidade'), max_digits=10, decimal_places=3, default=1)
    valor_unitario = models.DecimalField(_('valor unitário'), max_digits=18, decimal_places=2, default=0)
    valor_total = models.DecimalField(_('valor total'), max_digits=18, decimal_places=2, default=0)
    valor_liberado = models.DecimalField(_('valor liberado'), max_digits=18, decimal_places=2, default=0)
    valor_glosado = models.DecimalField(_('valor glosado'), max_digits=18, decimal_places=2, default=0)
    valor_recuperado = models.DecimalField(_('valor recuperado'), max_digits=18, decimal_places=2, default=0)
    
    data_utilizacao = models.DateField(_('data de utilização'), null=True, blank=True, db_index=True)
    
    possivel_duplicidade = models.BooleanField(_('possível duplicidade'), default=False)
    ordem_repeticao = models.PositiveIntegerField(_('ordem de repetição'), default=1)
    
    valor_rrg = models.DecimalField(_('valor RRG'), max_digits=18, decimal_places=2, null=True, blank=True)
    valor_mantido = models.DecimalField(_('valor mantido'), max_digits=18, decimal_places=2, null=True, blank=True)
    codigo_operadora = models.CharField(_('código operadora'), max_length=100, blank=True)
    motivo_glosa = models.CharField(_('motivo da glosa'), max_length=500, blank=True)
    justificativa = models.TextField(_('justificativa'), blank=True, null=True)
    search_vector = SearchVectorField(null=True, blank=True)
    
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)
    history = HistoricalRecords(excluded_fields=['search_vector'])

    class Meta:
        db_table = 'itens_conta'
        verbose_name = _('item da conta')
        verbose_name_plural = _('itens da conta')
        ordering: ClassVar[list[str]] = ['conta', 'linha_origem']
        indexes = (
            models.Index(fields=['conta', 'tipo_item']),
            models.Index(fields=['data_utilizacao']),
            models.Index(fields=['codigo_item']),
            models.Index(fields=['registro_anvisa']),
            models.Index(fields=['fabricante']),
            models.Index(fields=['possivel_duplicidade']),
            models.Index(fields=['tipo_item', 'classificacao_origem']),
            GinIndex(fields=['search_vector'], name='idx_itens_conta_search_vec'),
        )

    def __str__(self):
        return f"{self.codigo_item} - {self.descricao[:50]}"

    @property
    def glosa_liquida(self):
        glosado = self.valor_glosado if self.valor_glosado is not None else Decimal('0.00')
        recuperado = self.valor_recuperado if self.valor_recuperado is not None else Decimal('0.00')
        return glosado - recuperado

    def save(self, *args, **kwargs):
        if not self.descricao_normalizada and self.descricao:
            self.descricao_normalizada = self.normalizar_descricao(self.descricao)
        super().save(*args, **kwargs)

    @staticmethod
    def normalizar_descricao(desc: str) -> str:
        if not desc:
            return ''
        texto = unicodedata.normalize('NFD', str(desc).upper())
        texto = ''.join(c for c in texto if unicodedata.category(c) != 'Mn')
        texto = re.sub(r'[^\w\s]', ' ', texto)
        texto = re.sub(r'\s+', ' ', texto)
        return texto.strip()

    _normalizar_descricao = normalizar_descricao