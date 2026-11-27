# Generated migration: Drop VelocidadeRecebimentoOperadora and PrevisaoRecebimento models
from django.db import migrations


class Migration(migrations.Migration):

    dependencies = [
        ('pagamentos', '0003_rename_pagamentos_to_recebimentos'),
    ]

    operations = [
        migrations.DeleteModel(
            name='VelocidadeRecebimentoOperadora',
        ),
        migrations.DeleteModel(
            name='PrevisaoRecebimento',
        ),
    ]