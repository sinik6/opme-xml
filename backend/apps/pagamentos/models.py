import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class OrigemPagamento(models.TextChoices):
    INGESTAO_XML_TISS = "xml_tiss", _("Demonstrativo XML TISS")
    INGESTAO_PLANILHA = "planilha", _("Planilha de Retorno de Operadora")
    SISTEMA_RECONCILIACAO = "reconciliacao_auto", _("Reconciliação Automática")


class OrigemPrevisao(models.TextChoices):
    MOTOR_VELOCITY = "velocity_historico", _("Inference Engine (Histórico Operadora)")
    OVERRIDE_IMPORTACAO = "override_importacao", _("Override Informado no Lote")
    REGRA_CONTRATUAL = "contratual", _("Prazo Contratual Cadastrado")
    MANUAL = "manual", _("Definição Manual")


class Pagamento(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        "contas.ContaMedica",
        on_delete=models.CASCADE,
        related_name="pagamentos",
        verbose_name=_("conta"),
    )
    arquivo_importacao = models.ForeignKey(
        "importacao.ArquivoImportacao",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="pagamentos_gerados",
        verbose_name=_("arquivo de origem"),
    )
    data_pagamento = models.DateField(_("data do pagamento"), db_index=True)
    valor_pago = models.DecimalField(_("valor pago"), max_digits=18, decimal_places=2)
    referencia_lote = models.CharField(_("referência do lote"), max_length=100, blank=True)
    origem = models.CharField(
        _("origem do pagamento"),
        max_length=30,
        choices=OrigemPagamento.choices,
        default=OrigemPagamento.INGESTAO_XML_TISS,
    )
    linha_origem = models.PositiveIntegerField(_("linha de origem no arquivo"), default=1)
    observacao = models.TextField(_("observação"), blank=True)
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="pagamentos_registrados",
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "pagamentos"
        verbose_name = _("pagamento")
        verbose_name_plural = _("pagamentos")
        ordering: ClassVar[list[str]] = ["-data_pagamento", "-criado_em"]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(fields=["conta", "data_pagamento"]),
            models.Index(fields=["arquivo_importacao"]),
        ]

    def __str__(self):
        return f"Pagamento {self.valor_pago} - {self.conta.numero_conta} ({self.data_pagamento})"


class VelocidadePagamentoOperadora(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    unidade = models.ForeignKey(
        "unidades.Unidade",
        on_delete=models.CASCADE,
        related_name="velocidades_pagamento",
        verbose_name=_("unidade"),
    )
    convenio = models.ForeignKey(
        "unidades.Convenio",
        on_delete=models.CASCADE,
        related_name="velocidades_historicas",
        verbose_name=_("convênio"),
    )
    lag_medio_dias = models.DecimalField(
        _("lag médio (dias)"), max_digits=6, decimal_places=2, default=60.00
    )
    lag_mediano_dias = models.PositiveIntegerField(_("lag mediano (dias)"), default=60)
    desvio_padrao_dias = models.DecimalField(
        _("desvio padrão (dias)"), max_digits=6, decimal_places=2, default=0.00
    )
    total_amostras = models.PositiveIntegerField(_("total de contas analisadas"), default=0)
    percentil_25_dias = models.PositiveIntegerField(_("percentil 25 (otimista)"), default=45)
    percentil_75_dias = models.PositiveIntegerField(_("percentil 75 (conservador)"), default=90)
    atualizado_em = models.DateTimeField(_("última calibração"), auto_now=True)

    class Meta:
        db_table = "velocidades_pagamento_operadora"
        verbose_name = _("velocidade de pagamento da operadora")
        verbose_name_plural = _("velocidades de pagamento das operadoras")
        constraints: ClassVar[list[models.UniqueConstraint]] = [
            models.UniqueConstraint(
                fields=["unidade", "convenio"], name="unique_velocidade_por_unidade_convenio"
            )
        ]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(fields=["unidade", "convenio"]),
        ]

    def __str__(self):
        return f"{self.convenio.nome} ({self.unidade.nome}) - Mediana: {self.lag_mediano_dias} dias"


class PrevisaoPagamento(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        "contas.ContaMedica",
        on_delete=models.CASCADE,
        related_name="previsoes_pagamento",
        verbose_name=_("conta"),
    )
    data_prevista = models.DateField(_("data prevista"))
    valor_previsto = models.DecimalField(_("valor previsto"), max_digits=18, decimal_places=2)
    descricao = models.CharField(_("descrição"), max_length=200, blank=True)
    origem = models.CharField(
        _("origem da previsão"),
        max_length=30,
        choices=OrigemPrevisao.choices,
        default=OrigemPrevisao.MOTOR_VELOCITY,
    )
    dias_lag_aplicados = models.PositiveIntegerField(_("dias de lag aplicados"), default=60)
    realizada = models.BooleanField(_("realizada"), default=False)
    pagamento_realizado = models.ForeignKey(
        Pagamento, on_delete=models.SET_NULL, null=True, blank=True, related_name="previsao_origem"
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)

    class Meta:
        db_table = "previsoes_pagamento"
        verbose_name = _("previsão de pagamento")
        verbose_name_plural = _("previsões de pagamento")
        ordering: ClassVar[list[str]] = ["data_prevista"]
