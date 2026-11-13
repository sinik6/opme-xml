from django.db.models.signals import post_migrate
from django.dispatch import receiver


@receiver(post_migrate)
def criar_sinonimos_padrao(sender, **kwargs):
    from apps.busca.models import SinonimoBusca
    if sender.name == 'apps.busca':
        sinonimos = [
            {'termo': 'PARAF', 'expansao': 'PARAFUSO'},
            {'termo': 'PROT', 'expansao': 'PRÓTESE'},
            {'termo': 'ORT', 'expansao': 'ÓRTESE'},
            {'termo': 'STENT', 'expansao': 'STENT'},
            {'termo': 'CAGE', 'expansao': 'CAGE'},
            {'termo': 'ENX', 'expansao': 'ENXERTO'},
            {'termo': 'FG', 'expansao': 'FIO GUIA'},
            {'termo': 'FIO G', 'expansao': 'FIO GUIA'},
            {'termo': 'CAT', 'expansao': 'CATETER'},
            {'termo': 'MARC', 'expansao': 'MARCAPASSO'},
            {'termo': 'VALV', 'expansao': 'VÁLVULA'},
            {'termo': 'DESFIB', 'expansao': 'DESFIBRILADOR'},
            {'termo': 'SER', 'expansao': 'SERINGA'},
            {'termo': 'AGULH', 'expansao': 'AGULHA'},
            {'termo': 'CURAT', 'expansao': 'CURATIVO'},
            {'termo': 'GAZE', 'expansao': 'GAZE'},
            {'termo': 'ESP', 'expansao': 'ESPARADRAPO'},
            {'termo': 'ALG', 'expansao': 'ALGODÃO'},
            {'termo': 'SORO', 'expansao': 'SORO'},
            {'termo': 'GLIC', 'expansao': 'GLICOSE'},
            {'termo': 'CLOR', 'expansao': 'CLORO'},
            {'termo': 'RJ', 'expansao': 'RINGER'},
        ]
        for s in sinonimos:
            SinonimoBusca.objects.get_or_create(
                termo=s['termo'],
                defaults={'expansao': s['expansao']}
            )