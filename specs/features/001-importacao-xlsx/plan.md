# Feature 001: Importação XLSX — Plano Técnico

## Modelos Django (backend/apps/importacao/models.py)

```python
# ArquivoImportacao — já definido na spec principal
class ArquivoImportacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    unidade = models.ForeignKey('unidades.Unidade', on_delete=models.PROTECT)
    convenio = models.ForeignKey('Convenio', on_delete=models.SET_NULL, null=True, blank=True)
    tipo_arquivo = models.CharField(max_length=10, choices=[('xlsx', 'XLSX'), ('xml', 'XML')])
    nome_original = models.CharField(max_length=255)
    hash_sha256 = models.CharField(max_length=64, unique=True, db_index=True)
    tamanho_bytes = models.PositiveBigIntegerField()
    status = models.CharField(max_length=30, choices=StatusImportacao.choices, default=StatusImportacao.RECEBIDO)
    total_linhas = models.PositiveIntegerField(default=0)
    linhas_ok = models.PositiveIntegerField(default=0)
    linhas_erro = models.PositiveIntegerField(default=0)
    # Totais para conferência
    soma_valor_processado = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    soma_valor_liberado = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    soma_valor_glosa = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    # Contadores de qualidade
    linhas_possivel_duplicidade = models.PositiveIntegerField(default=0)
    linhas_agregado_opme = models.PositiveIntegerField(default=0)
    valor_agregado_opme_glosa = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    divergencias_codigo_operadora = models.PositiveIntegerField(default=0)
    divergencias_rrg_soma = models.PositiveIntegerField(default=0)
    linhas_sem_rrg = models.PositiveIntegerField(default=0)
    linhas_sem_justificativa = models.PositiveIntegerField(default=0)
    usuario = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT)
    criado_em = models.DateTimeField(auto_now_add=True)
    iniciado_em = models.DateTimeField(null=True, blank=True)
    concluido_em = models.DateTimeField(null=True, blank=True)

# LinhaImportacaoErro — erros de validação por linha
class LinhaImportacaoErro(models.Model):
    id = models.BigAutoField(primary_key=True)
    arquivo = models.ForeignKey(ArquivoImportacao, on_delete=models.CASCADE, related_name='erros')
    linha_numero = models.PositiveIntegerField()  # nº da linha no arquivo original
    coluna = models.CharField(max_length=100, blank=True)
    campo_sistema = models.CharField(max_length=100, blank=True)  # campo alvo (ex.: valor_total)
    motivo = models.CharField(max_length=255)  # ex.: "Valor não numérico", "Data inválida"
    valor_encontrado = models.TextField(blank=True)  # valor original lido
    criado_em = models.DateTimeField(auto_now_add=True)

    class Meta:
        indexes = [models.Index(fields=['arquivo', 'linha_numero'])]

# MapeamentoColuna — Feature 002, mas referenciado aqui
class MapeamentoColuna(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    unidade = models.ForeignKey('unidades.Unidade', on_delete=models.CASCADE)
    convenio = models.ForeignKey('Convenio', on_delete=models.SET_NULL, null=True, blank=True)
    tipo_arquivo = models.CharField(max_length=10, choices=[('xlsx', 'XLSX'), ('xml', 'XML')])
    nome = models.CharField(max_length=100)  # ex.: "Palmas Medical - confirmados-itens"
    ativo = models.BooleanField(default=True)
    # JSON: { "coluna_arquivo": "campo_sistema", ... }
    mapeamento = models.JSONField()
    criado_em = models.DateTimeField(auto_now_add=True)
    atualizado_em = models.DateTimeField(auto_now=True)

    class Meta:
        unique_together = [['unidade', 'convenio', 'tipo_arquivo', 'ativo']]
        # Só um ativo por combinação
```

## Serializers (backend/apps/importacao/serializers.py)

```python
class ArquivoImportacaoSerializer(serializers.ModelSerializer):
    progresso_percentual = serializers.SerializerMethodField()
    conferencia = serializers.SerializerMethodField()

    class Meta:
        model = ArquivoImportacao
        fields = '__all__'
        read_only_fields = ['hash_sha256', 'tamanho_bytes', 'status', 'totais...', 'usuario', 'criado_em', ...]

    def get_progresso_percentual(self, obj):
        if obj.total_linhas == 0:
            return 0
        return round((obj.linhas_ok + obj.linhas_erro) / obj.total_linhas * 100, 1)

    def get_conferencia(self, obj):
        # Retorna dict estruturado para o frontend
        return {
            'arquivo': {
                'valor_processado': str(obj.soma_valor_processado),
                'valor_liberado': str(obj.soma_valor_liberado),
                'valor_glosa': str(obj.soma_valor_glosa),
            },
            'banco': {...},  # calculado sob demanda ou cacheado
            'divergencias': {...},
            'bate': obj.status == StatusImportacao.CONCLUIDO,
        }

class ImportacaoUploadSerializer(serializers.Serializer):
    file = serializers.FileField()
    unidade_id = serializers.UUIDField()
    convenio_id = serializers.UUIDField(required=False, allow_null=True)
    force = serializers.BooleanField(default=False, write_only=True)
```

## Views / Endpoints (backend/apps/importacao/views.py)

```python
class ImportacaoViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = ArquivoImportacao.objects.select_related('unidade', 'convenio', 'usuario').all()
    serializer_class = ArquivoImportacaoSerializer
    filterset_fields = ['unidade', 'convenio', 'status', 'tipo_arquivo']
    search_fields = ['nome_original']
    ordering = ['-criado_em']

    @action(detail=True, methods=['get'])
    def erros(self, request, pk=None):
        # Paginação por cursor nos erros
        ...

    @action(detail=True, methods=['get'])
    def conferencia(self, request, pk=None):
        # Retorna conferência detalhada (arquivo vs banco)
        ...

class ImportacaoUploadView(APIView):
    parser_classes = [MultiPartParser, FormParser]

    def post(self, request):
        # 1. Valida serializer
        # 2. Calcula hash SHA-256 do arquivo
        # 3. Verifica duplicidade (RN-001)
        # 4. Salva arquivo no storage (original imutável)
        # 5. Cria ArquivoImportacao(status=RECEBIDO)
        # 6. Dispara task Celery: processar_xlsx.delay(importacao_id)
        # 7. Retorna 202 {importacao_id, status: 'recebido'}
```

## Tasks Celery (backend/apps/importacao/tasks.py)

```python
@shared_task(bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True)
def processar_xlsx(self, importacao_id: str):
    importacao = ArquivoImportacao.objects.get(id=importacao_id)
    importacao.status = StatusImportacao.PROCESSANDO
    importacao.iniciado_em = timezone.now()
    importacao.save(update_fields=['status', 'iniciado_em'])

    # Abre arquivo do storage
    # Detecta cabeçalho (RN-006)
    # Busca mapeamento ativo (RN-007) ou usa detecção automática
    # Processa em lotes de 1000 (bulk_create)
    # Para cada linha: valida, normaliza, classifica (camadas 1-2), cria objetos
    # Erros → LinhaImportacaoErro (bulk_create a cada lote)
    # Atualiza contadores no importacao a cada lote (progresso)
    # Ao final: conferência de totais (RN-012, RN-013)
    # Define status final: CONCLUIDO | CONCLUIDO_COM_ERROS | FALHOU

    importacao.concluido_em = timezone.now()
    importacao.save()
```

## Parser XLSX (backend/apps/importacao/parsers/xlsx_parser.py)

```python
class XLSXParser:
    """
    Streaming parser para XLSX grande.
    Usa openpyxl read_only=True ou pandas calamine.
    """
    LOTE_TAMANHO = 1000

    def __init__(self, arquivo_importacao: ArquivoImportacao, mapeamento: dict):
        self.importacao = arquivo_importacao
        self.mapeamento = mapeamento  # {coluna_arquivo: campo_sistema}
        self.campos_obrigatorios = ['conta', 'senha', 'codigo_item', 'descricao', 'valor_total']

    def parse(self) -> Generator[dict, None, None]:
        wb = openpyxl.load_workbook(self.importacao.arquivo_path, read_only=True)
        ws = wb.active

        # 1. Detectar linha de cabeçalho
        header_row_idx, headers = self._detectar_cabecalho(ws)
        if not headers:
            raise ParseError("Cabeçalho não detectado")

        # 2. Validar mapeamento vs headers
        self._validar_mapeamento(headers)

        # 3. Iterar linhas de dados
        for row_idx, row in enumerate(ws.iter_rows(min_row=header_row_idx+1, values_only=True), start=header_row_idx+1):
            if self._eh_linha_total(row, headers):
                continue  # ignora totais/subtotais
            if self._eh_linha_vazia(row):
                continue

            yield self._processar_linha(row_idx, row, headers)

        wb.close()

    def _detectar_cabecalho(self, ws) -> tuple[int, list[str]]:
        # Primeira linha não vazia com >= 5 células preenchidas
        ...

    def _processar_linha(self, linha_num: int, row: tuple, headers: list) -> dict:
        # Mapeia colunas -> campos
        # Valida tipos
        # Normaliza (datas, decimais, códigos, descrição)
        # Retorna dict pronto para criar ItemConta/ContaMedica/Procedimento
        # Se erro: levanta ValidationError com detalhes (linha, coluna, motivo, valor)
```

## Migrações

```bash
# backend/
python manage.py makemigrations importacao
# Revisar SQL gerado: python manage.py sqlmigrate importacao 0001
python manage.py migrate
```

## Testes (backend/apps/importacao/tests/)

| Teste | Descrição |
|-------|-----------|
| `test_importacao_xlsx_basica` | AC-001 a AC-005: fixture → conferência bate |
| `test_importacao_duplicidade_hash` | AC-011: mesmo arquivo → 409 |
| `test_importacao_force_true` | AC-012: force=true → reimporta + auditoria |
| `test_linha_erro_valor_invalido` | Valor "abc" em coluna numérica → LinhaImportacaoErro |
| `test_linha_erro_data_invalida` | Data "31/02/2026" → erro + null no banco |
| `test_possivel_duplicidade_marcada` | AC-006: 114 linhas marcadas, nenhuma removida |
| `test_agregado_opme_tipo_correto` | AC-007: códigos 88888882/83 → AGREGADO_MAT_MED_OPME |
| `test_divergencia_codigo_operadora` | AC-008: 9 linhas sinalizadas no resumo |
| `test_divergencia_rrg_soma` | AC-009: 5 linhas sinalizadas |
| `test_conferencia_processado_menos_liberado` | AC-005: regra passa em 491/491 |
| `test_performance_20k_linhas` | Mock 20k linhas → < 5 min (CI opcional) |

## Frontend (Flutter) — Telas Mínimas

| Tela | Arquivo | Componentes |
|------|---------|-------------|
| **Importar Arquivo** | `features/importacao/tela_importar.dart` | FilePicker, Dropdown unidade/convênio, Botão upload, ProgressBar (polling), Resumo conferência |
| **Lista Importações** | `features/importacao/tela_lista.dart` | Tabela paginada (cursor), filtros unidade/status/data, ação "Ver erros", "Ver conferência" |
| **Detalhe Importação** | `features/importacao/tela_detalhe.dart` | Cards totais, abas: Resumo / Erros / Conferência / Itens (link para busca) |

## API Contract (OpenAPI) — Endpoints Feature 001

```yaml
paths:
  /api/v1/importacoes/:
    post:
      summary: Upload de arquivo XLSX/XML
      requestBody:
        content:
          multipart/form-data:
            schema:
              type: object
              properties:
                file: {type: string, format: binary}
                unidade_id: {type: string, format: uuid}
                convenio_id: {type: string, format: uuid, nullable: true}
                force: {type: boolean, default: false}
      responses:
        '202': {description: Importação aceita para processamento}
        '409': {description: Arquivo duplicado (hash já existe)}
  /api/v1/importacoes/{id}/:
    get:
      summary: Detalhe + progresso da importação
  /api/v1/importacoes/{id}/erros/:
    get:
      summary: Lista paginada de erros de linha
  /api/v1/importacoes/{id}/conferencia/:
    get:
      summary: Relatório de conferência (arquivo vs banco)
```

## Checklist de Integração

- [ ] Models criados + migrações aplicadas
- [ ] Parser XLSX streaming funcionando com fixture real
- [ ] Task Celery processa + atualiza progresso
- [ ] Conferência de totais bate (AC-002 a AC-005)
- [ ] Erros vão para LinhaImportacaoErro (não perdidos)
- [ ] Duplicidade por hash retorna 409
- [ ] Force=true reimporta + auditoria
- [ ] Endpoints documentados no OpenAPI (drf-spectacular)
- [ ] Flutter: upload + polling progresso + tela conferência
- [ ] Testes de aceite passando (pytest + golden file)