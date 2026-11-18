from datetime import date

from django.core.management.base import BaseCommand

from apps.catalogo.models import CatalogoOPME


class Command(BaseCommand):
    help = 'Popula o catálogo OPME mestre com dados iniciais'

    def handle(self, *args, **options):
        catalogo_data = [
            # OPME - Stents
            {'codigo_tuss': '40801010', 'descricao': 'STENT CORONARIANO FARMACOLÓGICO', 'tipo': 'opme',
             'palavras_chave': ['stent', 'farmacologico', 'farmacológico', 'eluição', 'elucao', 'drug eluting', 'sirolimus', 'everolimus', 'zotarolimus', 'biolimus']},
            {'codigo_tuss': '40801011', 'descricao': 'STENT CORONARIANO CONVENCIONAL (METAL NÚ)', 'tipo': 'opme',
             'palavras_chave': ['stent', 'convencional', 'metal nu', 'metal nú', 'bare metal', 'bms']},
            {'codigo_tuss': '40801012', 'descricao': 'STENT PERIFÉRICO', 'tipo': 'opme',
             'palavras_chave': ['stent', 'periferico', 'periférico', 'ilíaco', 'iliaco', 'femoral', 'poplíteo', 'popliteo']},
            {'codigo_tuss': '40801013', 'descricao': 'STENT BILIAR', 'tipo': 'opme',
             'palavras_chave': ['stent', 'biliar', 'bilhar', 'colangiografia', 'dreno biliar']},
            {'codigo_tuss': '40801014', 'descricao': 'STENT URETROL', 'tipo': 'opme',
             'palavras_chave': ['stent', 'ureteral', 'ureter', 'duplo j', 'double j', 'pj', 'pig-tail', 'pigtail']},
            {'codigo_tuss': '40801015', 'descricao': 'STENT TRQUEAL', 'tipo': 'opme',
             'palavras_chave': ['stent', 'traqueal', 'traqueia', 'bronquial', 'via aérea', 'via aerea']},
            {'codigo_tuss': '40801016', 'descricao': 'STENT ESOFÁGICO', 'tipo': 'opme',
             'palavras_chave': ['stent', 'esofagico', 'esofágico', 'esôfago', 'esofago', 'esofageal']},
            
            # OPME - Próteses
            {'codigo_tuss': '40802010', 'descricao': 'PRÓTESE DE QUADRIL TOTAL', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'quadril', 'coxofemoral', 'total', 'artroplastia', 'fêmur', 'femur', 'acetábulo', 'acetabulo']},
            {'codigo_tuss': '40802011', 'descricao': 'PRÓTESE DE JOELHO TOTAL', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'joelho', 'total', 'artroplastia', 'fêmur', 'femur', 'tíbia', 'tibia', 'patela']},
            {'codigo_tuss': '40802012', 'descricao': 'PRÓTESE DE OMBRO', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'ombro', 'escapuloumeral', 'reverso', 'anatômica', 'anatomica']},
            {'codigo_tuss': '40802013', 'descricao': 'PRÓTESE VALVAR CARDÍACA MECÂNICA', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'valvar', 'valva', 'cardíaca', 'cardíaca', 'mecanica', 'mecânica', 'mitral', 'aórtica', 'aortica']},
            {'codigo_tuss': '40802014', 'descricao': 'PRÓTESE VALVAR CARDÍACA BIOLÓGICA', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'valvar', 'valva', 'biologica', 'biológica', 'porcina', 'bovina', 'pericardio', 'pericárdio']},
            {'codigo_tuss': '40802015', 'descricao': 'PRÓTESE VASCULAR (ENXERTO)', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'vascular', 'enxerto', 'dacron', 'ptfe', 'goretex', 'aorta', 'iliaca', 'femoral']},
            {'codigo_tuss': '40802016', 'descricao': 'PRÓTESE DE PÊNIS', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'penis', 'pênis', 'inflavel', 'inflável', 'maleavel', 'maleável']},
            {'codigo_tuss': '40802017', 'descricao': 'PRÓTESE MAMÁRIA', 'tipo': 'opme',
             'palavras_chave': ['protese', 'prótese', 'mamaria', 'mamária', 'mama', 'silicone', 'salina', 'texturizada', 'lisa']},
            
            # OPME - Parafusos e Placas
            {'codigo_tuss': '40803010', 'descricao': 'PARAFUSO CORTICAL', 'tipo': 'opme',
             'palavras_chave': ['parafuso', 'cortical', 'cortical', 'rosca', 'trosca', 'cortical']},
            {'codigo_tuss': '40803011', 'descricao': 'PARAFUSO ESPONJOSO', 'tipo': 'opme',
             'palavras_chave': ['parafuso', 'esponjoso', 'cancellous', 'esponjoso', 'metáfise', 'metafise']},
            {'codigo_tuss': '40803012', 'descricao': 'PARAFUSO CANULADO', 'tipo': 'opme',
             'palavras_chave': ['parafuso', 'canulado', 'canulado', 'guia', 'fio guia', 'percutaneo', 'percutâneo']},
            {'codigo_tuss': '40803013', 'descricao': 'PARAFUSO PEDICULAR', 'tipo': 'opme',
             'palavras_chave': ['parafuso', 'pedicular', 'pedículo', 'pediculo', 'coluna', 'vértebra', 'vertebra', 'instrumentação', 'instrumentacao']},
            {'codigo_tuss': '40803014', 'descricao': 'PLACA DE FIXAÇÃO', 'tipo': 'opme',
             'palavras_chave': ['placa', 'fixacao', 'fixação', 'osteossíntese', 'osteossintese', 'compressão', 'compressao', 'neutralização', 'neutralizacao']},
            {'codigo_tuss': '40803015', 'descricao': 'PLACA BLOQUEADA (LOCKING PLATE)', 'tipo': 'opme',
             'palavras_chave': ['placa', 'bloqueada', 'locking', 'angular', 'estável', 'estavel', 'variável', 'variavel']},
            {'codigo_tuss': '40803016', 'descricao': 'HASTE INTRAMEDULAR', 'tipo': 'opme',
             'palavras_chave': ['haste', 'intramedular', 'intramedular', 'fêmur', 'femur', 'tíbia', 'tibia', 'úmero', 'úmero', 'bloqueio', 'travamento']},
            {'codigo_tuss': '40803017', 'descricao': 'PINO DE KIRSCHNER (FIO K)', 'tipo': 'opme',
             'palavras_chave': ['pino', 'kirschner', 'fio k', 'fio-k', 'kirschner', 'provisório', 'provisorio', 'temporário', 'temporario']},
            {'codigo_tuss': '40803018', 'descricao': 'CAGE LOMBAR (INTERCORPORAL)', 'tipo': 'opme',
             'palavras_chave': ['cage', 'lombar', 'intercorporal', 'tlif', 'plif', 'alif', 'xlif', 'fusion', 'fusión', 'artrodese']},
            {'codigo_tuss': '40803019', 'descricao': 'CAGE CERVICAL', 'tipo': 'opme',
             'palavras_chave': ['cage', 'cervical', 'acdf', 'intercorporal', 'artrodese', 'coluna cervical']},
            
            # OPME - Marcapasso e CDI
            {'codigo_tuss': '40804010', 'descricao': 'MARCAPASSO TEMPORÁRIO', 'tipo': 'opme',
             'palavras_chave': ['marcapasso', 'temporario', 'temporário', 'externo', 'transvenoso', 'transvenoso']},
            {'codigo_tuss': '40804011', 'descricao': 'MARCAPASSO PERMANENTE UNICAMARAL', 'tipo': 'opme',
             'palavras_chave': ['marcapasso', 'permanente', 'unicameral', 'único', 'ventricular', 'atrial']},
            {'codigo_tuss': '40804012', 'descricao': 'MARCAPASSO PERMANENTE BICAMARAL', 'tipo': 'opme',
             'palavras_chave': ['marcapasso', 'permanente', 'bicameral', 'dual', 'DDD', 'VDD']},
            {'codigo_tuss': '40804013', 'descricao': 'MARCAPASSO PARA RESSINCRONIZAÇÃO (CRT-P)', 'tipo': 'opme',
             'palavras_chave': ['marcapasso', 'ressincronizacao', 'ressincronização', 'crt', 'triventricular', 'biventricular', 'insuficiência', 'insuficiencia']},
            {'codigo_tuss': '40804014', 'descricao': 'DESFIBRILADOR IMPLANTÁVEL (CDI/ICD)', 'tipo': 'opme',
             'palavras_chave': ['desfibrilador', 'cdi', 'icd', 'desfibrilador', 'choque', 'taquicardia', 'fibrilação', 'fibrilação']},
            {'codigo_tuss': '40804015', 'descricao': 'DESFIBRILADOR PARA RESSINCRONIZAÇÃO (CRT-D)', 'tipo': 'opme',
             'palavras_chave': ['desfibrilador', 'ressincronizacao', 'ressincronização', 'crt-d', 'crt d', 'biventricular']},
            {'codigo_tuss': '40804016', 'descricao': 'ELETRODO MARCA-PASSO', 'tipo': 'opme',
             'palavras_chave': ['eletrodo', 'marcapasso', 'marca-passo', 'átrio', 'atrio', 'ventrículo', 'ventriculo', 'bipolar', 'unipolar', 'ativa', 'passiva']},
            {'codigo_tuss': '40804017', 'descricao': 'ELETRODO CDI', 'tipo': 'opme',
             'palavras_chave': ['eletrodo', 'cdi', 'icd', 'desfibrilador', 'bobina', 'choque', 'alta energia', 'baixa energia']},
            
            # OPME - Válvulas e Shunts
            {'codigo_tuss': '40805010', 'descricao': 'VÁLVULA DE SHUNT VENTRICULOPERITONEAL (VP)', 'tipo': 'opme',
             'palavras_chave': ['valvula', 'válvula', 'shunt', 'vp', 'ventriculoperitoneal', 'hidrocefalia', 'pressão', 'pressao', 'programável', 'programavel']},
            {'codigo_tuss': '40805011', 'descricao': 'SHUNT VENTRICULOATRIAL (VA)', 'tipo': 'opme',
             'palavras_chave': ['shunt', 'va', 'ventriculoatrial', 'atrial', 'coração', 'coracao']},
            {'codigo_tuss': '40805012', 'descricao': 'SHUNT LUMBOPERITONEAL', 'tipo': 'opme',
             'palavras_chave': ['shunt', 'lomboperitoneal', 'lombar', 'peritoneal']},
            
            # OPME - Malhas e Telas
            {'codigo_tuss': '40806010', 'descricao': 'TELA DE POLIPROPILENO (HERNIA)', 'tipo': 'opme',
             'palavras_chave': ['tela', 'malha', 'polipropileno', 'hernia', 'hérnia', 'abdominal', 'incisional', 'umbilical', 'inguinal', 'femoral']},
            {'codigo_tuss': '40806011', 'descricao': 'TELA DE POLIÉSTER', 'tipo': 'opme',
             'palavras_chave': ['tela', 'malha', 'poliester', 'poliéster', 'poliéster', 'reforçada', 'reforcada']},
            {'codigo_tuss': '40806012', 'descricao': 'TELA DE PTFE (GORE-TEX)', 'tipo': 'opme',
             'palavras_chave': ['tela', 'malha', 'ptfe', 'goretex', 'gore-tex', 'expandido', 'eptfe', 'biocompatível', 'biocompatível']},
            {'codigo_tuss': '40806013', 'descricao': 'TELA ABSORVÍVEL', 'tipo': 'opme',
             'palavras_chave': ['tela', 'malha', 'absorvivel', 'absorvível', 'vicryl', 'poliglactina', 'reabsorvível']},
            
            # OPME - Enxertos Vasculares
            {'codigo_tuss': '40807010', 'descricao': 'ENXERTO VASCULAR DACRON', 'tipo': 'opme',
             'palavras_chave': ['enxerto', 'vascular', 'dacron', 'aorta', 'iliaca', 'femoral', 'bifurcado', 'tubular']},
            {'codigo_tuss': '40807011', 'descricao': 'ENXERTO VASCULAR PTFE', 'tipo': 'opme',
             'palavras_chave': ['enxerto', 'vascular', 'ptfe', 'goretex', 'abaixo joelho', 'infringuinal']},
            {'codigo_tuss': '40807012', 'descricao': 'ENXERTO DE VEIA SEFENA', 'tipo': 'opme',
             'palavras_chave': ['enxerto', 'veia', 'safena', 'autólogo', 'autologo', 'ponte', 'bypass', 'mamária', 'mamaria', 'radial']},
            
            # OPME - Drenos e Cateteres Especiais
            {'codigo_tuss': '40808010', 'descricao': 'DRENO DE TÓRAX', 'tipo': 'opme',
             'palavras_chave': ['dreno', 'torax', 'tórax', 'pleural', 'pneumotórax', 'hemotórax', 'empema', 'aspiração', 'aspiracao']},
            {'codigo_tuss': '40808011', 'descricao': 'CATETER DE HICKMAN / PORT-A-CATH', 'tipo': 'opme',
             'palavras_chave': ['cateter', 'hickman', 'port-a-cath', 'portacath', 'porto', 'totalmente implantável', 'implantavel', 'túnel', 'tunel']},
            {'codigo_tuss': '40808012', 'descricao': 'PICC (CATETER CENTRAL DE INSERÇÃO PERIFÉRICA)', 'tipo': 'opme',
             'palavras_chave': ['picc', 'cateter', 'central', 'inserção', 'insercao', 'periférica', 'periferica', 'braço', 'braco', 'basílica', 'basilica', 'cefálica', 'cefalica']},
            {'codigo_tuss': '40808013', 'descricao': 'CATETER DE DIÁLISE (PERMANENTE/TEMPORÁRIO)', 'tipo': 'opme',
             'palavras_chave': ['cateter', 'dialise', 'diálise', 'hemodiálise', 'hemodialise', 'duplo lúmen', 'duplo lumen', 'temporario', 'temporário', 'permanente']},
            
            # Materiais Comuns
            {'codigo_tuss': '40901010', 'descricao': 'GAZE ESTÉRIL', 'tipo': 'material',
             'palavras_chave': ['gaze', 'estéril', 'esteril', 'compressa', 'curativo']},
            {'codigo_tuss': '40901011', 'descricao': 'ALGODÃO', 'tipo': 'material',
             'palavras_chave': ['algodao', 'algodão', 'hidrófilo', 'hidrofilo']},
            {'codigo_tuss': '40901012', 'descricao': 'BANDAGEM / ATADURA', 'tipo': 'material',
             'palavras_chave': ['bandagem', 'atadura', 'crepe', 'elástica', 'elastica', 'adesiva']},
            {'codigo_tuss': '40901013', 'descricao': 'ESPARADRAPO / FITA ADESIVA', 'tipo': 'material',
             'palavras_chave': ['esparadrapo', 'fita', 'adesiva', 'micropore', 'transpore', 'hipoalergênica', 'hipoalergênica']},
            {'codigo_tuss': '40901014', 'descricao': 'SERINGA DESCARTÁVEL', 'tipo': 'material',
             'palavras_chave': ['seringa', 'descartavel', 'descartável', 'luer', 'lock', 'slip', 'insulina', 'tuberculina']},
            {'codigo_tuss': '40901015', 'descricao': 'AGULHA HIPODÉRMICA', 'tipo': 'material',
             'palavras_chave': ['agulha', 'hipodermica', 'hipodérmica', 'gauge', 'calibre', 'descartável', 'descartavel']},
            {'codigo_tuss': '40901016', 'descricao': 'EQUIPO DE SORO / INFUSÃO', 'tipo': 'material',
             'palavras_chave': ['equipo', 'soro', 'infusao', 'infusão', 'gotejador', 'regulador', 'filtro', 'agulha', 'perfurador']},
            {'codigo_tuss': '40901017', 'descricao': 'SOLUÇÃO FISIOLÓGICA / SORO', 'tipo': 'material',
             'palavras_chave': ['soro', 'fisiologico', 'fisiológico', '0,9%', 'cloreto', 'sódio', 'sodio', 'ringer', 'lactato', 'glicose', 'glucose']},
            {'codigo_tuss': '40901018', 'descricao': 'LUVA DE PROCEDIMENTO / CIRÚRGICA', 'tipo': 'material',
             'palavras_chave': ['luva', 'procedimento', 'cirurgica', 'cirúrgica', 'látex', 'latex', 'nitrílica', 'nitrilica', 'vinil', 'estéril', 'esteril']},
            {'codigo_tuss': '40901019', 'descricao': 'MÁSCARA / GORRO / AVENTAL', 'tipo': 'material',
             'palavras_chave': ['mascara', 'máscara', 'gorro', 'avental', 'campo', 'cirúrgico', 'cirurgico', 'descartável', 'descartavel', 'tnt', 'não tecido', 'nao tecido']},
            {'codigo_tuss': '40901020', 'descricao': 'FIO DE SUTURA (VICRYL, PROLENE, NYLON, SILK)', 'tipo': 'material',
             'palavras_chave': ['fio', 'sutura', 'vicryl', 'prolene', 'nylon', 'silk', 'catgut', 'pd', 'monocryl', 'absorvivel', 'absorvível', 'não absorvivel', 'nao absorvivel']},
            {'codigo_tuss': '40901021', 'descricao': 'BISTURI / LÂMINA / CABO', 'tipo': 'material',
             'palavras_chave': ['bisturi', 'lamina', 'lâmina', 'cabo', 'bisturi', 'descartável', 'descartavel', '10', '11', '15', '20', '21', '22', '23', '24']},
            
            # Medicamentos
            {'codigo_tuss': '41001010', 'descricao': 'ANTIBIÓTICO ENDOVENOSO', 'tipo': 'medicamento',
             'palavras_chave': ['antibiotico', 'antibiótico', 'ceftriaxona', 'cefepime', 'meropenem', 'piperacilina', 'tazobactam', 'vancomicina', 'gentamicina', 'amoxicilina', 'clavulanato']},
            {'codigo_tuss': '41001011', 'descricao': 'ANTI-INFLAMATÓRIO / ANALGÉSICO EV', 'tipo': 'medicamento',
             'palavras_chave': ['antiinflamatorio', 'anti-inflamatório', 'analgesico', 'analgésico', 'dipirona', 'paracetamol', 'ketorolaco', 'diclofenaco', 'ibuprofeno', 'nimesulida']},
            {'codigo_tuss': '41001012', 'descricao': 'ANESTÉSICO LOCAL', 'tipo': 'medicamento',
             'palavras_chave': ['anestesico', 'anestésico', 'lidocaína', 'lidocaina', 'bupivacaína', 'bupivacaina', 'ropivacaína', 'ropivacaina', 'mepivacaína', 'mepivacaina', 'com adrenalina', 'sem adrenalina']},
            {'codigo_tuss': '41001013', 'descricao': 'CORTICOIDE EV', 'tipo': 'medicamento',
             'palavras_chave': ['corticoide', 'dexametasona', 'prednisona', 'metilprednisolona', 'hidrocortisona', 'betametasona', 'solumedrol', 'decadron']},
            {'codigo_tuss': '41001014', 'descricao': 'ANTIEMÉTICO', 'tipo': 'medicamento',
             'palavras_chave': ['antiemetico', 'antiemético', 'ondansetrona', 'metoclopramida', 'dexametasona', 'haloperidol', 'droperidol']},
            {'codigo_tuss': '41001015', 'descricao': 'ANTICOAGULANTE / ANTITROMBÓTICO', 'tipo': 'medicamento',
             'palavras_chave': ['anticoagulante', 'heparina', 'enoxaparina', 'warfarina', 'rivaroxabana', 'apixabana', 'dabigatrana', 'fondaparinux', 'antitrombotico', 'antitrombótico']},
            {'codigo_tuss': '41001016', 'descricao': 'INSULINA', 'tipo': 'medicamento',
             'palavras_chave': ['insulina', 'regular', 'nph', 'glargina', 'aspart', 'lispro', 'determir', 'degludeca', 'rápida', 'rapida', 'ultra-rápida', 'ultra-rapida', 'basal', 'bolus']},
            {'codigo_tuss': '41001017', 'descricao': 'ANTI-HIPERTENSIVO EV', 'tipo': 'medicamento',
             'palavras_chave': ['anti-hipertensivo', 'anti-hipertensivo', 'nitroprussiato', 'nicardipina', 'clevidipina', 'labetalol', 'esmolol', 'hidralazina', 'nitroglicerina']},
            {'codigo_tuss': '41001018', 'descricao': 'SOLUÇÃO PARA NUTRIÇÃO PARENTERAL', 'tipo': 'medicamento',
             'palavras_chave': ['nutricao', 'nutrição', 'parenteral', 'aminoacido', 'aminoácido', 'lipidio', 'lipídio', 'glicose', 'glucose', 'oligominerais', 'vitaminas', 'tpn']},
        ]

        created = 0
        updated = 0

        for item_data in catalogo_data:
            _obj, was_created = CatalogoOPME.objects.update_or_create(
                codigo_tuss=item_data['codigo_tuss'],
                defaults={
                    'descricao': item_data['descricao'],
                    'tipo': item_data['tipo'],
                    'palavras_chave': item_data['palavras_chave'],
                    'vigencia_inicio': date(2024, 1, 1),
                    'ativo': True,
                }
            )
            if was_created:
                created += 1
            else:
                updated += 1

        self.stdout.write(
            self.style.SUCCESS(
                f'Catálogo OPME populado: {created} criados, {updated} atualizados. Total: {CatalogoOPME.objects.count()} itens.'
            )
        )