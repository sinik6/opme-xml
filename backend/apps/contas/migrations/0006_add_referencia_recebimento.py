# Generated migration: Add referencia_recebimento to ContaMedica
from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('contas', '0005_alter_historicalitemconta_linha_origem_and_more'),
    ]

    operations = [
        migrations.AddField(
            model_name='contamedica',
            name='referencia_recebimento',
            field=models.CharField(
                blank=True,
                null=True,
                db_index=True,
                max_length=7,
                verbose_name='referência de recebimento (MM/AAAA)'
            ),
        ),
    ]