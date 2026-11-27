from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand
from django.db import transaction

Usuario = get_user_model()


class Command(BaseCommand):
    help = 'Cria/atualiza 4 usuários fixos do sistema (idempotente por email)'

    USUARIOS = [
        {
            'email': 'adriano.moraes@opme.com',
            'username': 'adriano.moraes',
            'first_name': 'Adriano',
            'last_name': 'Moraes',
            'perfil': 'administrador',
            'eh_raiz': False,
        },
        {
            'email': 'vandilson.junior@opme.com',
            'username': 'vandilson.junior',
            'first_name': 'Vandilson',
            'last_name': 'Junior',
            'perfil': 'administrador',
            'eh_raiz': False,
        },
        {
            'email': 'cleiton.mendes@opme.com',
            'username': 'cleiton.mendes',
            'first_name': 'Cleiton',
            'last_name': 'Mendes',
            'perfil': 'administrador',
            'eh_raiz': False,
        },
        {
            'email': 'owner@opme.com',
            'username': 'ADMIN',
            'first_name': 'ADMIN',
            'last_name': 'Owner',
            'perfil': 'administrador',
            'eh_raiz': True,
        },
    ]

    SENHA_PADRAO = 'admin123'

    def handle(self, *args, **options):
        criados = 0
        atualizados = 0

        with transaction.atomic():
            for data in self.USUARIOS:
                email = data.pop('email')
                usuario, created = Usuario.objects.select_for_update().get_or_create(
                    email=email,
                    defaults=data,
                )

                if created:
                    usuario.set_password(self.SENHA_PADRAO)
                    usuario.save()
                    criados += 1
                    self.stdout.write(self.style.SUCCESS(f'Criado: {email}'))
                else:
                    # Atualiza campos se mudou
                    changed = False
                    for field, value in data.items():
                        if getattr(usuario, field) != value:
                            setattr(usuario, field, value)
                            changed = True
                    if changed:
                        usuario.save(update_fields=list(data.keys()))
                        atualizados += 1
                        self.stdout.write(self.style.WARNING(f'Atualizado: {email}'))
                    else:
                        self.stdout.write(f'Sem alterações: {email}')

        self.stdout.write(self.style.SUCCESS(
            f'Concluído: {criados} criados, {atualizados} atualizados, {len(self.USUARIOS)} total'
        ))