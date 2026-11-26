from django.db.models.signals import post_migrate
from django.dispatch import receiver


@receiver(post_migrate)
def criar_mapeamento_padrao_palmas(sender, **kwargs):
    from apps.importacao.models import MapeamentoColuna, TipoArquivo
    from apps.unidades.models import Unidade

    if sender.name == "apps.importacao":
        try:
            palmas = Unidade.objects.get(cnpj="11111111111111")
            MapeamentoColuna.objects.get_or_create(
                unidade=palmas,
                tipo_arquivo=TipoArquivo.XLSX,
                ativo=True,
                defaults={
                    "nome": "Palmas Medical — confirmados-itens",
                    "mapeamento": {
                        "Conta": "conta",
                        "Senha": "senha",
                        "Código Item": "codigo_item",
                        "Descrição": "descricao",
                        "Quantidade": "quantidade",
                        "Valor Processado Item": "valor_total",
                        "Valor Liberado Item": "valor_liberado",
                        "Valor Glosa Item": "valor_glosado",
                        "Atendimento": "data_atendimento",
                        "Código Procedimento": "codigo_procedimento",
                        "Descrição Procedimento": "descricao_procedimento",
                        "Motivo Glosa": "motivo_glosa",
                        "Justificativa": "justificativa",
                        "Registro ANVISA": "registro_anvisa",
                        "Lote": "lote",
                        "Fabricante": "fabricante",
                        "Código Operadora": "codigo_operadora",
                        "Valor RRG": "valor_rrg",
                        "Valor Mantido": "valor_mantido",
                        "Situação Item Tréplica": "situacao_item_treplica",
                        "Número Protocolo Alerta": "numero_protocolo_alerta",
                        "Classificação Cancelamento ERP": "classificacao_cancelamento_erp",
                    },
                },
            )
        except Unidade.DoesNotExist:
            pass
