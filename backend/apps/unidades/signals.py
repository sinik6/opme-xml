from django.db.models.signals import post_migrate
from django.dispatch import receiver


@receiver(post_migrate)
def criar_unidades_iniciais(sender, **kwargs):
    from apps.unidades.models import Unidade
    if sender.name == 'apps.unidades':
        Unidade.objects.get_or_create(
            cnpj='00000000000000',
            defaults={
                'nome': 'HST',
                'codigo_sus': '000001',
            }
        )
        Unidade.objects.get_or_create(
            cnpj='11111111111111',
            defaults={
                'nome': 'HPM',
                'codigo_sus': '000002',
            }
        )