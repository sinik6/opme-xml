# Generated migration: Remove action fields from Glosa (justificativa, recurso, anexos, usuario_responsavel)
from django.db import migrations


class Migration(migrations.Migration):

    dependencies = [
        ('glosas', '0003_glosa_owner_historicalglosa_owner'),
    ]

    operations = [
        migrations.RemoveField(
            model_name='glosa',
            name='justificativa',
        ),
        migrations.RemoveField(
            model_name='glosa',
            name='justificativa_operadora',
        ),
        migrations.RemoveField(
            model_name='glosa',
            name='data_recurso',
        ),
        migrations.RemoveField(
            model_name='glosa',
            name='data_resposta',
        ),
        migrations.RemoveField(
            model_name='glosa',
            name='usuario_responsavel',
        ),
        migrations.RemoveField(
            model_name='glosa',
            name='anexos',
        ),
        # Remover modelo AnexosGlosa (não será mais usado)
        migrations.DeleteModel(
            name='AnexosGlosa',
        ),
    ]