from django.db import migrations


class Migration(migrations.Migration):

    dependencies = [
        ("contas", "0007_fix_historical_and_fields"),
    ]

    operations = [
        migrations.RunSQL(
            sql="ALTER TABLE contas_medicas ALTER COLUMN referencia_recebimento DROP NOT NULL;",
            reverse_sql=migrations.RunSQL.noop,
        ),
    ]
