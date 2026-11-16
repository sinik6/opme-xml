# Feature 003: Importação XML TISS — Plano Técnico

## Visão Geral

Esta feature **reutiliza 100% da infraestrutura do Feature 001** (models, tasks base, views, serializers, conferência, erros, hash, status, progresso). Apenas adiciona:
1. **Parser XML TISS** (`XMLParser` em `backend/apps/importacao/parsers/xml_parser.py`)
2. **Task Celery específica** (`processar_xml` em `backend/apps/importacao/tasks.py`)
3. **Detecção de tipo por extensão** no upload view
4. **Endpoint `/mapeamentos/detectar` especializado para XML** (retorna mapeamento fixo TISS)

---

## Models Django (Já existem no Feature 001 — sem alteração)

```python
# backend/apps/importacao/models.py — JÁ EXISTEM
class ArquivoImportacao(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4)
    unidade = models.ForeignKey('unidades.Unidade', on_delete=models.PROTECT)
    convenio = models.ForeignKey('Convenio', on_delete=models.SET_NULL, null=True, blank=True)
    tipo_arquivo = models.CharField(max_length=10, choices=[('xlsx', 'XLSX'), ('xml', 'XML')])  # ← XML já suportado
    nome_original = models.CharField(max_length=255)
    hash_sha256 = models.CharField(max_length=64, unique=True, db_index=True)
    tamanho_bytes = models.PositiveBigIntegerField()
    status = models.CharField(max_length=30, choices=StatusImportacao.choices, default=StatusImportacao.RECEBIDO)
    total_linhas = models.PositiveIntegerField(default=0)
    linhas_ok = models.PositiveIntegerField(default=0)
    linhas_erro = models.PositiveIntegerField(default=0)
    soma_valor_processado = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    soma_valor_liberado = models.DecimalField(max_digits=18, decimal_places=2, default=0)
    soma_valor_glosa = models.DecimalField(max_digits=18, decimal_places=2, default=0)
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

class LinhaImportacaoErro(models.Model):
    id = models.BigAutoField(primary_key=True)
    arquivo = models.ForeignKey(ArquivoImportacao, on_delete=models.CASCADE, related_name='erros')
    linha_numero = models.PositiveIntegerField()  # Para XML: linha_origem (hash sequencialItem+conta)
    coluna = models.CharField(max_length=100, blank=True)
    campo_sistema = models.CharField(max_length=100, blank=True)
    motivo = models.CharField(max_length=255)
    valor_encontrado = models.TextField(blank=True)
    criado_em = models.DateTimeField(auto_now_add=True)

# MapeamentoColuna — NÃO USADO PARA XML (estrutura fixa TISS)
```

---

## Novo Parser XML (backend/apps/importacao/parsers/xml_parser.py)

```python
import hashlib
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any, Generator
from xml.etree import ElementTree as ET
from xml.etree.ElementTree import iterparse  # STREAMING — mem. constante

class XMLParser:
    """
    Parser STREAMING para TISS DEMONSTRATIVO_ANALISE_CONTA v4.03.00.
    Usa iterparse para não carregar XML inteiro na memória.
    """
    NS = {
        'ans': 'http://www.ans.gov.br/padroes/tiss/schemas',
        'xsi': 'http://www.w3.org/2001/XMLSchema-instance'
    }

    def __init__(self, arquivo_importacao):
        self.arquivo = arquivo_importacao
        self._contadores_linha = {}
        self._contexto_global = {}  # cabecalho, prestador, demonstrativo

    def parse(self, arquivo_path: str) -> Generator[dict[str, Any], None, None]:
        # 1. Extrai contexto global (cabecalhoDemonstrativo, dadosPrestador) — lê apenas início
        self._extrair_contexto_global(arquivo_path)
        
        # 2. Streaming sobre detalhesGuia via iterparse
        for event, elem in iterparse(arquivo_path, events=('end',)):
            if elem.tag.endswith('detalhesGuia'):
                yield self._processar_item(elem)
                elem.clear()  # Libera memória

    def _extrair_contexto_global(self, arquivo_path: str):
        # Parse apenas o cabeçalho (primeiros KB)
        tree = ET.parse(arquivo_path)
        root = tree.getroot()
        # Extrai: cabecalhoDemonstrativo, dadosPrestador, numeroDemonstrativo, etc.
        self._contexto_global = {...}

    def _processar_item(self, detalhe_elem) -> dict:
        # Extrai via XPath com NS:
        # procedimento/codigoTabela, codigoProcedimento, descricaoProcedimento
        # valorInformado, qtdExecutada, valorProcessado, valorLiberado
        # dataRealizacao, sequencialItem
        # relacaoGlosa/valorGlosa, tipoGlosa (OPCIONAL)
        #
        # Monta dict normalizado:
        # {
        #   'conta': numeroGuiaPrestador (do ancestral relacaoGuias),
        #   'senha': numeroGuiaOperadora,
        #   'paciente': numeroCarteira,
        #   'codigo_item': codigoProcedimento,
        #   'descricao': descricaoProcedimento,
        #   'codigo_tabela': codigoTabela,
        #   'valor_total': Decimal(valorProcessado or valorInformado),
        #   'valor_liberado': Decimal(valorLiberado or 0),
        #   'valor_glosado': Decimal(valorGlosa) if relacaoGlosa else (vp - vl),
        #   'motivo_glosa': tipoGlosa if relacaoGlosa else None,
        #   'quantidade': Decimal(qtdExecutada),
        #   'data_atendimento': parse_date(dataRealizacao),
        #   'sequencial_item': sequencialItem,
        #   'protocolo': numeroProtocolo (do ancestral dadosProtocolo),
        #   'lote': numeroLotePrestador,
        #   'data_protocolo': parse_date(dataProtocolo),
        #   'demonstrativo_numero': ...,
        #   'operadora_nome': ...,
        #   'operadora_cnpj': ...,
        #   'prestador_cnpj': ...,
        #   'prestador_cnes': ...,
        # }
        #
        # Classifica tipo_item (camadas 1-2):
        #   88888882/83 → AGREGADO_MAT_MED_OPME (score 100)
        #   tabela 20 → MEDICAMENTO (score 75)
        #   tabela 19 → MATERIAL_COMUM (score 75)
        #   0000* (10d) → MATERIAL_COMUM (score 80)
        #   8 dígitos → TAXA_DIARIA (score 70)
        #   demais → OUTRO (score 0)
        #
        # Valida campos obrigatórios
        # Detecta duplicidade (hash conta+senha+codigo+qtd+valor+sequencial)
        # Retorna dict
```

---

## Task Celery (backend/apps/importacao/tasks.py)

```python
@shared_task(bind=True, max_retries=3, autoretry_for=(Exception,), retry_backoff=True, retry_backoff_max=600)
def processar_xml(self, importacao_id: str):
    """
    Idêntico a processar_xlsx, mas usa XMLParser.
    Reutiliza: _get_or_create_conta, _get_or_create_procedimento, 
               _criar_item_conta, _salvar_lote, contadores, conferência.
    """
    importacao = ArquivoImportacao.objects.get(id=importacao_id)
    importacao.status = StatusImportacao.PROCESSANDO
    importacao.iniciado_em = timezone.now()
    importacao.save(update_fields=['status', 'iniciado_em'])

    try:
        parser = XMLParser(importacao)
        arquivo_path = importacao.arquivo_original.path

        lotes_contas = []
        lotes_procedimentos = []
        lotes_itens = []
        lotes_erros = []
        
        somas = {'valor_processado': Decimal(0), 'valor_liberado': Decimal(0), 'valor_glosa': Decimal(0)}
        contadores = { ... }  # mesmos do XLSX

        contas_cache = {}
        procedimentos_cache = {}

        for dados_item in parser.parse(arquivo_path):
            if isinstance(dados_item, ValidationError):
                lotes_erros.append(LinhaImportacaoErro(...))
                contadores['linhas_erro'] += 1
                continue

            conta = _get_or_create_conta(dados_item, importacao, contas_cache)
            if not conta:
                lotes_erros.append(...)
                contadores['linhas_erro'] += 1
                continue

            procedimento = _get_or_create_procedimento(dados_item, conta, procedimentos_cache)
            item = _criar_item_conta(dados_item, conta, procedimento)
            lotes_itens.append(item)

            # Acumula somas e contadores (igual XLSX)
            somas['valor_processado'] += item.valor_total
            ...
            if item.tipo_item == 'AGREGADO_MAT_MED_OPME':
                contadores['agregado_opme'] += 1
                contadores['agregado_opme_glosa'] += item.valor_glosado

            if len(lotes_itens) >= 1000:
                _salvar_lote(lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros)
                lotes_contas, lotes_procedimentos, lotes_itens, lotes_erros = [], [], [], []
                importacao.linhas_ok = contadores['linhas_ok']
                importacao.linhas_erro = contadores['linhas_erro']
                importacao.save(update_fields=['linhas_ok', 'linhas_erro'])

        # Salva último lote + conferência final + status
        ...
```

---

## Views / Endpoints — Alterações Mínimas

### backend/apps/importacao/views.py — ImportacaoUploadView

```python
def _detectar_tipo_arquivo(nome_arquivo: str) -> str:
    """Detecta pelo sufixo: .xml → 'xml', .xlsx → 'xlsx'"""
    return 'xml' if nome_arquivo.lower().endswith('.xml') else 'xlsx'

class ImportacaoUploadView(GenericViewSet):
    def create(self, request):
        serializer = ImportacaoUploadSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        
        file = serializer.validated_data['file']
        tipo_arquivo = _detectar_tipo_arquivo(file.name)  # ← NOVO
        
        # Hash, duplicidade, cria ArquivoImportacao(tipo_arquivo=tipo_arquivo)
        importacao = ArquivoImportacao.objects.create(
            ...,
            tipo_arquivo=tipo_arquivo,  # ← 'xml' ou 'xlsx'
            ...
        )
        importacao.arquivo_original.save(file.name, file, save=True)
        
        # Dispara task correta
        if tipo_arquivo == 'xml':
            processar_xml.delay(str(importacao.id))
        else:
            processar_xlsx.delay(str(importacao.id))
        
        return Response({
            'importacao_id': str(importacao.id),
            'status': importacao.status,
            'tipo_arquivo': tipo_arquivo,  # ← NOVO na resposta
            'message': f'Arquivo {tipo_arquivo.upper()} recebido. Processamento iniciado.'
        }, status=202)
```

### MapeamentoColunaViewSet.detectar — Nova lógica para XML

```python
@action(detail=False, methods=['post'], url_path='detectar')
def detectar(self, request):
    tipo = request.data.get('tipo_arquivo', 'xlsx')
    
    if tipo == 'xml':
        return self._detectar_xml_tiss(request)  # ← NOVO MÉTODO
    
    # Lógica existente XLSX (headers, auto-detect, mapeamento salvo)
    ...

def _detectar_xml_tiss(self, request):
    """XML TISS tem estrutura fixa — retorna mapeamento conhecido (score 1.0)"""
    unidade_id = request.data.get('unidade_id')
    convenio_id = request.data.get('convenio_id')
    
    # Busca mapeamento salvo (pode não existir — XML não precisa)
    mapeamento_existente = MapeamentoColuna.objects.filter(
        unidade_id=unidade_id, tipo_arquivo='xml', ativo=True
    ).filter(Q(convenio_id=convenio_id) | Q(convenio__isnull=True)).first()
    
    if mapeamento_existente:
        return Response({'existe': True, 'mapeamento': ..., 'nome': ..., 'id': ...})
    
    # Mapeamento FIXO TISS (documentação dos campos extraídos)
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
    
    return Response({
        'existe': False,
        'mapeamento_sugerido': mapeamento_tiss,
        'score': 1.0,
        'campos_contexto': [
            'protocolo', 'lote', 'data_protocolo', 'demonstrativo_numero',
            'demonstrativo_data', 'operadora_nome', 'operadora_cnpj',
            'prestador_cnpj', 'prestador_cnes'
        ],
        'observacao': 'XML TISS DEMONSTRATIVO_ANALISE_CONTA — estrutura fixa, não requer mapeamento de colunas'
    })
```

---

## Serializers (Sem alteração — Feature 001 já suporta `tipo_arquivo`)

```python
# ImportacaoUploadSerializer — já aceita .xml (validação em validate_file)
class ImportacaoUploadSerializer(serializers.Serializer):
    file = serializers.FileField()
    unidade_id = serializers.UUIDField()
    convenio_id = serializers.UUIDField(required=False, allow_null=True)
    force = serializers.BooleanField(default=False, write_only=True)

    def validate_file(self, value):
        if not value.name.endswith(('.xlsx', '.xml')):
            raise ValidationError("Apenas arquivos .xlsx ou .xml são permitidos.")
        if value.size > 100 * 1024 * 1024:
            raise ValidationError("Arquivo muito grande (máx. 100MB).")
        return value
```

---

## Migrações

```bash
# Nenhuma migração necessária — models já suportam tipo_arquivo='xml'
# Verificar apenas:
python manage.py check --deploy
python manage.py makemigrations --dry-run  # deve mostrar "No changes detected"
```

---

## Testes (backend/apps/importacao/tests/)

| Arquivo | Descrição |
|---------|-----------|
| `test_importacao_xml.py` | Testes de parser + integração upload + detectar XML |

```python
# test_importacao_xml.py — Testes principais
class TestXMLParser(TestCase):
    def test_parse_demonstrativo_servicos_1(self):
        parser = XMLParser(None)
        items = list(parser.parse(FIXTURE_DIR / 'demonstrativo_servicos_1.xml'))
        self.assertEqual(len(items), 4121)
        self.assertEqual(items[0]['conta'], '3722700')
        self.assertEqual(items[0]['valor_total'], Decimal('4278'))
        self.assertEqual(items[0]['tipo_item'], 'TAXA_DIARIA')

    def test_parse_demonstrativo_servicos_2(self):
        items = list(parser.parse(FIXTURE_DIR / 'demonstrativo_servicos_2.xml'))
        self.assertEqual(len(items), 3966)
        self.assertEqual([i for i in items if i['tipo_item'] == 'AGREGADO_MAT_MED_OPME'], [])

    def test_parse_demonstrativo_servicos_3(self):
        items = list(parser.parse(FIXTURE_DIR / 'demonstrativo_servicos_3.xml'))
        self.assertEqual(len(items), 932)
        self.assertEqual(len([i for i in items if i['tipo_item'] == 'AGREGADO_MAT_MED_OPME']), 5)

    def test_itens_com_glosa_explicita(self):
        items = list(parser.parse(...))
        glosa_2003 = [i for i in items if i.get('motivo_glosa') == '2003']
        self.assertGreater(len(glosa_2003), 0)
        for item in glosa_2003:
            self.assertEqual(item['tipo_item'], 'AGREGADO_MAT_MED_OPME')

    def test_classificacao_por_tabela(self):
        items = list(parser.parse(...))
        for item in items:
            if item['codigo_tabela'] == '20' and item['tipo_item'] != 'AGREGADO_MAT_MED_OPME':
                self.assertEqual(item['tipo_item'], 'MEDICAMENTO')
            elif item['codigo_tabela'] == '19' and item['tipo_item'] != 'AGREGADO_MAT_MED_OPME':
                self.assertEqual(item['tipo_item'], 'MATERIAL_COMUM')

    def test_valor_zero_valido(self):
        items = list(parser.parse(...))
        zero_items = [i for i in items if i['valor_total'] == Decimal('0')]
        self.assertGreater(len(zero_items), 0)

    def test_campos_contexto_extraidos(self):
        items = list(parser.parse(...))
        first = items[0]
        for campo in ['protocolo', 'lote', 'demonstrativo_numero', 'operadora_nome', 'prestador_cnpj']:
            self.assertIn(campo, first)

class TestXMLUploadView(TestCase):
    def test_upload_xml_cria_importacao_tipo_xml(self):
        # Upload arquivo .xml → tipo_arquivo='xml', task processar_xml disparada
        ...

    def test_upload_xlsx_cria_importacao_tipo_xlsx(self):
        # Upload arquivo .xlsx → tipo_arquivo='xlsx', task processar_xlsx disparada
        ...

class TestDetectarMapeamentoXML(TestCase):
    def test_detectar_xml_retorna_mapeamento_fixo(self):
        response = client.post('/api/v1/importacoes/mapeamentos/detectar/', {
            'tipo_arquivo': 'xml', 'unidade_id': unidade.id
        })
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['score'], 1.0)
        self.assertIn('numeroGuiaPrestador', response.data['mapeamento_sugerido'])
        self.assertIn('campos_contexto', response.data)
```

---

## Golden Files (tests/fixtures/golden/)

Criar 3 arquivos JSON (conforme `spec.md` seção "Dados de Teste"):
- `tiss_1_totais.json`
- `tiss_2_totais.json`  
- `tiss_3_totais.json`

---

## Frontend Flutter (Reutiliza Feature 001)

| Tela | Alteração |
|------|-----------|
| **Importar Arquivo** | FilePicker aceita `.xml` além de `.xlsx`. Mostra `tipo_arquivo` no resumo. |
| **Lista Importações** | Coluna/filtro `tipo_arquivo` (XML/XLSX). |
| **Detalhe Importação** | Igual — conferência funciona para ambos. |

---

## API Contract (OpenAPI) — Endpoints Atualizados

```yaml
paths:
  /api/v1/importacoes/:
    post:
      summary: Upload de arquivo XLSX ou XML TISS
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
        '202':
          description: Importação aceita
          content:
            application/json:
              schema:
                type: object
                properties:
                  importacao_id: {type: string, format: uuid}
                  status: {type: string, enum: [recebido, processando, concluido, concluido_com_erros, falhou]}
                  tipo_arquivo: {type: string, enum: [xlsx, xml]}  # ← NOVO
                  message: {type: string}
        '409': {description: Arquivo duplicado (hash já existe)}

  /api/v1/importacoes/mapeamentos/detectar/:
    post:
      summary: Detecta mapeamento (XLSX) ou retorna mapeamento fixo TISS (XML)
      requestBody:
        content:
          application/json:
            schema:
              type: object
              properties:
                tipo_arquivo: {type: string, enum: [xlsx, xml], default: xlsx}
                headers: {type: array, items: {type: string}}  # apenas para xlsx
                unidade_id: {type: string, format: uuid}
                convenio_id: {type: string, format: uuid, nullable: true}
      responses:
        '200':
          description: Mapeamento detectado ou fixo (XML)
          content:
            application/json:
              schema:
                type: object
                properties:
                  existe: {type: boolean}
                  mapeamento: {type: object}  # ou mapeamento_sugerido
                  score: {type: number}  # 1.0 para XML
                  campos_contexto: {type: array, items: {type: string}}  # apenas XML
                  observacao: {type: string}
```

---

## Checklist de Integração

- [ ] `XMLParser` implementado com `iterparse` streaming
- [ ] Task `processar_xml` criada e registrada no Celery
- [ ] Upload detecta `.xml` → dispara `processar_xml`
- [ ] `/mapeamentos/detectar` retorna mapeamento fixo TISS para `tipo_arquivo=xml`
- [ ] Parser extrai todos os campos contextuais (protocolo, lote, demonstrativo, operadora, prestador)
- [ ] Glosa explícita (`relacaoGlosa`) tem prioridade sobre cálculo
- [ ] Classificação camadas 1-2 funcionando (88888883 → AGREGADO, tabela 19/20, TUSS 8d)
- [ ] Conferência de totais bate nos 3 fixtures (AC-002 a AC-004)
- [ ] Regra processado-liberado=glosa passa em 100% dos itens (AC-005)
- [ ] Itens OPME agregados detectados corretamente (AC-007, AC-008, AC-012)
- [ ] Hash duplicidade funciona para XML (AC-013, AC-014)
- [ ] Testes automatizados passando (pytest + golden files)
- [ ] `openapi.yaml` atualizado com `tipo_arquivo` e endpoint detectar XML
- [ ] Flutter: upload aceita .xml, lista filtra por tipo_arquivo

---

## Estimativa de Esforço

| Fase | Tasks | Estimativa |
|------|-------|------------|
| Parser XML TISS (streaming) | 5 | 1.5 dias |
| Task Celery `processar_xml` | 3 | 0.5 dia |
| Views/Endpoints (detecção tipo, detectar XML) | 3 | 0.5 dia |
| Testes automatizados (3 fixtures + golden) | 6 | 1 dia |
| Frontend ajustes mínimos | 2 | 0.5 dia |
| Validação final + DoD | 3 | 0.5 dia |
| **Total** | **22** | **~4.5 dias** |

---

## Dependências Externas

- `lxml` (opcional, mais rápido que `xml.etree`) — `pip install lxml`
- Nenhuma outra — reusa 100% stack Feature 001

---

## Rastreabilidade (Regra → Componente → Teste)

| Regra | Componente | Teste |
|-------|------------|-------|
| RN-001 (hash) | `ImportacaoUploadView.create` | `test_upload_xml_duplicidade_hash` |
| RN-004 (async) | `processar_xml` task | `test_upload_xml_progresso` |
| RN-005 (streaming) | `XMLParser.parse` com `iterparse` | `test_parse_streaming_memoria_constante` |
| RN-006 (estrutura fixa) | `XMLParser` paths XPath | `test_parse_3_fixtures` |
| RN-007 (validação) | `XMLParser._validar_linha` | `test_valor_zero_valido`, `test_data_invalida` |
| RN-008 (normalização) | `XMLParser._normalizar_*` | `test_normalizacao_decimal_data_codigo` |
| RN-009 (classificação) | `XMLParser._classificar_tipo_item` | `test_classificacao_por_tabela`, `test_agregado_opme` |
| RN-010 (duplicidade) | `XMLParser._detectar_duplicidade` | `test_duplicidade_marcada` |
| RN-011 (glosa explícita) | `XMLParser._processar_item` + `relacaoGlosa` | `test_glosa_explicita_tipoGlosa_2003` |
| RN-012 (contexto) | `XMLParser._extrair_contexto_global` | `test_campos_contexto_extraidos` |
| RN-013 (conferência) | `processar_xml` finalização | `test_conferencia_totais_batem_3_fixtures` |
| RN-014 (validação cruzada) | `processar_xml` + serializer conferencia | `test_regra_processado_menos_liberado_igual_glosa` |
| RN-015 (atualiza conta) | `_get_or_create_conta` (herdado) | `test_reimportacao_atualiza_conta_existente` |
| RN-016 (dados brutos) | `ItemConta.dados_brutos` popula XML raw | `test_dados_brutos_populados` |
| RN-017 (resumo compatível) | `ArquivoImportacaoSerializer.get_conferencia` | `test_conferencia_endpoint_formato_igual_xlsx` |