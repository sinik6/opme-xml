# Generated for SDD remediacao-auditoria-completa

import django.contrib.postgres.indexes
import django.contrib.postgres.search
from django.db import migrations, models
from django.db.models import Count


def deduplicar_contas_e_normalizar_tipo_item(apps, schema_editor):
    ContaMedica = apps.get_model('contas', 'ContaMedica')
    ItemConta = apps.get_model('contas', 'ItemConta')
    HistoricalItemConta = apps.get_model('contas', 'HistoricalItemConta')
    Procedimento = apps.get_model('contas', 'Procedimento')

    # 1. Deduplicar possíveis ContaMedica com convenio IS NULL antes de aplicar nulls_distinct=False
    duplicadas = (
        ContaMedica.objects.filter(convenio__isnull=True)
        .values('unidade_id', 'numero_conta', 'numero_guia')
        .annotate(qtd=Count('id'))
        .filter(qtd__gt=1)
    )
    for grupo in duplicadas:
        contas = list(
            ContaMedica.objects.filter(
                unidade_id=grupo['unidade_id'],
                convenio__isnull=True,
                numero_conta=grupo['numero_conta'],
                numero_guia=grupo['numero_guia'],
            ).order_by('criado_em', 'id')
        )
        principal = contas[0]
        for extra in contas[1:]:
            ItemConta.objects.filter(conta_id=extra.id).update(conta_id=principal.id)
            Procedimento.objects.filter(conta_id=extra.id).update(conta_id=principal.id)
            extra.delete()

    # 2. Normalizar valores legados uppercase de tipo_item para lowercase
    mapa_legado = {
        'OPME': 'opme',
        'MEDICAMENTO': 'medicamento',
        'MATERIAL_COMUM': 'material_comum',
        'MATERIAL': 'material_comum',
        'material': 'material_comum',
        'TAXA_DIARIA': 'taxa_diaria',
        'AGREGADO_MAT_MED_OPME': 'agregado_mat_med_opme',
        'OUTRO': 'outro',
    }
    for antigo, novo in mapa_legado.items():
        ItemConta.objects.filter(tipo_item=antigo).update(tipo_item=novo)
        HistoricalItemConta.objects.filter(tipo_item=antigo).update(tipo_item=novo)


def criar_trigger_search_vector(apps, schema_editor):
    if schema_editor.connection.vendor != 'postgresql':
        return
    with schema_editor.connection.cursor() as cursor:
        cursor.execute(
            """
            UPDATE itens_conta
            SET search_vector = to_tsvector(
                'pg_catalog.portuguese',
                coalesce(descricao_normalizada, '') || ' ' ||
                coalesce(codigo_item, '') || ' ' ||
                coalesce(registro_anvisa, '') || ' ' ||
                coalesce(lote, '') || ' ' ||
                coalesce(fabricante, '')
            );
            """
        )
        cursor.execute(
            """
            DROP TRIGGER IF EXISTS trg_itens_conta_search_vector ON itens_conta;
            CREATE TRIGGER trg_itens_conta_search_vector
            BEFORE INSERT OR UPDATE OF descricao_normalizada, codigo_item, registro_anvisa, lote, fabricante
            ON itens_conta
            FOR EACH ROW EXECUTE FUNCTION tsvector_update_trigger(
                'search_vector',
                'pg_catalog.portuguese',
                'descricao_normalizada',
                'codigo_item',
                'registro_anvisa',
                'lote',
                'fabricante'
            );
            """
        )


def remover_trigger_search_vector(apps, schema_editor):
    if schema_editor.connection.vendor != 'postgresql':
        return
    with schema_editor.connection.cursor() as cursor:
        cursor.execute("DROP TRIGGER IF EXISTS trg_itens_conta_search_vector ON itens_conta;")


class Migration(migrations.Migration):

    dependencies = (
        ('contas', '0002_add_pg_trgm_indexes'),
    )

    operations = (
        migrations.RunPython(
            deduplicar_contas_e_normalizar_tipo_item,
            reverse_code=migrations.RunPython.noop,
        ),
        migrations.RemoveConstraint(
            model_name='contamedica',
            name='unique_conta_por_unidade_convenio',
        ),
        migrations.AddField(
            model_name='itemconta',
            name='search_vector',
            field=django.contrib.postgres.search.SearchVectorField(blank=True, null=True),
        ),
        migrations.AddIndex(
            model_name='itemconta',
            index=django.contrib.postgres.indexes.GinIndex(
                fields=['search_vector'],
                name='idx_itens_conta_search_vec',
            ),
        ),
        migrations.AddConstraint(
            model_name='contamedica',
            constraint=models.UniqueConstraint(
                fields=('unidade', 'convenio', 'numero_conta', 'numero_guia'),
                name='unique_conta_por_unidade_convenio',
                nulls_distinct=False,
            ),
        ),
        migrations.RunPython(
            criar_trigger_search_vector,
            reverse_code=remover_trigger_search_vector,
        ),
    )
