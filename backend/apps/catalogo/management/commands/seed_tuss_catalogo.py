"""
Comando para popular o catálogo OPME (TUSS) a partir de CSV oficial da ANS.

Uso:
    python manage.py seed_tuss_catalogo --arquivo=tuss_opme.csv
    python manage.py seed_tuss_catalogo --criar-exemplo
"""
import csv
from datetime import date
from io import StringIO

from django.core.management.base import BaseCommand, CommandError

from apps.catalogo.models import CatalogoOPME, TipoItem


class Command(BaseCommand):
    help = 'Popula o catálogo OPME (TUSS) a partir de arquivo CSV'

    def add_arguments(self, parser):
        parser.add_argument(
            '--arquivo',
            type=str,
            help='Caminho para arquivo CSV com colunas: codigo_tuss,descricao,tipo,eh_opme,vigencia_inicio,vigencia_fim'
        )
        parser.add_argument(
            '--criar-exemplo',
            action='store_true',
            help='Cria arquivo CSV de exemplo com códigos TUSS conhecidos'
        )
        parser.add_argument(
            '--limpar',
            action='store_true',
            help='Limpa catálogo existente antes de importar'
        )

    def handle(self, *args, **options):
        if options['criar_exemplo']:
            self.criar_arquivo_exemplo()
            return

        arquivo = options['arquivo']
        if not arquivo:
            raise CommandError('Forneça --arquivo ou use --criar-exemplo')

        if options['limpar']:
            self.stdout.write('Limpando catálogo existente...')
            CatalogoOPME.objects.all().delete()

        self.importar_csv(arquivo)

    def criar_arquivo_exemplo(self):
        """Cria arquivo CSV de exemplo com códigos TUSS tabela 19 (OPME/Materiais)."""
        import os

        # Códigos TUSS conhecidos (exemplos reais da tabela 19 ANS)
        dados_exemplo = [
            # OPMEs - Próteses e Órteses
            ('1900000001', 'PROTESE DE QUADRIL CIMENTADA', 'opme', True),
            ('1900000002', 'PROTESE DE QUADRIL NAO CIMENTADA', 'opme', True),
            ('1900000003', 'PROTESE DE JOELHO TOTAL', 'opme', True),
            ('1900000004', 'PROTESE DE OMBRO', 'opme', True),
            ('1900000005', 'ORTESSE DE COLUNA CERVICAL', 'opme', True),
            ('1900000006', 'ORTESSE DE COLUNA LOMBAR', 'opme', True),
            # OPMEs - Cardiovascular
            ('1900000010', 'STENT CORONARIANO FARMACOATIVO', 'opme', True),
            ('1900000011', 'STENT CORONARIANO CONVENCIONAL', 'opme', True),
            ('1900000012', 'VALVULA CARDIACA BIOLOGICA', 'opme', True),
            ('1900000013', 'VALVULA CARDIACA MECANICA', 'opme', True),
            ('1900000014', 'MARCAPASSO CARDIACO DUPLA CAMARA', 'opme', True),
            ('1900000015', 'DESFIBRILADOR IMPLantavel (CDI)', 'opme', True),
            ('1900000016', 'ELETRODO PARA MARCAPASSO', 'opme', True),
            ('1900000017', 'BALAO DE ANGIOPLASTIA CORONARIANA', 'opme', True),
            # OPMEs - Ortopedia (parafusos, placas)
            ('1900000020', 'PARAFUSO CANULADO 6.5MM', 'opme', True),
            ('1900000021', 'PARAFUSO CORTICAL 3.5MM', 'opme', True),
            ('1900000022', 'PLACA DE TITANIO PARA FRAUTRA', 'opme', True),
            ('1900000023', 'PINO DE KIRSCHNER', 'opme', True),
            ('1900000024', 'FIO GUIA ORTOPEDICO', 'opme', True),
            ('1900000025', 'CAGE INTERSOMATICA LOMBAR', 'opme', True),
            ('1900000026', 'ENXERTO OSSEO SINTETICO', 'opme', True),
            ('1900000027', 'ANCORA DE SUTURA', 'opme', True),
            # OPMEs - Neuro
            ('1900000030', 'SHUNT VENTRICULOPERITONEAL', 'opme', True),
            ('1900000031', 'VALVULA PROGRAMAVEL PARA HIDROCEFALIA', 'opme', True),
            # OPMEs - Oftalmologia
            ('1900000040', 'LENTE INTRAOCULAR DOBRavel', 'opme', True),
            ('1900000041', 'ANEL INTRASTROMAL PARA CERATOCONE', 'opme', True),
            # OPMEs - Cirurgia Geral
            ('1900000050', 'GRAMPEADOR LINEAR 60MM', 'opme', True),
            ('1900000051', 'RECARGA GRAMPEADOR 60MM', 'opme', True),
            ('1900000052', 'CLIP TITANIO LIGADURA', 'opme', True),
            ('1900000053', 'SELANTE BIOLOGICO FIBRINA', 'opme', True),
            ('1900000054', 'COLA BIOLOGICA CIANOACRILATO', 'opme', True),
            ('1900000055', 'MEMBRANA REGENERACAO OSEA', 'opme', True),
            # OPMEs - Urologia
            ('1900000060', 'STENT URETERAL DUOLO J', 'opme', True),
            ('1900000061', 'CATETER DUPOLO J', 'opme', True),
            # Materiais Comuns (não OPME) - Tabela 19
            ('1900000100', 'LUVA CIRURGICA ESTERIL', 'material_comum', False),
            ('1900000101', 'MACARA CIRURGICA', 'material_comum', False),
            ('1900000102', 'AVENTAL CIRURGICO DESCARTAVEL', 'material_comum', False),
            ('1900000103', 'GAZE ESTERIL 7.5X7.5CM', 'material_comum', False),
            ('1900000104', 'ALGODAO HIDROFILO', 'material_comum', False),
            ('1900000105', 'ESPARADRAPO HIPOALEGENICO', 'material_comum', False),
            ('1900000106', 'CURATIVO TRANSPARENTE', 'material_comum', False),
            ('1900000107', 'SERINGA 10ML', 'material_comum', False),
            ('1900000108', 'AGULHA HIPODERMICA 25X7', 'material_comum', False),
            ('1900000109', 'TONEL PARA SORO', 'material_comum', False),
            ('1900000110', 'EQUIPO INFUSAO', 'material_comum', False),
            ('1900000111', 'BURETROL', 'material_comum', False),
            ('1900000112', 'SORO FISIOLOGICO 0.9% 500ML', 'material_comum', False),
            ('1900000113', 'SOLUCAO GLICOSADA 5% 500ML', 'material_comum', False),
            ('1900000114', 'CATETER VENOSO PERIFERICO 20G', 'material_comum', False),
            ('1900000115', 'COMPRESSA ESTERIL', 'material_comum', False),
            ('1900000116', 'FITA ADESIVA MICROPORE', 'material_comum', False),
            # Códigos agregados (conforme análise real)
            ('88888882', 'MAT/MED/OPME AGREGADO TIPO 1', 'agregado_mat_med_opme', True),
            ('88888883', 'MAT/MED/OPME AGREGADO TIPO 2', 'agregado_mat_med_opme', True),
        ]

        output_path = os.path.join(os.getcwd(), 'tuss_catalogo_exemplo.csv')
        with open(output_path, 'w', newline='', encoding='utf-8') as f:
            writer = csv.writer(f)
            writer.writerow(['codigo_tuss', 'descricao', 'tipo', 'eh_opme', 'vigencia_inicio', 'vigencia_fim'])
            for codigo, desc, tipo, eh_opme in dados_exemplo:
                writer.writerow([codigo, desc, tipo, 'true' if eh_opme else 'false', '2020-01-01', ''])

        self.stdout.write(self.style.SUCCESS(f'Arquivo de exemplo criado: {output_path}'))
        self.stdout.write(f'Total de {len(dados_exemplo)} códigos de exemplo')
        self.stdout.write('Edite o arquivo e rode: python manage.py seed_tuss_catalogo --arquivo=tuss_catalogo_exemplo.csv')

    def importar_csv(self, arquivo_path):
        """Importa catálogo OPME de arquivo CSV."""
        import os

        if not os.path.exists(arquivo_path):
            raise CommandError(f'Arquivo não encontrado: {arquivo_path}')

        self.stdout.write(f'Importando catálogo de: {arquivo_path}')

        with open(arquivo_path, 'r', encoding='utf-8') as f:
            reader = csv.DictReader(f)
            criados = 0
            atualizados = 0
            erros = []

            for row_num, row in enumerate(reader, start=2):
                try:
                    codigo_tuss = row.get('codigo_tuss', '').strip()
                    descricao = row.get('descricao', '').strip()
                    tipo = row.get('tipo', '').strip()
                    eh_opme = row.get('eh_opme', 'false').lower() in ('true', '1', 'sim', 'yes')
                    vigencia_inicio = row.get('vigencia_inicio', '').strip()
                    vigencia_fim = row.get('vigencia_fim', '').strip()

                    if not codigo_tuss or not descricao or not tipo:
                        erros.append(f'Linha {row_num}: campos obrigatórios faltando (codigo_tuss, descricao, tipo)')
                        continue

                    if tipo not in TipoItem.values:
                        erros.append(f'Linha {row_num}: tipo inválido "{tipo}". Valores: {TipoItem.values}')
                        continue

                    vig_inicio = date.fromisoformat(vigencia_inicio) if vigencia_inicio else date(2020, 1, 1)
                    vig_fim = date.fromisoformat(vigencia_fim) if vigencia_fim else None

                    obj, created = CatalogoOPME.objects.update_or_create(
                        codigo_tuss=codigo_tuss,
                        defaults={
                            'descricao': descricao,
                            'tipo': tipo,
                            'eh_opme': eh_opme,
                            'vigencia_inicio': vig_inicio,
                            'vigencia_fim': vig_fim,
                            'ativo': True,
                        }
                    )
                    # Normalizar descrição
                    obj.descricao_normalizada = self._normalizar_descricao(descricao)
                    obj.save(update_fields=['descricao_normalizada'])

                    if created:
                        criados += 1
                    else:
                        atualizados += 1

                except Exception as e:
                    erros.append(f'Linha {row_num}: {str(e)}')

            self.stdout.write(self.style.SUCCESS(
                f'Importação concluída: {criados} criados, {atualizados} atualizados'
            ))

            if erros:
                self.stdout.write(self.style.WARNING(f'Erros ({len(erros)}):'))
                for erro in erros[:20]:
                    self.stdout.write(f'  - {erro}')

    def _normalizar_descricao(self, desc: str) -> str:
        import unicodedata
        import re
        if not desc:
            return ''
        desc = desc.upper()
        desc = unicodedata.normalize('NFD', desc)
        desc = ''.join(c for c in desc if unicodedata.category(c) != 'Mn')
        desc = re.sub(r'[^\w\s]', ' ', desc)
        desc = re.sub(r'\s+', ' ', desc)
        return desc.strip()