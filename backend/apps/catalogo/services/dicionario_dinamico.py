"""Serviço de dicionário dinâmico — Camada 2 do motor híbrido OPME (Feature 016).

Fornece:
- `registrar_regra_dicionario`: upsert de RegraClassificacao com
  origem_regra='dicionario_usuario', owner=usuario, dicionario_dinamico=True,
  dentro de transaction.atomic + select_for_update (anti-corridade EC-01).
- `aplicar_regras_dicionario`: aplica regras do dicionário a um queryset de
  ItemConta, atualizando tipo_item quando há match por código/descrição.
"""

from django.db import transaction
from django.utils import timezone


def registrar_regra_dicionario(item, tipo_item, usuario, unidade_id=None):
    """Cadastra (ou atualiza) uma regra de classificação no dicionário dinâmico.

    Cria RegraClassificacao com:
      - origem_regra='dicionario_usuario'
      - owner=usuario
      - dicionario_dinamico=True
      - prioridade=100, ativo=True

    Usa select_for_update dentro de transaction.atomic para evitar corridas
    de criação concorrente (EC-01).

    Retorna (regra, created).
    """
    from apps.catalogo.models import RegraClassificacao, TipoItem, TipoRegra

    codigo_item = str(getattr(item, "codigo_item", "") or "").strip()
    descricao = str(getattr(item, "descricao", "") or "").strip()
    tipo_norm = TipoItem(tipo_item) if tipo_item else TipoItem.OUTRO

    with transaction.atomic():
        regra = (
            RegraClassificacao.objects.select_for_update()
            .filter(
                padrao=codigo_item,
                tipo_regra=TipoRegra.CODIGO_EXATO,
                owner=usuario,
            )
            .first()
        )

        if regra:
            regra.tipo_resultado = tipo_norm
            regra.origem_regra = "dicionario_usuario"
            regra.dicionario_dinamico = True
            regra.prioridade = 100
            regra.ativo = True
            regra.descricao = descricao
            regra.save()
            created = False
        else:
            regra = RegraClassificacao.objects.create(
                padrao=codigo_item,
                tipo_regra=TipoRegra.CODIGO_EXATO,
                tipo_resultado=tipo_norm,
                origem_regra="dicionario_usuario",
                dicionario_dinamico=True,
                prioridade=100,
                ativo=True,
                descricao=descricao,
                owner=usuario,
            )
            created = True

    return regra, created


def aplicar_regras_dicionario(queryset):
    """Aplica regras do dicionário dinâmico a um queryset de ItemConta.

    Para cada item, busca uma RegraClassificacao ativa com
    origem_regra='dicionario_usuario' que corresponda ao código do item
    (padrao) e atualiza tipo_item quando houver match.

    Retorna a quantidade de itens atualizados.
    """
    from apps.catalogo.models import RegraClassificacao, TipoRegra

    regras = (
        RegraClassificacao.objects.filter(
            origem_regra="dicionario_usuario",
            ativo=True,
            dicionario_dinamico=True,
            tipo_regra=TipoRegra.CODIGO_EXATO,
        )
        .values("padrao", "tipo_resultado")
    )

    mapa_regras: dict[str, str] = {}
    mapa_sem_zeros: dict[str, str] = {}
    for r in regras:
        padrao = (r["padrao"] or "").strip()
        tipo_res = r["tipo_resultado"]
        if not padrao:
            continue
        mapa_regras[padrao] = tipo_res
        sem_zeros = padrao.lstrip("0")
        if sem_zeros:
            mapa_sem_zeros.setdefault(sem_zeros, tipo_res)

    agora = timezone.now()
    atualizados = []
    for item in queryset:
        if getattr(item, "classificacao_origem", None) == "manual":
            continue
        cod = (item.codigo_item or "").strip()
        novo_tipo = mapa_regras.get(cod) or mapa_sem_zeros.get(cod.lstrip("0"))
        if novo_tipo and item.tipo_item != novo_tipo:
            item.tipo_item = novo_tipo
            item.classificacao_origem = "dicionario_usuario"
            item.classificacao_score = 100
            item.classificacao_motivo = "Aplicado por regra do catálogo SERVIR"
            item.atualizado_em = agora
            atualizados.append(item)

    if atualizados:
        from apps.contas.models import ItemConta

        ItemConta.objects.bulk_update(
            atualizados,
            [
                "tipo_item",
                "classificacao_origem",
                "classificacao_score",
                "classificacao_motivo",
                "atualizado_em",
            ],
            batch_size=500,
        )

    return len(atualizados)
