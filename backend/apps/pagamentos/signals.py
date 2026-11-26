from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver

from .models import Pagamento


@receiver([post_save, post_delete], sender=Pagamento)
def atualizar_valor_pago_conta(sender, instance, **kwargs):
    conta = instance.conta
    from decimal import Decimal

    from django.db.models import Sum

    total = conta.pagamentos.aggregate(s=Sum("valor_pago"))["s"] or Decimal(0)
    conta.valor_pago = total
    conta.save(update_fields=["valor_pago"])
