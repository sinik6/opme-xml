from django.db.models.signals import post_migrate
from django.dispatch import receiver


@receiver(post_migrate)
def criar_motivos_glosa_padrao(sender, **kwargs):
    from apps.glosas.models import CategoriaMotivoGlosa, MotivoGlosa

    if sender.name == "apps.glosas":
        motivos = [
            {
                "codigo": "1705",
                "descricao": "Valor apresentado a maior",
                "categoria": CategoriaMotivoGlosa.PRECO_TABELA,
            },
            {
                "codigo": "1702",
                "descricao": "Procedimento não coberto",
                "categoria": CategoriaMotivoGlosa.TECNICA,
            },
            {
                "codigo": "1703",
                "descricao": "Material não autorizado",
                "categoria": CategoriaMotivoGlosa.AUTORIZACAO,
            },
            {
                "codigo": "1704",
                "descricao": "Documentação incompleta",
                "categoria": CategoriaMotivoGlosa.DOCUMENTACAO,
            },
            {
                "codigo": "1706",
                "descricao": "Quantidade excedente",
                "categoria": CategoriaMotivoGlosa.TECNICA,
            },
            {
                "codigo": "1707",
                "descricao": "Procedimento não realizado",
                "categoria": CategoriaMotivoGlosa.TECNICA,
            },
            {
                "codigo": "1708",
                "descricao": "Valor de tabela incorreto",
                "categoria": CategoriaMotivoGlosa.PRECO_TABELA,
            },
            {
                "codigo": "1709",
                "descricao": "Material não consta na guia",
                "categoria": CategoriaMotivoGlosa.DOCUMENTACAO,
            },
            {
                "codigo": "1710",
                "descricao": "Guia de autorização inválida",
                "categoria": CategoriaMotivoGlosa.AUTORIZACAO,
            },
            {
                "codigo": "1711",
                "descricao": "Paciente não elegível",
                "categoria": CategoriaMotivoGlosa.ADMINISTRATIVA,
            },
        ]
        for m in motivos:
            MotivoGlosa.objects.get_or_create(
                codigo=m["codigo"],
                defaults={
                    "descricao": m["descricao"],
                    "categoria": m["categoria"],
                },
            )
