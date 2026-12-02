import uuid
from datetime import date

from django.conf import settings
from django.db import models
from django.db.models import Q
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class TipoItem(models.TextChoices):
    OPME = "opme", _("OPME")
    MEDICAMENTO = "medicamento", _("Medicamento")
    MATERIAL_COMUM = "material_comum", _("Material Médico Comum")
    TAXA_DIARIA = "taxa_diaria", _("Taxa/Diária")
    AGREGADO_MAT_MED_OPME = "agregado_mat_med_opme", _("Agregado MAT/MED/OPME")
    OUTRO = "outro", _("Outro")


class TipoRegra(models.TextChoices):
    PREFIXO_CODIGO = "prefixo_codigo", _("Prefixo de Código")
    TABELA = "tabela", _("Tabela (TUSS/TNUMM/CBHPM)")
    PALAVRA_CHAVE = "palavra_chave", _("Palavra-chave")
    REGEX = "regex", _("Regex")
    REGISTRO_ANVISA = "registro_anvisa", _("Registro ANVISA")
    CODIGO_EXATO = "codigo_exato", _("Código Exato")


class CatalogoItem(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo = models.CharField(_("código"), max_length=50, unique=True, db_index=True)
    descricao_padrao = models.CharField(_("descrição padrão"), max_length=500)
    descricao_normalizada = models.CharField(
        _("descrição normalizada"), max_length=500, db_index=True
    )
    tipo_item = models.CharField(
        _("tipo do item"), max_length=30, choices=TipoItem.choices, default=TipoItem.OUTRO
    )
    eh_opme = models.BooleanField(_("é OPME"), default=False)
    registro_anvisa = models.CharField(
        _("registro ANVISA"), max_length=50, blank=True, db_index=True
    )
    fabricante = models.CharField(_("fabricante"), max_length=200, blank=True)
    sinonimos = models.JSONField(_("sinônimos/abreviações"), default=list, blank=True)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "catalogo_itens"
        verbose_name = _("item do catálogo")
        verbose_name_plural = _("itens do catálogo")
        ordering = ("codigo",)
        indexes = (
            models.Index(fields=["tipo_item", "ativo"]),
            models.Index(fields=["fabricante"]),
        )

    def __str__(self):
        return f"{self.codigo} - {self.descricao_padrao[:50]}"


class RegraClassificacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    tipo_regra = models.CharField(_("tipo de regra"), max_length=20, choices=TipoRegra.choices)
    padrao = models.CharField(_("padrão"), max_length=500)
    tipo_resultado = models.CharField(_("tipo resultado"), max_length=30, choices=TipoItem.choices)
    prioridade = models.PositiveIntegerField(_("prioridade"), default=0)
    termo_especifico = models.CharField(_("termo específico"), max_length=150, blank=True)
    anvisa_exato = models.CharField(
        _("registro ANVISA restrito"), max_length=50, blank=True, db_index=True
    )
    peso_heuristicas = models.SmallIntegerField(_("ajuste de peso (-100 a +100)"), default=100)
    bloqueio_falso_positivo = models.BooleanField(
        _("regra de negação (bloqueio de falso-positivo)"), default=False
    )
    ativo = models.BooleanField(_("ativo"), default=True)
    descricao = models.CharField(_("descrição"), max_length=500, blank=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="regras_classificacao_owner",
        verbose_name=_("proprietário"),
    )
    origem_regra = models.CharField(
        _("origem da regra"),
        max_length=30,
        choices=[
            ("admin", "admin"),
            ("dicionario_usuario", "dicionario_usuario"),
            ("tiss", "tiss"),
            ("aprendizado", "aprendizado"),
        ],
        default="admin",
    )
    dicionario_dinamico = models.BooleanField(_("dicionário dinâmico"), default=False)
    history = HistoricalRecords()

    class Meta:
        db_table = "regras_classificacao"
        verbose_name = _("regra de classificação")
        verbose_name_plural = _("regras de classificação")
        ordering = ("-prioridade", "tipo_regra")
        indexes = (
            models.Index(fields=["tipo_regra", "ativo"]),
            models.Index(fields=["owner", "ativo"]),
            models.Index(fields=["origem_regra", "ativo"]),
        )

    def __str__(self):
        return f"{self.get_tipo_regra_display()}: {self.padrao} → {self.tipo_resultado}"


class ClassificacaoAprendida(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo_item = models.CharField(_("código do item"), max_length=50, db_index=True)
    descricao_normalizada = models.CharField(
        _("descrição normalizada"), max_length=500, db_index=True
    )
    tipo_item = models.CharField(_("tipo do item"), max_length=30, choices=TipoItem.choices)
    origem = models.CharField(
        _("origem"),
        max_length=50,
        choices=[
            ("manual", "Correção Manual"),
            ("regra_criada", "Regra Criada Automaticamente"),
        ],
    )
    contador_usos = models.PositiveIntegerField(_("vezes aplicada"), default=1)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="classificacoes_aprendidas_owner",
        verbose_name=_("proprietário"),
    )

    class Meta:
        db_table = "classificacoes_aprendidas"
        verbose_name = _("classificação aprendida")
        verbose_name_plural = _("classificações aprendidas")
        unique_together = (("codigo_item", "descricao_normalizada", "tipo_item"),)
        indexes = (models.Index(fields=["codigo_item", "tipo_item"]),)

    def __str__(self):
        return f"{self.codigo_item} → {self.tipo_item} ({self.origem})"


class CatalogoOPME(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    codigo_tuss = models.CharField(_("código TUSS"), max_length=20, unique=True, db_index=True)
    descricao = models.TextField(_("descrição"))
    tipo = models.CharField(
        _("tipo"),
        max_length=20,
        choices=[
            ("opme", _("OPME")),
            ("material_comum", _("Material Comum")),
            ("material", _("Material Comum (Legado)")),
            ("medicamento", _("Medicamento")),
        ],
    )
    palavras_chave = models.JSONField(_("palavras-chave/regex extras"), default=list, blank=True)
    valor_referencia = models.DecimalField(
        _("valor de referência"),
        max_digits=14,
        decimal_places=2,
        null=True,
        blank=True,
    )
    embedding = models.JSONField(_("embedding vetorial"), default=list, blank=True, null=True)
    vigencia_inicio = models.DateField(_("vigência início"), default=date.today)
    vigencia_fim = models.DateField(_("vigência fim"), null=True, blank=True)
    ativo = models.BooleanField(_("ativo"), default=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)

    class Meta:
        db_table = "catalogo_opme"
        verbose_name = _("item do catálogo OPME")
        verbose_name_plural = _("itens do catálogo OPME")
        ordering = ("codigo_tuss",)
        indexes = (
            models.Index(fields=["tipo", "ativo"]),
            models.Index(fields=["vigencia_inicio", "vigencia_fim"]),
        )

    def __str__(self):
        return f"{self.codigo_tuss} - {self.descricao[:50]}"

    @classmethod
    def get_ativo_na_data(cls, codigo_tuss: str, data: date | None = None):
        if data is None:
            data = date.today()
        return (
            cls.objects.filter(
                codigo_tuss=codigo_tuss,
                ativo=True,
                vigencia_inicio__lte=data,
            )
            .filter(Q(vigencia_fim__gte=data) | Q(vigencia_fim__isnull=True))
            .first()
        )


class ClassificacaoRevisao(models.Model):
    class StatusRevisao(models.TextChoices):
        PENDENTE = "pendente", _("Pendente")
        EM_ANALISE = "em_analise", _("Em Análise")
        APROVADO = "aprovado", _("Aprovado")
        REJEITADO = "rejeitado", _("Rejeitado")

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    item_conta = models.ForeignKey(
        "contas.ItemConta",
        on_delete=models.CASCADE,
        related_name="revisoes_classificacao",
        verbose_name=_("item da conta"),
    )
    codigo_item = models.CharField(_("código do item"), max_length=50)
    descricao = models.TextField(_("descrição"))
    codigo_tabela = models.CharField(_("código da tabela"), max_length=10)

    catalogo_match = models.ForeignKey(
        CatalogoOPME,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="revisoes",
        verbose_name=_("match catálogo"),
    )
    regex_matches = models.JSONField(_("matches regex"), default=list, blank=True)
    similaridade_score = models.DecimalField(
        _("score similaridade"), max_digits=5, decimal_places=2, null=True, blank=True
    )
    similaridade_top3 = models.JSONField(_("top 3 similaridade"), default=dict, blank=True)

    score_final = models.IntegerField(_("score final"), default=0)
    tipo_sugerido = models.CharField(_("tipo sugerido"), max_length=30, choices=TipoItem.choices)
    tipo_confirmado = models.CharField(
        _("tipo confirmado"), max_length=30, choices=TipoItem.choices, null=True, blank=True
    )
    usuario_revisor = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="revisoes_classificacao",
        verbose_name=_("revisor"),
    )
    revisado_em = models.DateTimeField(_("revisado em"), null=True, blank=True)

    status = models.CharField(
        _("status"), max_length=20, choices=StatusRevisao.choices, default=StatusRevisao.PENDENTE
    )
    classificacao_origem = models.CharField(_("origem classificação"), max_length=30)
    score_breakdown = models.JSONField(_("breakdown do score"), default=dict, blank=True)
    observacao_revisor = models.TextField(_("observação do revisor"), blank=True)

    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="classificacoes_revisao_owner",
        verbose_name=_("proprietário"),
    )

    class Meta:
        db_table = "classificacoes_revisao"
        verbose_name = _("classificação para revisão")
        verbose_name_plural = _("classificações para revisão")
        ordering = ("-criado_em",)
        indexes = (
            models.Index(fields=["status", "score_final"]),
            models.Index(fields=["usuario_revisor", "status"]),
            models.Index(fields=["item_conta"]),
        )

    def __str__(self):
        return f"Revisão {self.id} - {self.codigo_item} ({self.get_status_display()})"
