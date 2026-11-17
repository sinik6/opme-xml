import uuid
from decimal import Decimal

from django.conf import settings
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


class OrigemClassificacao(models.TextChoices):
    CATALOGO = 'catalogo', _('Catálogo Mestre')
    REGEX = 'regex', _('Regex/Palavras-chave')
    SIMILARIDADE = 'similaridade', _('Similaridade Textual')
    MANUAL = 'manual', _('Classificação Manual')
    REGRA_CODIGO_AGREGADO = 'regra_codigo_agregado', _('Código de Agregado')
    REGRA_CODIGO_INTERNO = 'regra_codigo_interno', _('Código Interno')
    REGRA_CODIGO_PROCEDIMENTO = 'regra_codigo_procedimento', _('Código de Procedimento')
    REGRA_TABELA = 'regra_tabela', _('Regra por Tabela')
    NAO_CLASSIFICADO = 'nao_classificado', _('Não Classificado')


class StatusRevisao(models.TextChoices):
    PENDENTE = 'pendente', _('Pendente')
    EM_ANALISE = 'em_analise', _('Em Análise')
    CONCLUIDO = 'concluido', _('Concluído')
    REJEITADO = 'rejeitado', _('Rejeitado')


class CatalogoOPME(models.Model):
    """
    Catálogo mestre de OPMEs baseado na tabela TUSS oficial da ANS.
    Cada item tem código TUSS único, descrição, tipo e palavras-chave para regex.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo_tuss = models.CharField(_('código TUSS'), max_length=20, unique=True, db_index=True)
    descricao = models.TextField(_('descrição'))
    descricao_normalizada = models.CharField(_('descrição normalizada'), max_length=500, db_index=True)
    tipo = models.CharField(
        _('tipo'),
        max_length=30,
        choices=TipoItem.choices,
        default=TipoItem.OUTRO
    )
    eh_opme = models.BooleanField(_('é OPME'), default=False)
    palavras_chave = models.JSONField(_('palavras-chave/regex extras'), default=list, blank=True)
    # Embedding vetor para busca semântica (pgvector)
    embedding = models.JSONField(_('embedding vetor'), blank=True, null=True)
    # Vigência do catálogo
    vigencia_inicio = models.DateField(_('vigência início'))
    vigencia_fim = models.DateField(_('vigência fim'), null=True, blank=True)
    ativo = models.BooleanField(_('ativo'), default=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'catalogo_opme'
        verbose_name = _('item do catálogo OPME')
        verbose_name_plural = _('itens do catálogo OPME')
        ordering = ['codigo_tuss']
        indexes = [
            models.Index(fields=['tipo', 'ativo']),
            models.Index(fields=['vigencia_inicio', 'vigencia_fim']),
            models.Index(fields=['descricao_normalizada']),
        ]

    def __str__(self):
        return f"{self.codigo_tuss} - {self.descricao[:60]}"

    def save(self, *args, **kwargs):
        if not self.descricao_normalizada and self.descricao:
            self.descricao_normalizada = self._normalizar_descricao(self.descricao)
        super().save(*args, **kwargs)

    @staticmethod
    def _normalizar_descricao(desc: str) -> str:
        import unicodedata
        import re
        if not desc:
            return ''
        desc = desc.upper()
        desc = unicodedata.normalize('NFD', desc)
        desc = ''.join(c for c in desc if unicodedata.category(c) != 'Mn')
        desc = re.sub(r'[^\w\s]', ' ', desc)
        desc = re.sub(r'\s+', ' ', desc)
        return desc.strip()

    def esta_vigente(self, data_referencia=None):
        """Verifica se o catálogo está vigente na data de referência."""
        from datetime import date
        if data_referencia is None:
            data_referencia = date.today()
        return (
            self.ativo
            and self.vigencia_inicio <= data_referencia
            and (self.vigencia_fim is None or self.vigencia_fim >= data_referencia)
        )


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

    def incrementar_uso(self):
        """Incrementa contador de usos."""
        self.contador_usos = models.F('contador_usos') + 1
        self.save(update_fields=['contador_usos', 'atualizado_em'])


class ClassificacaoRevisao(models.Model):
    """
    Fila de revisão humana para itens com score < 50 ou conflitos.
    Registra todas as evidências e a decisão final do revisor.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    item_conta = models.ForeignKey(
        'contas.ItemConta',
        on_delete=models.CASCADE,
        related_name='classificacoes_revisao',
        verbose_name=_('item da conta')
    )
    # Dados do item para referência rápida (denormalizado)
    codigo_item = models.CharField(_('código do item'), max_length=50, db_index=True)
    descricao = models.TextField(_('descrição'))
    descricao_normalizada = models.CharField(_('descrição normalizada'), max_length=500, db_index=True)
    codigo_tabela = models.CharField(_('código da tabela'), max_length=10)
    # Evidências
    catalogo_match = models.ForeignKey(
        CatalogoOPME,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='revisoes',
        verbose_name=_('match catálogo')
    )
    regex_matches = models.JSONField(_('matches regex'), default=list)
    similaridade_score = models.DecimalField(
        _('score similaridade'), max_digits=5, decimal_places=2, null=True, blank=True
    )
    similaridade_top3 = models.JSONField(_('top 3 similaridades'), default=dict)
    # Decisão
    score_final = models.PositiveSmallIntegerField(_('score final'), default=0)
    tipo_sugerido = models.CharField(
        _('tipo sugerido'), max_length=30, choices=TipoItem.choices, default=TipoItem.OUTRO
    )
    tipo_confirmado = models.CharField(
        _('tipo confirmado'), max_length=30, choices=TipoItem.choices, null=True, blank=True
    )
    usuario_revisor = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='revisoes_classificacao',
        verbose_name=_('usuário revisor')
    )
    status = models.CharField(
        _('status'),
        max_length=20,
        choices=StatusRevisao.choices,
        default=StatusRevisao.PENDENTE
    )
    classificacao_origem = models.CharField(
        _('origem da classificação'),
        max_length=30,
        choices=OrigemClassificacao.choices,
        default=OrigemClassificacao.NAO_CLASSIFICADO
    )
    score_breakdown = models.JSONField(_('breakdown do score'), default=dict)
    observacao_revisor = models.TextField(_('observação do revisor'), blank=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    revisado_em = models.DateTimeField(_('revisado em'), null=True, blank=True)
    history = HistoricalRecords()

    class Meta:
        db_table = 'classificacoes_revisao'
        verbose_name = _('classificação para revisão')
        verbose_name_plural = _('classificações para revisão')
        ordering = ['-criado_em']
        indexes = [
            models.Index(fields=['status', 'score_final']),
            models.Index(fields=['usuario_revisor', 'status']),
            models.Index(fields=['codigo_item', 'tipo_sugerido']),
        ]

    def __str__(self):
        return f"Revisão {self.codigo_item} → {self.tipo_sugerido} ({self.score_final})"

    def confirmar(self, usuario, tipo_confirmado, observacao=''):
        """Confirma a classificação pelo revisor."""
        from django.utils import timezone
        self.tipo_confirmado = tipo_confirmado
        self.usuario_revisor = usuario
        self.status = StatusRevisao.CONCLUIDO
        self.revisado_em = timezone.now()
        self.observacao_revisor = observacao
        self.save()
        # Atualiza o ItemConta
        self.item_conta.tipo_item = tipo_confirmado
        self.item_conta.classificacao_origem = OrigemClassificacao.MANUAL
        self.item_conta.classificacao_score = 100
        self.item_conta.classificacao_motivo = f'Confirmado manualmente por {usuario.get_full_name() or usuario.username}'
        if observacao:
            self.item_conta.classificacao_motivo += f': {observacao}'
        self.item_conta.save(update_fields=[
            'tipo_item', 'classificacao_origem', 'classificacao_score', 'classificacao_motivo'
        ])
        # Cria/atualiza classificação aprendida (F() não funciona no create, trata separadamente)
        aprendida, created = ClassificacaoAprendida.objects.get_or_create(
            codigo_item=self.codigo_item,
            descricao_normalizada=self.descricao_normalizada,
            tipo_item=tipo_confirmado,
            defaults={'origem': 'manual', 'contador_usos': 1}
        )
        if not created:
            aprendida.contador_usos = models.F('contador_usos') + 1
            aprendida.save(update_fields=['contador_usos', 'atualizado_em'])

    def rejeitar(self, usuario, observacao=''):
        """Rejeita a sugestão - item volta para não classificado."""
        from django.utils import timezone
        self.usuario_revisor = usuario
        self.status = StatusRevisao.REJEITADO
        self.revisado_em = timezone.now()
        self.observacao_revisor = observacao
        self.save()