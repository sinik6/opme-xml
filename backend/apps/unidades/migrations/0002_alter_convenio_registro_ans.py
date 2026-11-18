from typing import ClassVar

from django.db import migrations, models


def normalize_empty_registro_ans_to_null(apps, schema_editor):
    Convenio = apps.get_model("unidades", "Convenio")
    HistoricalConvenio = apps.get_model("unidades", "HistoricalConvenio")
    Convenio.objects.filter(registro_ans="").update(registro_ans=None)
    HistoricalConvenio.objects.filter(registro_ans="").update(registro_ans=None)


def reverse_null_registro_ans(apps, schema_editor):
    HistoricalConvenio = apps.get_model("unidades", "HistoricalConvenio")
    HistoricalConvenio.objects.filter(registro_ans__isnull=True).update(registro_ans="")


class Migration(migrations.Migration):
    dependencies: ClassVar[list[tuple[str, str]]] = [
        ("unidades", "0001_initial"),
    ]

    operations: ClassVar[list] = [
        migrations.AlterField(
            model_name="convenio",
            name="registro_ans",
            field=models.CharField(
                blank=True,
                max_length=20,
                null=True,
                unique=True,
                verbose_name="Registro ANS",
            ),
        ),
        migrations.AlterField(
            model_name="historicalconvenio",
            name="registro_ans",
            field=models.CharField(
                blank=True,
                db_index=True,
                max_length=20,
                null=True,
                verbose_name="Registro ANS",
            ),
        ),
        migrations.RunPython(
            normalize_empty_registro_ans_to_null,
            reverse_null_registro_ans,
        ),
    ]
