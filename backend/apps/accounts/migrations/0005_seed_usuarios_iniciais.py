# Generated migration: Seed 4 usuários iniciais (idempotente)
from django.contrib.auth.hashers import make_password
from django.db import migrations


def seed_usuarios(apps, schema_editor):
    Usuario = apps.get_model('accounts', 'Usuario')
    
    USUARIOS = [
        {
            'email': 'adriano.moraes@opme.com',
            'username': 'adriano.moraes',
            'first_name': 'Adriano',
            'last_name': 'Moraes',
            'perfil': 'administrador',
            'eh_raiz': False,
            'password': make_password('admin123'),
        },
        {
            'email': 'vandilson.junior@opme.com',
            'username': 'vandilson.junior',
            'first_name': 'Vandilson',
            'last_name': 'Junior',
            'perfil': 'administrador',
            'eh_raiz': False,
            'password': make_password('admin123'),
        },
        {
            'email': 'cleiton.mendes@opme.com',
            'username': 'cleiton.mendes',
            'first_name': 'Cleiton',
            'last_name': 'Mendes',
            'perfil': 'administrador',
            'eh_raiz': False,
            'password': make_password('admin123'),
        },
        {
            'email': 'owner@opme.com',
            'username': 'ADMIN',
            'first_name': 'ADMIN',
            'last_name': 'Owner',
            'perfil': 'administrador',
            'eh_raiz': True,
            'password': make_password('admin123'),
        },
    ]

    for data in USUARIOS:
        email = data['email']
        password = data.pop('password')
        usuario, created = Usuario.objects.using(schema_editor.connection.alias).get_or_create(
            email=email,
            defaults=data,
        )
        if created:
            usuario.password = password
            usuario.save(using=schema_editor.connection.alias)
        else:
            # Atualiza campos se necessário
            changed = False
            for field, value in data.items():
                if getattr(usuario, field) != value:
                    setattr(usuario, field, value)
                    changed = True
            if usuario.password != password:
                usuario.password = password
                changed = True
            if changed:
                usuario.save(using=schema_editor.connection.alias)


def reverse_seed(apps, schema_editor):
    Usuario = apps.get_model('accounts', 'Usuario')
    emails = [
        'adriano.moraes@opme.com',
        'vandilson.junior@opme.com',
        'cleiton.mendes@opme.com',
        'owner@opme.com',
    ]
    Usuario.objects.using(schema_editor.connection.alias).filter(email__in=emails).delete()


class Migration(migrations.Migration):

    dependencies = [
        ('accounts', '0004_usuario_eh_raiz_alter_usuario_perfil'),
    ]

    operations = [
        migrations.RunPython(seed_usuarios, reverse_seed),
    ]