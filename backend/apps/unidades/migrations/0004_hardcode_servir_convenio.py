# Generated migration: Hardcode convênio SERVIR e desativar outros
from django.db import migrations


def hardcode_servir(apps, schema_editor):
    Convenio = apps.get_model('unidades', 'Convenio')
    
    # Garantir que SERVIR existe e está ativo
    servir, created = Convenio.objects.using(schema_editor.connection.alias).get_or_create(
        nome='SERVIR',
        defaults={
            'registro_ans': 'SERVIR001',
            'ativo': True,
        }
    )
    if not created:
        servir.registro_ans = 'SERVIR001'
        servir.ativo = True
        servir.save(using=schema_editor.connection.alias)
    
    # Desativar outros convênios
    Convenio.objects.using(schema_editor.connection.alias).exclude(nome='SERVIR').update(ativo=False)


def reverse_hardcode(apps, schema_editor):
    Convenio = apps.get_model('unidades', 'Convenio')
    # Reativar todos (reversão simples)
    Convenio.objects.using(schema_editor.connection.alias).update(ativo=True)


class Migration(migrations.Migration):

    dependencies = [
        ('unidades', '0003_alter_convenio_options_alter_unidade_options'),
    ]

    operations = [
        migrations.RunPython(hardcode_servir, reverse_hardcode),
    ]