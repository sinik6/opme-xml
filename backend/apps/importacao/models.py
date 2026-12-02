import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class StatusImportacao(models.TextChoices):
    RECEBIDO = "recebido", _("Recebido")
    PROCESSANDO = "processando", _("Processando")
    CONCLUIDO = "concluido", _("Concluído")
    CONCLUIDO_COM_ERROS = "concluido_com_erros", _("Concluído com Erros")
    FALHOU = "falhou", _("Falhou")


class FinalidadeArquivo(models.TextChoices):
    FATURAMENTO = "faturamento", _("Faturamento / Cobrança Enviada")
    DEMONSTRATIVO_RETORNO = "demonstrativo_retorno", _("Demonstrativo de Retorno / Liquidação")
    CONCILIACAO_COMPLETA = "conciliacao_completa", _("Conciliação Completa (Contas + Pagamentos)")


class TipoArquivo(models.TextChoices):
    XLSX = "xlsx", _("XLSX")
    XML = "xml", _("XML")
    PDF = "pdf", _("PDF")


class ArquivoImportacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    unidade = models.ForeignKey(
        "unidades.Unidade",
        on_delete=models.PROTECT,
        related_name="importacoes",
        verbose_name=_("unidade"),
    )
    convenio = models.ForeignKey(
        "unidades.Convenio",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="importacoes",
        verbose_name=_("convênio"),
    )
    tipo_arquivo = models.CharField(
        _("tipo de arquivo"), max_length=10, choices=TipoArquivo.choices
    )
    nome_original = models.CharField(_("nome original"), max_length=255)
    hash_sha256 = models.CharField(_("hash SHA-256"), max_length=64, db_index=True)
    reimportacao_de = models.ForeignKey(
        "self",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="reimportacoes",
        verbose_name=_("reimportação de"),
    )
    tamanho_bytes = models.PositiveBigIntegerField(_("tamanho (bytes)"), default=0)
    arquivo_original = models.FileField(
        _("arquivo original"), upload_to="importacoes/%Y/%m/", null=True, blank=True
    )
    status = models.CharField(
        _("status"),
        max_length=30,
        choices=StatusImportacao.choices,
        default=StatusImportacao.RECEBIDO,
        db_index=True,
    )
    finalidade = models.CharField(
        _("finalidade do arquivo"),
        max_length=30,
        choices=FinalidadeArquivo.choices,
        default=FinalidadeArquivo.CONCILIACAO_COMPLETA,
        db_index=True,
    )
    data_referencia_liquidacao = models.DateField(
        _("data de referência da liquidação"), null=True, blank=True
    )
    competencia_referencia = models.CharField(_("competência (AAAA-MM)"), max_length=7, blank=True)
    operadora_detectada = models.ForeignKey(
        "unidades.Convenio",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="importacoes_detectadas",
        verbose_name=_("operadora detectada"),
    )
    confianca_deteccao_operadora = models.PositiveSmallIntegerField(
        _("confiança na detecção (%)"), default=0
    )
    payload_anomalias_mapeamento = models.JSONField(
        _("anomalias estruturais de mapeamento"), default=dict, blank=True
    )
    # Totais do arquivo (lidos durante parsing)
    total_linhas = models.PositiveIntegerField(_("total de linhas"), default=0)
    linhas_ok = models.PositiveIntegerField(_("linhas ok"), default=0)
    linhas_erro = models.PositiveIntegerField(_("linhas com erro"), default=0)
    # Totais para conferência
    soma_valor_processado = models.DecimalField(
        _("soma valor processado"), max_digits=18, decimal_places=2, default=0
    )
    soma_valor_liberado = models.DecimalField(
        _("soma valor liberado"), max_digits=18, decimal_places=2, default=0
    )
    soma_valor_glosa = models.DecimalField(
        _("soma valor glosa"), max_digits=18, decimal_places=2, default=0
    )
    # Contadores de qualidade
    linhas_possivel_duplicidade = models.PositiveIntegerField(
        _("possíveis duplicidades"), default=0
    )
    linhas_agregado_opme = models.PositiveIntegerField(_("linhas agregado OPME"), default=0)
    valor_agregado_opme_glosa = models.DecimalField(
        _("valor glosa agregado OPME"), max_digits=18, decimal_places=2, default=0
    )
    divergencias_codigo_operadora = models.PositiveIntegerField(
        _("divergências código operadora"), default=0
    )
    divergencias_rrg_soma = models.PositiveIntegerField(_("divergências RRG soma"), default=0)
    linhas_sem_rrg = models.PositiveIntegerField(_("linhas sem RRG"), default=0)
    linhas_sem_justificativa = models.PositiveIntegerField(_("linhas sem justificativa"), default=0)
    # Auditoria
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="importacoes",
        verbose_name=_("usuário"),
        null=True,
        blank=True,
    )
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="importacoes_owner",
        verbose_name=_("proprietário"),
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    iniciado_em = models.DateTimeField(_("iniciado em"), null=True, blank=True)
    concluido_em = models.DateTimeField(_("concluído em"), null=True, blank=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "arquivos_importacao"
        verbose_name = _("arquivo de importação")
        verbose_name_plural = _("arquivos de importação")
        ordering: ClassVar[list[str]] = ["-criado_em"]
        indexes = (
            models.Index(fields=["unidade", "status"]),
            models.Index(fields=["convenio", "status"]),
            models.Index(fields=["criado_em"]),
            models.Index(fields=["unidade", "hash_sha256"], name="idx_imp_unidade_hash"),
        )

    def __str__(self):
        return f"{self.nome_original} ({self.status})"

    @property
    def progresso_percentual(self):
        if self.total_linhas == 0:
            return 0
        return round((self.linhas_ok + self.linhas_erro) / self.total_linhas * 100, 1)

    @property
    def bate_conferencia(self):
        return self.status == StatusImportacao.CONCLUIDO


class LinhaImportacaoErro(models.Model):
    id = models.BigAutoField(primary_key=True)
    arquivo = models.ForeignKey(
        ArquivoImportacao, on_delete=models.CASCADE, related_name="erros", verbose_name=_("arquivo")
    )
    linha_numero = models.PositiveIntegerField(_("número da linha"))
    coluna = models.CharField(_("coluna"), max_length=100, blank=True)
    campo_sistema = models.CharField(_("campo do sistema"), max_length=100, blank=True)
    motivo = models.CharField(_("motivo"), max_length=255)
    valor_encontrado = models.TextField(_("valor encontrado"), blank=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)

    class Meta:
        db_table = "linhas_importacao_erro"
        verbose_name = _("erro de linha de importação")
        verbose_name_plural = _("erros de linha de importação")
        ordering: ClassVar[list[str]] = ["arquivo", "linha_numero"]
        indexes = (models.Index(fields=["arquivo", "linha_numero"]),)

    def __str__(self):
        return f"Linha {self.linha_numero}: {self.motivo}"


class MapeamentoColuna(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    unidade = models.ForeignKey(
        "unidades.Unidade",
        on_delete=models.CASCADE,
        related_name="mapeamentos",
        verbose_name=_("unidade"),
    )
    convenio = models.ForeignKey(
        "unidades.Convenio",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="mapeamentos",
        verbose_name=_("convênio"),
    )
    tipo_arquivo = models.CharField(
        _("tipo de arquivo"), max_length=10, choices=TipoArquivo.choices
    )
    nome = models.CharField(_("nome do mapeamento"), max_length=100)
    ativo = models.BooleanField(_("ativo"), default=True)
    mapeamento = models.JSONField(
        _("mapeamento"), help_text=_('JSON: {"coluna_arquivo": "campo_sistema", ...}')
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="mapeamentos_owner",
        verbose_name=_("proprietário"),
    )
    history = HistoricalRecords()

    class Meta:
        db_table = "mapeamentos_coluna"
        verbose_name = _("mapeamento de coluna")
        verbose_name_plural = _("mapeamentos de coluna")
        ordering: ClassVar[list[str]] = ["-criado_em"]
        constraints = (
            models.UniqueConstraint(
                fields=["unidade", "convenio", "tipo_arquivo", "ativo"],
                condition=models.Q(ativo=True),
                name="unique_ativo_por_unidade_convenio_tipo",
            ),
        )

    def __str__(self):
        return self.nome
