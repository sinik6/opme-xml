# Generated for SDD remediacao-auditoria-completa

import django.db.models.deletion
from django.conf import settings
from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = (
        ('importacao', '0001_initial'),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    )

    operations = (
        migrations.AddField(
            model_name='arquivoimportacao',
            name='reimportacao_de',
            field=models.ForeignKey(
                blank=True,
                null=True,
                on_delete=django.db.models.deletion.SET_NULL,
                related_name='reimportacoes',
                to='importacao.arquivoimportacao',
                verbose_name='reimportação de',
            ),
        ),
        migrations.AddField(
            model_name='historicalarquivoimportacao',
            name='reimportacao_de',
            field=models.ForeignKey(
                blank=True,
                db_constraint=False,
                null=True,
                on_delete=django.db.models.deletion.DO_NOTHING,
                related_name='+',
                to='importacao.arquivoimportacao',
                verbose_name='reimportação de',
            ),
        ),
        migrations.AlterField(
            model_name='arquivoimportacao',
            name='hash_sha256',
            field=models.CharField(
                db_index=True,
                max_length=64,
                verbose_name='hash SHA-256',
            ),
        ),
        migrations.AddIndex(
            model_name='arquivoimportacao',
            index=models.Index(
                fields=['unidade', 'hash_sha256'],
                name='idx_imp_unidade_hash',
            ),
        ),
    )
