from decimal import Decimal

from django.db.models import Sum
from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver

from .models import ItemConta


@receiver([post_save, post_delete], sender=ItemConta)
def atualizar_totais_conta(sender, instance, **kwargs):
    conta = instance.conta
    itens = conta.itens.all()
    conta.valor_apresentado = itens.aggregate(s=Sum('valor_total'))['s'] or Decimal(0)
    conta.valor_glosado = itens.aggregate(s=Sum('valor_glosado'))['s'] or Decimal(0)
    conta.valor_recuperado = itens.aggregate(s=Sum('valor_recuperado'))['s'] or Decimal(0)
    conta.save(update_fields=['valor_apresentado', 'valor_glosado', 'valor_recuperado'])