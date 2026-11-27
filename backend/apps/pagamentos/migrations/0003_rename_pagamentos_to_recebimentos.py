# Generated migration: Rename Pagamento to RecebimentoConvenio
from django.db import migrations


class Migration(migrations.Migration):

    dependencies = [
        ('pagamentos', '0002_velocidadepagamentooperadora_and_more'),
        ('contas', '0005_alter_historicalitemconta_linha_origem_and_more'),
    ]

    operations = [
        migrations.RenameModel(
            old_name='Pagamento',
            new_name='RecebimentoConvenio',
        ),
        migrations.RenameModel(
            old_name='VelocidadePagamentoOperadora',
            new_name='VelocidadeRecebimentoOperadora',
        ),
        migrations.RenameModel(
            old_name='PrevisaoPagamento',
            new_name='PrevisaoRecebimento',
        ),
    ]