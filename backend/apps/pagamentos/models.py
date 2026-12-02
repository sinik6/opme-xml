import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class OrigemRecebimento(models.TextChoices):
    INGESTAO_XML_TISS = "xml_tiss", _("Demonstrativo XML TISS")
    INGESTAO_PDF_TISS = "pdf_tiss", _("Demonstrativo PDF TISS")
    INGESTAO_PLANILHA = "planilha", _("Planilha de Retorno de Operadora")
    SISTEMA_RECONCILIACAO = "reconciliacao_auto", _("Reconciliação Automática")


class RecebimentoConvenio(models.Model):
    """
    Recebimento do convênio SERVIR baseado na competência dos dados importados.
    Não há engine de velocity/previsão - apenas registro do que foi efetivamente recebido (INV-02).
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    conta = models.ForeignKey(
        "contas.ContaMedica",
        on_delete=models.CASCADE,
        related_name="recebimentos",
        verbose_name=_("conta"),
    )
    arquivo_importacao = models.ForeignKey(
        "importacao.ArquivoImportacao",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="recebimentos_gerados",
        verbose_name=_("arquivo de origem"),
    )
    data_recebimento = models.DateField(_("data do recebimento"), db_index=True, null=True, blank=True)
    valor_recebido = models.DecimalField(_("valor recebido"), max_digits=18, decimal_places=2, null=True, blank=True)
    referencia_lote = models.CharField(_("referência do lote SERVIR"), max_length=100, blank=True)
    origem = models.CharField(
        _("origem do recebimento"),
        max_length=30,
        choices=OrigemRecebimento.choices,
        default=OrigemRecebimento.INGESTAO_XML_TISS,
    )
    linha_origem = models.PositiveIntegerField(_("linha de origem no arquivo"), default=1)
    observacao = models.TextField(_("observação"), blank=True)
    usuario = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="recebimentos_registrados",
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    history = HistoricalRecords()

    class Meta:
        db_table = "recebimentos_convenio_recebimentoconvenio"
        verbose_name = _("recebimento do convênio")
        verbose_name_plural = _("recebimentos do convênio")
        ordering: ClassVar[list[str]] = ["-data_recebimento", "-criado_em"]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(fields=["conta", "data_recebimento"]),
            models.Index(fields=["arquivo_importacao"]),
        ]

    def __str__(self):
        return f"Recebimento {self.valor_recebido} - {self.conta.numero_conta} ({self.data_recebimento})"