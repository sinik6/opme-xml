import hashlib

from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.filters import OrderingFilter, SearchFilter
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.response import Response

from .models import (
    ArquivoImportacao,
    MapeamentoColuna,
    StatusImportacao,
)
from .serializers import (
    ArquivoImportacaoListSerializer,
    ArquivoImportacaoSerializer,
    ImportacaoUploadSerializer,
    LinhaImportacaoErroSerializer,
    MapeamentoColunaSerializer,
)
from .tasks import processar_xlsx, processar_xml


def _detectar_tipo_arquivo(nome_arquivo: str) -> str:
    """Detecta o tipo de arquivo pela extensão."""
    nome_lower = nome_arquivo.lower()
    if nome_lower.endswith('.xml'):
        return 'xml'
    return 'xlsx'


class ImportacaoUploadView(viewsets.GenericViewSet):
    parser_classes = [MultiPartParser, FormParser]
    permission_classes = [permissions.IsAuthenticated]
    serializer_class = ImportacaoUploadSerializer

    def create(self, request):
        serializer = ImportacaoUploadSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        
        file = serializer.validated_data['file']
        unidade_id = serializer.validated_data['unidade_id']
        convenio_id = serializer.validated_data.get('convenio_id')
        force = serializer.validated_data.get('force', False)
        
        # Detectar tipo de arquivo pela extensão
        tipo_arquivo = _detectar_tipo_arquivo(file.name)
        
        file.seek(0)
        file_hash = hashlib.sha256(file.read()).hexdigest()
        file.seek(0)
        
        existing = ArquivoImportacao.objects.filter(hash_sha256=file_hash).first()
        if existing and not force:
            return Response({
                'error': {
                    'code': 409,
                    'message': 'Arquivo já importado (hash idêntico)',
                    'details': {
                        'importacao_id': str(existing.id),
                        'nome_original': existing.nome_original,
                        'status': existing.status,
                        'criado_em': existing.criado_em,
                    }
                }
            }, status=status.HTTP_409_CONFLICT)
        
        importacao = ArquivoImportacao.objects.create(
            unidade_id=unidade_id,
            convenio_id=convenio_id,
            tipo_arquivo=tipo_arquivo,
            nome_original=file.name,
            hash_sha256=file_hash,
            tamanho_bytes=file.size,
            status=StatusImportacao.RECEBIDO,
            usuario=request.user,
        )
        
        importacao.arquivo_original.save(file.name, file, save=True)
        
        # Disparar task apropriada baseada no tipo de arquivo
        if tipo_arquivo == 'xml':
            processar_xml.delay(str(importacao.id))
        else:
            processar_xlsx.delay(str(importacao.id))
        
        return Response({
            'importacao_id': str(importacao.id),
            'status': importacao.status,
            'tipo_arquivo': tipo_arquivo,
            'message': f'Arquivo {tipo_arquivo.upper()} recebido. Processamento iniciado em background.'
        }, status=status.HTTP_202_ACCEPTED)


class ImportacaoViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ArquivoImportacao.objects.select_related('unidade', 'convenio', 'usuario').all()
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['unidade', 'convenio', 'status', 'tipo_arquivo']
    search_fields = ['nome_original', 'hash_sha256']
    ordering_fields = ['criado_em', 'status', 'total_linhas']
    ordering = ['-criado_em']

    def get_serializer_class(self):
        if self.action == 'list':
            return ArquivoImportacaoListSerializer
        return ArquivoImportacaoSerializer

    def get_queryset(self):
        user = self.request.user
        if user.perfil == 'administrador':
            return self.queryset
        return self.queryset.filter(unidade__in=user.unidades.all())

    @action(detail=True, methods=['get'])
    def erros(self, request, pk=None):
        importacao = self.get_object()
        erros = importacao.erros.all()
        
        page = self.paginate_queryset(erros)
        if page is not None:
            serializer = LinhaImportacaoErroSerializer(page, many=True)
            return self.get_paginated_response(serializer.data)
        
        serializer = LinhaImportacaoErroSerializer(erros, many=True)
        return Response(serializer.data)

    @action(detail=True, methods=['get'])
    def conferencia(self, request, pk=None):
        importacao = self.get_object()
        serializer = ArquivoImportacaoSerializer(importacao)
        return Response(serializer.data.get('conferencia', {}))


class MapeamentoColunaViewSet(viewsets.ModelViewSet):
    queryset = MapeamentoColuna.objects.select_related('unidade', 'convenio').all()
    serializer_class = MapeamentoColunaSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [DjangoFilterBackend, SearchFilter, OrderingFilter]
    filterset_fields = ['unidade', 'convenio', 'tipo_arquivo', 'ativo']
    search_fields = ['nome']
    ordering = ['-criado_em']

    def perform_create(self, serializer):
        MapeamentoColuna.objects.filter(
            unidade=serializer.validated_data['unidade'],
            convenio=serializer.validated_data.get('convenio'),
            tipo_arquivo=serializer.validated_data['tipo_arquivo'],
            ativo=True
        ).update(ativo=False)
        serializer.save()

    def perform_update(self, serializer):
        instance = self.get_object()
        if serializer.validated_data.get('ativo') and not instance.ativo:
            # Se está ativando, desativa outros da mesma combinação
            MapeamentoColuna.objects.filter(
                unidade=instance.unidade,
                convenio=instance.convenio,
                tipo_arquivo=instance.tipo_arquivo,
                ativo=True
            ).exclude(pk=instance.pk).update(ativo=False)
        serializer.save()

    @action(detail=False, methods=['post'], url_path='detectar')
    def detectar(self, request):
        """
        Detecta mapeamento automático baseado nos headers do arquivo (XLSX) 
        ou retorna mapeamento fixo para XML TISS.
        Body: {"headers": ["Conta", "Senha", ...], "tipo_arquivo": "xlsx|xml", "unidade_id": "uuid", "convenio_id": "uuid?"}
        Retorna: {"existe": bool, "mapeamento_sugerido": {...}, "score": float, "headers_nao_mapeados": [...]} ou {"existe": True, "mapeamento": {...}, "nome": "..."}
        """
        tipo = request.data.get('tipo_arquivo', 'xlsx')
        unidade_id = request.data.get('unidade_id')
        convenio_id = request.data.get('convenio_id')
        
        # Para XML TISS, não precisa de headers - estrutura é fixa
        if tipo == 'xml':
            return self._detectar_xml_tiss(unidade_id, convenio_id)
        
        # Para XLSX, usa detecção baseada em headers
        headers = request.data.get('headers', [])
        
        if not headers:
            return Response({
                'error': {'code': 400, 'message': 'headers é obrigatório para arquivos XLSX', 'details': {}}
            }, status=status.HTTP_400_BAD_REQUEST)
        
        if not unidade_id:
            return Response({
                'error': {'code': 400, 'message': 'unidade_id é obrigatório', 'details': {}}
            }, status=status.HTTP_400_BAD_REQUEST)
        
        from apps.unidades.models import Unidade
        from apps.unidades.models import Convenio
        
        try:
            unidade = Unidade.objects.get(id=unidade_id)
        except (ValueError, Unidade.DoesNotExist):
            return Response({
                'error': {'code': 404, 'message': 'Unidade não encontrada', 'details': {}}
            }, status=status.HTTP_404_NOT_FOUND)
        
        convenio = None
        if convenio_id:
            try:
                convenio = Convenio.objects.get(id=convenio_id)
            except (ValueError, Convenio.DoesNotExist):
                convenio = None
        
        # Busca mapeamento existente ativo
        queryset = MapeamentoColuna.objects.filter(
            unidade=unidade,
            tipo_arquivo=tipo,
            ativo=True
        )
        if convenio:
            queryset = queryset.filter(convenio=convenio)
        else:
            queryset = queryset.filter(convenio__isnull=True)
        
        mapeamento_existente = queryset.first()
        if mapeamento_existente:
            return Response({
                'existe': True,
                'mapeamento': mapeamento_existente.mapeamento,
                'nome': mapeamento_existente.nome,
                'id': str(mapeamento_existente.id)
            })
        
        # Detecta automaticamente para XLSX
        from apps.importacao.parsers.xlsx_parser import XLSXParser
        parser = XLSXParser(None)
        parser.headers_detectados = headers
        mapeamento = parser._detectar_mapeamento_automatico()
        
        # Calcula score de confiança
        campos_obrigatorios = ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total']
        campos_mapeados = sum(1 for c in campos_obrigatorios if c in mapeamento.values())
        score = campos_mapeados / len(campos_obrigatorios) if campos_obrigatorios else 0
        
        headers_nao_mapeados = [h for h in headers if h not in mapeamento]
        
        return Response({
            'existe': False,
            'mapeamento_sugerido': mapeamento,
            'score': round(score, 2),
            'headers_nao_mapeados': headers_nao_mapeados,
            'campos_obrigatorios_faltando': [c for c in ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total'] if c not in mapeamento.values()]
        })

    def _detectar_xml_tiss(self, unidade_id, convenio_id):
        """Retorna mapeamento fixo para XML TISS DEMONSTRATIVO_ANALISE_CONTA."""
        from apps.unidades.models import Unidade, Convenio
        
        if not unidade_id:
            return Response({
                'error': {'code': 400, 'message': 'unidade_id é obrigatório', 'details': {}}
            }, status=status.HTTP_400_BAD_REQUEST)
        
        try:
            unidade = Unidade.objects.get(id=unidade_id)
        except (ValueError, Unidade.DoesNotExist):
            return Response({
                'error': {'code': 404, 'message': 'Unidade não encontrada', 'details': {}}
            }, status=status.HTTP_404_NOT_FOUND)
        
        convenio = None
        if convenio_id:
            try:
                convenio = Convenio.objects.get(id=convenio_id)
            except (ValueError, Convenio.DoesNotExist):
                convenio = None
        
        # Busca mapeamento existente ativo para XML
        queryset = MapeamentoColuna.objects.filter(
            unidade=unidade,
            tipo_arquivo='xml',
            ativo=True
        )
        if convenio:
            queryset = queryset.filter(convenio=convenio)
        else:
            queryset = queryset.filter(convenio__isnull=True)
        
        mapeamento_existente = queryset.first()
        if mapeamento_existente:
            return Response({
                'existe': True,
                'mapeamento': mapeamento_existente.mapeamento,
                'nome': mapeamento_existente.nome,
                'id': str(mapeamento_existente.id)
            })
        
        # Mapeamento fixo para TISS XML (estrutura conhecida)
        # Como XML tem estrutura fixa, o "mapeamento" aqui documenta os campos extraídos
        mapeamento_tiss = {
            'numeroGuiaPrestador': 'conta',
            'numeroGuiaOperadora': 'senha',
            'numeroCarteira': 'paciente',
            'codigoTabela': 'codigo_tabela',
            'codigoProcedimento': 'codigo_item',
            'descricaoProcedimento': 'descricao',
            'valorProcessado': 'valor_total',
            'valorLiberado': 'valor_liberado',
            'valorGlosa': 'valor_glosado',
            'tipoGlosa': 'motivo_glosa',
            'qtdExecutada': 'quantidade',
            'dataRealizacao': 'data_atendimento',
            'sequencialItem': 'sequencial_item',
        }
        
        # Campos contextuais extraídos automaticamente
        campos_contexto = [
            'protocolo', 'lote', 'data_protocolo', 'demonstrativo_numero',
            'demonstrativo_data', 'operadora_nome', 'operadora_cnpj',
            'prestador_cnpj', 'prestador_cnes'
        ]
        
        return Response({
            'existe': False,
            'mapeamento_sugerido': mapeamento_tiss,
            'score': 1.0,  # XML TISS tem estrutura fixa, score máximo
            'campos_contexto': campos_contexto,
            'observacao': 'XML TISS DEMONSTRATIVO_ANALISE_CONTA - estrutura fixa, não requer mapeamento de colunas'
        })