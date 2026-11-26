from django.db.models.signals import post_migrate
from django.dispatch import receiver


@receiver(post_migrate)
def criar_regras_classificacao_padrao(sender, **kwargs):
    from apps.catalogo.models import RegraClassificacao, TipoItem, TipoRegra

    if sender.name == "apps.catalogo":
        regras = [
            # Camada 2: Regras por tabela/faixa de código
            {
                "tipo_regra": TipoRegra.PREFIXO_CODIGO,
                "padrao": "0000",
                "tipo_resultado": TipoItem.MATERIAL_COMUM,
                "prioridade": 80,
                "descricao": "Códigos internos iniciando com 0000 (material/medicamento comum)",
            },
            {
                "tipo_regra": TipoRegra.PREFIXO_CODIGO,
                "padrao": "8888888",
                "tipo_resultado": TipoItem.AGREGADO_MAT_MED_OPME,
                "prioridade": 100,
                "descricao": "Códigos de agregado OPME (88888882, 88888883)",
            },
            # Camada 4: Palavras-chave para OPME
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "prótese|protese",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Próteses",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "ór tese|ortese",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Órteses",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "stent",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Stents",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "parafuso",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Parafusos",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "placa",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Placas",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "cage",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Cages",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "enxerto",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Enxertos",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "fio.guia|fio guia",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 70,
                "descricao": "Fios-guia",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "cateter",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 60,
                "descricao": "Cateteres específicos",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "marcapasso",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 80,
                "descricao": "Marcapassos",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "válvula|valvula",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 75,
                "descricao": "Válvulas cardíacas",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "desfibrilador",
                "tipo_resultado": TipoItem.OPME,
                "prioridade": 80,
                "descricao": "Desfibriladores",
            },
            # Palavras-chave para Medicamento
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "soro|glicose|cloreto|rjing",
                "tipo_resultado": TipoItem.MEDICAMENTO,
                "prioridade": 60,
                "descricao": "Soros e soluções",
            },
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "dipirona|paracetamol|tramadol|morfina|fentanil",
                "tipo_resultado": TipoItem.MEDICAMENTO,
                "prioridade": 70,
                "descricao": "Analgésicos comuns",
            },
            # Palavras-chave para Material Comum
            {
                "tipo_regra": TipoRegra.PALAVRA_CHAVE,
                "padrao": "seringa|agulha|gazes|curativo|esparadrapo|algodão",
                "tipo_resultado": TipoItem.MATERIAL_COMUM,
                "prioridade": 60,
                "descricao": "Materiais de curativo e descartáveis",
            },
        ]

        for r in regras:
            RegraClassificacao.objects.get_or_create(
                tipo_regra=r["tipo_regra"],
                padrao=r["padrao"],
                defaults={
                    "tipo_resultado": r["tipo_resultado"],
                    "prioridade": r["prioridade"],
                    "descricao": r["descricao"],
                },
            )
