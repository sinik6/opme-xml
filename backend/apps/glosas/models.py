import uuid
from decimal import Decimal

from django.conf import settings
from django.db import models
from django.utils.translation import gettext_lazy as _
from simple_history.models import HistoricalRecords


class StatusGlosa(models.TextChoices):
    APLICADA = "aplicada", _("Aplicada")
    ACEITA = "aceita", _("Aceita (hospital assume perda)")
    NAO_ACEITA = "nao_aceita", _("Não Aceita (vai contestar)")
    EM_RECURSO = "em_recurso", _("Em Recurso")
    RECUPERADA_PARCIAL = "recuperada_parcial", _("Recuperada Parcial")
    RECUPERADA_TOTAL = "recuperada_total", _("Recuperada Total")
    ENCERRADA = "encerrada", _("Encerrada (recurso negado)")


class CategoriaMotivoGlosa(models.TextChoices):
    ADMINISTRATIVA = "administrativa", _("Administrativa")
    TECNICA = "tecnica", _("Técnica")
    DOCUMENTACAO = "documentacao", _("Documentação")
    AUTORIZACAO = "autorizacao", _("Autorização")
    PRECO_TABELA = "preco_tabela", _("Preço/Tabela")
    OUTRA = "outra", _("Outra")


class MotivoGlosa(models.Model):
    id = models.BigAutoField(primary_key=True)
    codigo = models.CharField(_("código TISS"), max_length=20, unique=True)
    descricao = models.CharField(_("descrição"), max_length=200)
    categoria = models.CharField(
        _("categoria"),
        max_length=20,
        choices=CategoriaMotivoGlosa.choices,
        default=CategoriaMotivoGlosa.OUTRA,
    )
    ativo = models.BooleanField(_("ativo"), default=True)
    modelo_justificativa = models.TextField(_("modelo de justificativa"), blank=True)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)

    class Meta:
        db_table = "motivos_glosa"
        verbose_name = _("motivo de glosa")
        verbose_name_plural = _("motivos de glosa")
        ordering = ("codigo",)

    def __str__(self):
        return f"{self.codigo} - {self.descricao}"


class Glosa(models.Model):
    """
    Glosa read-only pós-importação.
    Não há endpoints para criar/editar manualmente - apenas consulta e relatórios.
    Campos de ação (justificativa, recurso, anexos) não editáveis via API - INV-01.
    Mantidos no modelo para histórico (simple-history) mas não editáveis via API.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    item = models.ForeignKey(
        "contas.ItemConta",
        on_delete=models.CASCADE,
        related_name="glosas",
        verbose_name=_("item"),
        null=True,
        blank=True,
    )
    conta = models.ForeignKey(
        "contas.ContaMedica",
        on_delete=models.CASCADE,
        related_name="glosas",
        verbose_name=_("conta"),
        null=True,
        blank=True,
    )
    data_glosa = models.DateField(_("data da glosa"), null=True, blank=True)
    valor_glosado = models.DecimalField(_("valor glosado"), max_digits=18, decimal_places=2)
    motivo = models.ForeignKey(
        MotivoGlosa, on_delete=models.PROTECT, related_name="glosas", verbose_name=_("motivo")
    )
    codigo_motivo = models.CharField(_("código do motivo"), max_length=20)
    descricao_motivo = models.CharField(_("descrição do motivo"), max_length=200)
    status = models.CharField(
        _("status"),
        max_length=20,
        choices=StatusGlosa.choices,
        default=StatusGlosa.APLICADA,
        db_index=True,
    )
    # Campos de ação - mantidos para histórico (simple-history) mas não editáveis via API (INV-01)
    justificativa = models.TextField(_("justificativa do hospital"), blank=True, editable=False)
    justificativa_operadora = models.TextField(_("justificativa da operadora"), blank=True, editable=False)
    valor_recuperado = models.DecimalField(
        _("valor recuperado"), max_digits=18, decimal_places=2, default=0
    )
    data_recurso = models.DateField(_("data do recurso"), null=True, blank=True, editable=False)
    data_resposta = models.DateField(_("data da resposta"), null=True, blank=True, editable=False)
    usuario_responsavel = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="glosas_responsavel",
        verbose_name=_("usuário responsável"),
        editable=False,
    )
    anexos = models.JSONField(_("anexos"), default=list, blank=True, editable=False)
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)
    atualizado_em = models.DateTimeField(_("atualizado em"), auto_now=True)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="glosas_owner",
        verbose_name=_("proprietário"),
    )
    history = HistoricalRecords()

    class Meta:
        db_table = "glosas"
        verbose_name = _("glosa")
        verbose_name_plural = _("glosas")
        ordering = ("-data_glosa", "-criado_em")
        indexes = (
            models.Index(fields=["status", "data_glosa"]),
            models.Index(fields=["motivo"]),
            models.Index(fields=["item"]),
            models.Index(fields=["conta"]),
        )

    def __str__(self):
        ref = (
            self.item.codigo_item
            if self.item
            else (self.conta.numero_conta if self.conta else "N/A")
        )
        return f"Glosa {self.codigo_motivo} - {ref} ({self.status})"

    @property
    def glosa_liquida(self):
        glosado = self.valor_glosado if self.valor_glosado is not None else Decimal("0.00")
        recuperado = self.valor_recuperado if self.valor_recuperado is not None else Decimal("0.00")
        return glosado - recuperado

    @property
    def percentual_recuperacao(self):
        glosado = self.valor_glosado if self.valor_glosado is not None else Decimal("0.00")
        recuperado = self.valor_recuperado if self.valor_recuperado is not None else Decimal("0.00")
        if glosado > 0:
            return round(float(recuperado / glosado * 100), 2)
        return 0


class AnexosGlosa(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    glosa = models.ForeignKey(
        Glosa, on_delete=models.CASCADE, related_name="anexos_arquivos", verbose_name=_("glosa")
    )
    arquivo = models.FileField(_("arquivo"), upload_to="glosas/anexos/%Y/%m/")
    nome_original = models.CharField(_("nome original"), max_length=255)
    tipo = models.CharField(_("tipo"), max_length=50, blank=True)
    enviado_por = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        related_name="anexos_enviados",
    )
    criado_em = models.DateTimeField(_("criado em"), auto_now_add=True)

    class Meta:
        db_table = "anexos_glosa"
        verbose_name = _("anexo de glosa")
        verbose_name_plural = _("anexos de glosa")
