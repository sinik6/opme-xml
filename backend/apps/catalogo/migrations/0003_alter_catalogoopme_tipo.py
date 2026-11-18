# Generated for SDD remediacao-auditoria-completa

from django.db import migrations, models


def normalizar_tipo_catalogo_opme(apps, schema_editor):
    CatalogoOPME = apps.get_model('catalogo', 'CatalogoOPME')
    CatalogoOPME.objects.filter(tipo='material').update(tipo='material_comum')


def criar_indice_trgm_catalogo_opme(apps, schema_editor):
    if schema_editor.connection.vendor != 'postgresql':
        return
    with schema_editor.connection.cursor() as cursor:
        cursor.execute("CREATE EXTENSION IF NOT EXISTS pg_trgm;")
        cursor.execute(
            """
            CREATE INDEX IF NOT EXISTS idx_catalogo_opme_desc_trgm
            ON catalogo_opme USING GIN (descricao gin_trgm_ops);
            """
        )


def remover_indice_trgm_catalogo_opme(apps, schema_editor):
    if schema_editor.connection.vendor != 'postgresql':
        return
    with schema_editor.connection.cursor() as cursor:
        cursor.execute("DROP INDEX IF EXISTS idx_catalogo_opme_desc_trgm;")


class Migration(migrations.Migration):

    dependencies = (
        ('catalogo', '0002_catalogoopme_classificacaorevisao'),
        ('contas', '0002_add_pg_trgm_indexes'),
    )

    operations = (
        migrations.AlterField(
            model_name='catalogoopme',
            name='tipo',
            field=models.CharField(
                choices=[
                    ('opme', 'OPME'),
                    ('material_comum', 'Material Comum'),
                    ('material', 'Material Comum (Legado)'),
                    ('medicamento', 'Medicamento'),
                ],
                max_length=20,
                verbose_name='tipo',
            ),
        ),
        migrations.RunPython(
            normalizar_tipo_catalogo_opme,
            reverse_code=migrations.RunPython.noop,
        ),
        migrations.RunPython(
            criar_indice_trgm_catalogo_opme,
            reverse_code=remover_indice_trgm_catalogo_opme,
        ),
    )
