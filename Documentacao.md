Spec e Documentação — Sistema de Gestão de Contas Médicas, OPME e Glosas
Versão 0.1 (rascunho para início de desenvolvimento) · Stack: Flutter (Dart) + Django/Python · Unidades: Kora Hub Norte — Hospital Santa Thereza e Hospital Palmas Medical
1. Visão geral
Sistema que recebe contas médicas em XLSX e XML, normaliza os itens, identifica quais são OPME (e separa de medicamentos e materiais médicos comuns), controla glosas (aplicadas, aceitas, não aceitas, recuperadas, motivo e justificativa), acompanha pagamentos e procedimentos e exporta relatórios.
Princípios do projeto
• Precisão e rastreabilidade acima de tudo: todo número exibido tem que poder ser rastreado até a linha do arquivo original.
• Nada é perdido silenciosamente: linha inválida vai para uma fila de erros, não é descartada.
• Classificação explicável: todo item classificado como OPME guarda por que foi classificado (regra, código, score).
• Arquivos grandes são normais: 20 mil linhas ou mais, com muitas colunas, processadas em segundo plano.
• Interface limpa e responsiva: mesma base de código para web, tablet e celular.
2. Escopo
2.1 Dentro do escopo (MVP)
1.  Upload e importação de XLSX e XML de conta médica.
2.  Seleção de unidade (Santa Thereza ou Palmas Medical) em toda importação e em todo filtro.
3.  Classificação de itens: OPME, medicamento, material médico comum, outros.
4.  Gestão de glosas: valor, status (aceita/não aceita/em recurso/recuperada), motivo, justificativa.
5.  Filtros por data, procedimento, material, convênio, unidade, status de glosa, motivo.
6.  Busca rápida e confiável por item (descrição, código, lote, registro ANVISA).
7.  Controle de pagamentos (valor faturado, pago, glosado, recuperado, saldo).
8.  Exportação de relatórios (XLSX, CSV, PDF).
9.  Autenticação e perfis de acesso.
2.2 Fora do MVP (fases seguintes)
• Cruzamento compra (nota fiscal) x utilização (conta médica).
• Sugestão automática de justificativa de recurso de glosa.
• Integração direta com portais de convênios.
3. Arquitetura
Camada
Tecnologia
Papel
App
Flutter (Dart), Riverpod ou Bloc, go_router
Web + mobile, telas, tabelas paginadas, gráficos
API
Django + Django REST Framework
Regras de negócio, autenticação, endpoints
Processamento assíncrono
Celery + Redis
Importação de arquivos grandes, geração de relatórios
Banco
PostgreSQL
Dados relacionais, busca full-text, trigram
Arquivos
Disco local ou S3/MinIO
Guarda do arquivo original (imutável)
Infra
Docker + docker-compose, Nginx
Ambiente reproduzível



Por que PostgreSQL: busca rápida com pg_trgm (similaridade, tolera erro de digitação) e tsvector (full-text em português), sem precisar de Elasticsearch no começo.
Bibliotecas Python sugeridas
• openpyxl (modo read_only=True) ou pandas com calamine para ler XLSX grande sem estourar memória.
• lxml com iterparse para XML grande (leitura em streaming).
• rapidfuzz para similaridade textual na classificação.
• django-filter, drf-spectacular (documentação OpenAPI automática), django-simple-history (auditoria).
• decimal.Decimal para todo valor monetário (nunca float).
4. Modelo de dados
4.1 Entidades principais
Unidade (Hospital)
• id, nome, cnpj, ativo
• Valores iniciais: Kora Hub Norte — Hospital Santa Thereza, Kora Hub Norte — Hospital Palmas Medical.
Convenio (Operadora)
• id, nome, registro_ans, ativo
ArquivoImportacao
• id, unidade, convenio (opcional), tipo (xlsx/xml), nome_original, hash_sha256, tamanho, status (recebido, processando, concluído, concluído com erros, falhou), total_linhas, linhas_ok, linhas_erro, usuario, criado_em
• O hash impede importar o mesmo arquivo duas vezes sem aviso.
ContaMedica
• id, unidade, convenio, arquivo_importacao, numero_conta, numero_guia, paciente_ref (identificador, ver LGPD), data_atendimento, data_internacao, data_alta, data_envio, status_conta, valor_apresentado, valor_glosado, valor_recuperado, valor_pago
• Chave única sugerida: (unidade, convenio, numero_conta, numero_guia).
Procedimento
• id, conta, codigo_tuss, descricao, data_realizacao, medico_ref, valor
ItemConta (o coração do sistema)
• id, conta, procedimento (opcional), linha_origem (nº da linha no arquivo), dados_brutos (JSONB com a linha original completa)
• codigo_tabela (TUSS/TNUMM/CBHPM/própria), codigo_item, descricao, descricao_normalizada
• tipo_item (OPME, medicamento, material_comum, taxa/diária, outro)
• classificacao_origem (regra, similaridade, manual), classificacao_score, classificacao_motivo
• registro_anvisa, lote, fabricante
• quantidade, valor_unitario, valor_total, data_utilizacao
• valor_glosado, valor_recuperado
Glosa
• id, item (ou conta, quando a glosa for de nível conta), data_glosa
• valor_glosado, codigo_motivo, descricao_motivo
• status: aplicada, aceita (hospital aceitou a perda), nao_aceita (hospital vai contestar), em_recurso, recuperada_parcial, recuperada_total, encerrada
• justificativa (texto livre do hospital), justificativa_operadora
• valor_recuperado, data_recurso, data_resposta, usuario_responsavel
MotivoGlosa (tabela de apoio)
• codigo (padrão TISS), descricao, categoria (administrativa, técnica, documentação, autorização, preço/tabela, outra)
Pagamento
• id, conta, data_pagamento, valor_pago, referencia_lote, observacao
CatalogoItem (catálogo mestre, o que torna a busca confiável)
• id, codigo, descricao_padrao, tipo_item, eh_opme, registro_anvisa, fabricante, sinonimos, ativo
RegraClassificacao
• id, tipo_regra (prefixo de código, tabela, palavra-chave, regex, registro ANVISA), padrao, tipo_resultado, prioridade, ativo
LogAuditoria
• usuario, acao, entidade, entidade_id, antes, depois, criado_em
4.2 Índices obrigatórios
• ItemConta(conta, tipo_item), ItemConta(data_utilizacao), ItemConta(codigo_item).
• Glosa(status, data_glosa), Glosa(codigo_motivo).
• ContaMedica(unidade, convenio, data_atendimento).
• GIN com pg_trgm em ItemConta.descricao_normalizada e CatalogoItem.descricao_padrao.
• GIN tsvector (configuração portuguese) para busca full-text.
5. Importação de arquivos (XLSX e XML)
5.1 Fluxo
1.  Usuário escolhe a unidade, o convênio (se aplicável) e envia o arquivo.
2.  API salva o arquivo original, calcula o hash e cria ArquivoImportacao com status recebido.
3.  Tarefa Celery assume e processa em lotes (ex.: 1.000 linhas por transação).
4.  Cada linha passa por: leitura → mapeamento de colunas → validação → normalização → classificação → gravação.
5.  Linhas com erro vão para LinhaImportacaoErro (linha, coluna, motivo, valor encontrado).
6.  Ao final, o app mostra um resumo de conferência: total de linhas lidas, gravadas, com erro e soma de valores do arquivo x soma gravada no banco. Se não bater, a importação é sinalizada.
5.2 Mapeamento de colunas (ponto crítico)
Planilhas de convênios diferentes têm colunas diferentes. Solução: perfil de mapeamento por unidade + convênio + tipo de arquivo.
• Tela onde o usuário associa colunas do arquivo aos campos do sistema (ex.: coluna "Vl. Item" → valor_total).
• Mapeamento salvo e reutilizado nos próximos uploads.
• Detecção automática por similaridade do nome da coluna, com confirmação do usuário na primeira vez.
• Colunas não mapeadas continuam guardadas em dados_brutos (nada se perde).
5.3 Regras de leitura e limpeza
• XLSX: ler em modo streaming, detectar a linha de cabeçalho (nem sempre é a 1), ignorar linhas de total/subtotal.
• XML: ler com iterparse, validar contra o schema TISS quando for XML TISS; guardar a versão do padrão.
• Datas: aceitar dd/mm/aaaa, aaaa-mm-dd e datas seriais do Excel; guardar sempre como date.
• Valores: converter 1.234,56 e 1234.56 para Decimal; rejeitar valores não numéricos (vai para erros).
• Códigos: remover espaços, zeros à esquerda preservados (guardar como texto, nunca número).
• Descrição: gerar descricao_normalizada (maiúsculas, sem acento, sem pontuação, espaços únicos).
5.4 Reimportação e duplicidade
• Mesmo hash de arquivo → avisar e bloquear (com opção de forçar).
• Mesma conta/guia em arquivo novo → atualizar (não duplicar), mantendo histórico em auditoria.
• Reimportação de retorno de glosa atualiza Glosa e valor_glosado do item, não cria item novo.
5.5 Desempenho esperado
• 20 mil linhas: importação em poucos minutos, com barra de progresso no app (polling ou WebSocket).
• Usar bulk_create em lotes e desativar sinais pesados durante a importação.
• Arquivos acima de 100 mil linhas devem continuar funcionando (processamento em streaming, sem carregar tudo na memória).
6. Classificação de itens (OPME x medicamento x material comum)
Esta é a parte mais sensível do sistema. Abordagem em camadas, da mais confiável para a menos:
1.  Catálogo mestre / código: código do item (TUSS, TNUMM, código interno) encontrado no CatalogoItem → classificação direta, score 100.
2.  Regra por tabela/faixa de código: ex.: itens da tabela TUSS de materiais e OPME; faixas conhecidas.
3.  Registro ANVISA presente e compatível com produto para saúde implantável/de uso especial.
4.  Palavras-chave e regex: prótese, órtese, stent, parafuso, placa, cage, enxerto, fio-guia, cateter específico, marcapasso etc. (lista editável pelo usuário, sem mexer no código).
5.  Similaridade textual (rapidfuzz/pg_trgm) contra o catálogo mestre.
6.  Revisão humana: itens com score abaixo do limiar vão para a fila "A classificar".
Regras importantes
• Cada item guarda classificacao_origem, score e motivo.
• Quando o usuário corrige a classificação, a correção vira regra/catálogo e é aplicada nos próximos arquivos (o sistema aprende com o uso).
• Reclassificação em lote: ao mudar uma regra, o sistema mostra quantos itens seriam afetados antes de aplicar.
• Itens ambíguos nunca são empurrados para OPME "no chute": ficam na fila de revisão.
• Métrica de qualidade: % de itens classificados automaticamente, % revisados manualmente, taxa de correção.
Ponto a definir com você: a regra exata do hospital para considerar um item OPME (só tabela TUSS? lista interna? presença de registro ANVISA?). Isso muda a camada 2 e 3.
7. Gestão de glosas
7.1 Ciclo de vida
aplicada → decisão do hospital → aceita (perda assumida) ou nao_aceita → em_recurso → recuperada_parcial / recuperada_total / encerrada (recurso negado).
7.2 Campos e cálculos
• Valor apresentado = soma dos itens enviados.
• Glosa aplicada = valor glosado pela operadora.
• Glosa aceita = glosa que o hospital decidiu não contestar.
• Glosa não aceita = glosa que será contestada.
• Glosa recuperada = valor efetivamente revertido e pago.
• Glosa líquida (perda real) = aplicada − recuperada.
• % de glosa = glosa aplicada / valor apresentado.
• % de recuperação = recuperada / glosa não aceita (ou / aplicada, configurável).
Todas as fórmulas ficam documentadas em uma tela de ajuda, e o mesmo cálculo roda no backend (nunca no app) para garantir que relatório e tela mostrem o mesmo número.
7.3 Motivo e justificativa
• Motivo vem do código TISS quando disponível (tabela de apoio editável).
• Justificativa do hospital: texto livre obrigatório ao marcar uma glosa como não aceita ou aceita.
• Modelos de justificativa reutilizáveis por motivo (ex.: "documentação anexada em...").
• Anexos no recurso (PDF, imagem) vinculados à glosa.
• Histórico de todas as mudanças de status (quem, quando, o quê).
7.4 Ações em lote
• Selecionar várias glosas filtradas e marcar como aceitas/não aceitas com a mesma justificativa.
• Exigir confirmação mostrando quantidade e valor total afetado.
8. Busca rápida e confiável
O problema: as contas misturam OPME, medicamentos e materiais comuns, com descrições bagunçadas.
Estratégia
1.  Busca exata por código (item, lote, registro ANVISA, número de conta/guia): usa índice B-tree, resposta imediata.
2.  Busca textual: tsvector em português + pg_trgm para tolerar erro de digitação e abreviações.
3.  Ranking: código exato > prefixo > full-text > similaridade.
4.  Filtros combinados com a busca: tipo de item, unidade, convênio, período, status de glosa.
5.  Paginação por cursor (não por offset) nas listas grandes, para continuar rápido em tabelas com centenas de milhares de linhas.
6.  Sinônimos e abreviações editáveis (ex.: "PARAF" → "PARAFUSO").
7.  Destaque do termo encontrado nos resultados.
Meta de desempenho: resposta de busca abaixo de 300 ms em base com 1 milhão de itens (a validar em teste de carga).
9. Filtros e relatórios
9.1 Filtros disponíveis (combináveis)
• Unidade (Santa Thereza, Palmas Medical ou ambas)
• Período (data de atendimento, utilização, envio, glosa ou pagamento)
• Convênio
• Procedimento (código ou descrição)
• Material/item (código, descrição, tipo, fabricante)
• Tipo de item (OPME, medicamento, material comum)
• Status da glosa (aplicada, aceita, não aceita, em recurso, recuperada)
• Motivo de glosa
• Faixa de valor
• Status da conta e do pagamento
Filtros salvos pelo usuário ("minhas visões") e compartilháveis.
9.2 Relatórios do MVP
1.  Contas médicas: lista com valores apresentado, glosado, recuperado, pago e saldo.
2.  Itens glosados: item, tipo, valor, motivo, justificativa, status.
3.  OPME por procedimento e por período.
4.  Glosa por motivo (ranking e evolução mensal).
5.  Glosa por convênio e por unidade.
6.  Recuperação de glosa (aplicada x recuperada x perda líquida).
7.  Pagamentos (previsto x pago x em aberto).
8.  Itens a classificar (fila de revisão).
9.  Erros de importação por arquivo.
9.3 Exportação
• XLSX e CSV (exportação grande processada em segundo plano, com aviso quando pronta).
• PDF para relatórios executivos.
• Toda exportação registra filtros usados, data/hora, usuário e unidade no cabeçalho.
10. API (Django REST Framework)
Prefixo /api/v1/. Autenticação por JWT (djangorestframework-simplejwt).
Recurso
Endpoints principais
Auth
POST /auth/login, POST /auth/refresh, GET /auth/me
Unidades
GET /unidades
Importações
POST /importacoes (upload), GET /importacoes, GET /importacoes/{id} (progresso), GET /importacoes/{id}/erros
Mapeamentos
GET/POST /mapeamentos
Contas
GET /contas, GET /contas/{id}, GET /contas/{id}/itens
Itens
GET /itens (filtros), PATCH /itens/{id} (reclassificar)
Busca
GET /busca?q=...&tipo=...&unidade=...
Glosas
GET /glosas, PATCH /glosas/{id}, POST /glosas/acao-em-lote
Pagamentos
GET/POST /pagamentos
Catálogo e regras
GET/POST/PATCH /catalogo, /regras
Relatórios
GET /relatorios/{tipo}, POST /relatorios/{tipo}/exportar
Dashboard
GET /dashboard/resumo
Documentação OpenAPI gerada automaticamente com drf-spectacular.
11. Interface (Flutter)
11.1 Telas
1.  Login
2.  Dashboard: seletor de unidade no topo, cartões com apresentado, glosado, recuperado, pago, % de glosa; gráficos por mês, por motivo, por convênio.
3.  Importar arquivo: escolher unidade/convênio, arrastar arquivo, mapear colunas, acompanhar progresso, ver resumo de conferência.
4.  Contas médicas: tabela com filtros, abre detalhe da conta (itens, glosas, pagamentos).
5.  Itens e busca: busca global com resultados instantâneos e filtros laterais.
6.  Glosas: lista, detalhe, edição de status/justificativa, ação em lote.
7.  Classificação (fila de revisão): itens a classificar com sugestão do sistema e botões de confirmar/corrigir.
8.  Pagamentos.
9.  Relatórios e exportações.
10.  Configurações: catálogo, regras, motivos de glosa, mapeamentos, usuários.
11.2 Diretrizes de interface
• Layout adaptativo: tabela completa no desktop, cartões no celular.
• Tabelas grandes com paginação por cursor e rolagem infinita, nunca carregando 20 mil linhas de uma vez.
• Seletor de unidade sempre visível e persistente entre telas.
• Valores sempre em R$ com 2 casas, alinhados à direita.
• Cores de status consistentes (glosa aplicada, em recurso, recuperada).
• Acessibilidade: contraste, tamanho de fonte ajustável, navegação por teclado na web.
• Estados de carregamento, vazio e erro em toda tela.
11.3 Estrutura sugerida do projeto Flutter
lib/
  core/        (tema, rotas, cliente HTTP, formatadores)
  features/
    auth/
    dashboard/
    importacao/
    contas/
    itens_busca/
    glosas/
    classificacao/
    pagamentos/
    relatorios/
    configuracoes/
  shared/      (widgets, tabela paginada, filtros)
12. Estrutura sugerida do projeto Django
backend/
  config/        (settings, urls, celery)
  apps/
    accounts/    (usuários, perfis, permissões)
    unidades/
    importacao/  (parsers xlsx/xml, mapeamentos, tarefas)
    contas/      (conta, procedimento, item)
    glosas/
    pagamentos/
    catalogo/    (catálogo mestre, regras, classificador)
    busca/
    relatorios/
  tests/
13. Segurança, LGPD e auditoria
Dados de saúde são dados pessoais sensíveis pela LGPD.
• Controle de acesso por perfil e por unidade (usuário só vê as unidades permitidas).
• Perfis sugeridos: Administrador, Faturamento/Glosa (edita), Consulta (só leitura).
• Minimizar dados do paciente: usar identificador/carteirinha, evitar guardar nome e CPF se não for essencial.
• Criptografia em trânsito (HTTPS) e backup criptografado do banco e dos arquivos.
• Log de auditoria de quem viu, alterou e exportou o quê.
• Política de retenção dos arquivos originais.
• Nada de dados reais em ambiente de desenvolvimento: usar base anonimizada para testar.
14. Qualidade e testes
• Testes de parser com arquivos reais anonimizados (xlsx e xml) e casos ruins (data inválida, valor com texto, linha vazia, coluna faltando).
• Teste de conferência: soma do arquivo = soma do banco.
• Testes do classificador com um conjunto de referência rotulado manualmente (precisão e revocação medidas).
• Teste de carga: importação de 20k, 100k e 500k linhas; busca com 1 milhão de itens.
• Testes de fórmulas de glosa (aplicada, aceita, recuperada, percentuais).
• CI com GitHub Actions: lint, testes e build.
15. Roadmap sugerido
Fase 0 — Descoberta (1 semana)
• Analisar arquivos reais (xlsx e xml) de cada unidade e convênio.
• Definir colunas, regra de OPME e lista de motivos de glosa.
Fase 1 — Fundação
• Projeto Django, Docker, PostgreSQL, autenticação, unidades, perfis.
• Projeto Flutter com login, tema e seletor de unidade.
Fase 2 — Importação
• Parsers xlsx/xml, perfil de mapeamento, fila Celery, erros e conferência.
Fase 3 — Classificação e busca
• Catálogo, regras, classificador em camadas, fila de revisão, busca full-text/trigram.
Fase 4 — Glosas e pagamentos
• Ciclo de glosa, justificativas, ação em lote, controle de pagamento.
Fase 5 — Relatórios e dashboard
• Filtros avançados, relatórios, exportação, dashboard.
Fase 6 — Evolução
• Cruzamento compra x utilização (nota fiscal), alertas, sugestão de justificativa, previsão de glosa.
16. Ideias extras (sugestões que você não pediu)
1.  Conferência automática na importação (soma do arquivo x soma do banco): evita número errado chegar no relatório.
2.  Fila "a classificar" com aprendizado: cada correção manual melhora o próximo arquivo.
3.  Perfis de mapeamento por convênio: resolve o problema de cada operadora mandar um layout diferente.
4.  Alerta de glosa recorrente: destacar item + motivo + convênio que se repetem (ex.: mesmo OPME glosado 10 vezes pelo mesmo motivo), que é onde está o dinheiro a recuperar.
5.  Controle de prazo de recurso: cada convênio tem prazo para contestar glosa; o sistema mostra glosas perto de vencer.
6.  Detecção de divergência de preço: comparar o valor unitário cobrado com o histórico do mesmo item e com a tabela contratada.
7.  Comparativo entre as duas unidades: mesmo item, mesmo convênio, glosa diferente em cada hospital.
8.  Cruzamento com nota fiscal (XML NFe): conferir se o OPME cobrado foi realmente comprado (lote/registro ANVISA), útil para auditoria e defesa de glosa.
9.  Conferência de registro ANVISA e lote no item cobrado.
10.  Modo "somente leitura" para auditoria externa.
11.  Importação incremental de retorno de glosa (o arquivo da operadora atualiza glosas existentes).
12.  Painel de qualidade dos dados: % de itens sem código, sem data, sem registro ANVISA.
13.  Backup e restauração testados (não só configurados).
17. O que ainda falta definir (perguntas em aberto)
1.  Arquivos de exemplo: um XLSX e um XML reais (anonimizados) de cada unidade para definir os parsers. Sem isso, qualquer mapeamento é suposição.
2.  Padrão do XML: é TISS (qual versão), XML de NF-e ou outro formato do sistema hospitalar?
3.  Regra de OPME: qual critério o hospital usa hoje (tabela, lista interna, ANVISA)?
4.  Convênios: quais são os principais e quanto o layout varia entre eles?
5.  Origem das glosas: vêm no mesmo arquivo da conta ou em um arquivo de retorno separado da operadora?
6.  Usuários: quantas pessoas vão usar, e quem pode alterar status de glosa?
7.  Hospedagem: servidor próprio, nuvem ou rede interna do hospital? (afeta LGPD e deploy)
8.  Os dois hospitais compartilham catálogo de itens ou cada um tem o seu?
9.  Moeda de referência para datas: data de atendimento, de utilização ou de envio é a principal para os relatórios?
10.  Volume mensal: quantos arquivos e linhas por mês, para dimensionar servidor e fila.
18. Critérios de aceite do MVP
• Importa XLSX de 20 mil linhas sem travar, com progresso visível e resumo de conferência batendo 100%.
• Importa XML válido e rejeita XML inválido com mensagem clara.
• Classifica itens com origem e score, e permite correção manual que vira regra.
• Busca por código e descrição responde em menos de 1 segundo em base grande.
• Glosas com status, motivo e justificativa, e os totais (aplicada, aceita, não aceita, recuperada) batem com os itens.
• Filtros por unidade, data, procedimento, material, status e motivo funcionando juntos.
• Exporta relatórios em XLSX/CSV com os mesmos números da tela.
• Interface funcional em desktop e celular.
19. Próximo passo imediato
Me envie (anonimizados) um XLSX e um XML reais. Com eles eu refino o modelo de dados, monto o perfil de mapeamento e escrevo os primeiros parsers e models Django.
## 20. Análise da planilha real (confirmados-itens, 13/11/2026)

Arquivo analisado: 1 aba, **491 linhas e 21 colunas**, só da unidade *Palmas Medical*, com 132 contas e 45 protocolos.

### 20.1 Totais

- Valor processado: R$ 478.391,86
- Valor liberado: R$ 80.679,85
- Valor de glosa: R$ 397.712,01
- Glosa recuperada (RRG): R$ 5.711,70
- Glosa mantida (RRG): R$ 364.445,15

Em 100% das linhas, processado − liberado = glosa. Essa regra vira **validação obrigatória** na importação.

### 20.2 Achado crítico: o OPME vem agregado

Existem 20 linhas com a descrição **"MAT/MED/OPME"** (códigos 88888882 e 88888883), em 12 contas. Somam **R$ 363.620,90 de glosa, 91% do total**, todas com o motivo 1705 (valor apresentado a maior). **Neste arquivo o OPME não aparece item a item**: é uma linha-balde por conta. A justificativa do recurso traz o item em texto livre (nome do medicamento, valor da NF, percentual).

Consequências:

- A classificação por item (seção 6) **não funciona só com esta planilha**. É preciso o detalhamento da conta (XML ou outro export) e/ou as notas fiscais.
- Criar o tipo de item **"agregado MAT/MED/OPME"** e tratar essas linhas à parte nos relatórios.
- Prioridade do MVP: **cruzar a linha agregada com o detalhamento da conta** (mesmo número de conta) para abrir o balde em itens.

### 20.3 O que o código do procedimento já revela

- Código de **8 dígitos** (257 linhas): procedimentos, taxas e pacotes (consulta, TC, RM, diária, pacote de UTI).
- Código de **10 dígitos começando com 0000** (244 linhas): itens internos de medicamento e material (cateter, seringa, curativo, soro, tira de glicose).
- Essa regra separa material/medicamento de procedimento, mas **não separa OPME de material comum**. Serve como camada 2 da classificação.

### 20.4 O que falta no arquivo

- **Nenhuma coluna de data**: "Atendimento" é um número de 6 dígitos. **Os filtros por data não funcionam com este arquivo.** A data virá do XML, de outro export ou, no mínimo, da data do protocolo/importação.
- Não há convênio, lote, registro ANVISA, valor unitário nem tipo do item.
- A unidade só aparece no texto do prestador ("Kora Hub Norte: Medical: Palmas"): mapear para o cadastro de unidades.
- Três colunas vêm 100% vazias (*Situação Item Tréplica*, *Número Protocolo Alerta*, *Classificação Cancelamento ERP*): manter no mapeamento, pois outros arquivos podem preenchê-las.
- **Glosa aceita / não aceita não existe no arquivo**: é decisão do hospital, registrada no sistema.

### 20.5 Qualidade dos dados (validações derivadas)

- **114 linhas em grupos de linhas idênticas (68 excedentes)**. Pode ser item repetido de verdade (ex.: duas linhas de pacote de UTI de R$ 4.870 na mesma conta) ou duplicidade de exportação. Sem chave de linha no arquivo, não dá para distinguir. Regra: **nunca remover automaticamente**; marcar como "possível duplicidade" e exibir para revisão. Chave de linha: *conta + senha + código + quantidade + valores + ordem de repetição*.
- **9 linhas com código de operadora divergente do motivo**: campos multivalor ("1705|1702") e casos com motivo 1705 e código 2111. Guardar os dois campos e separar múltiplos códigos em lista.
- **5 linhas em que recuperada + mantida ≠ glosa** (diferenças pequenas, como 21,45 contra 20,85). Sinalizar como divergência, sem corrigir sozinho.
- **114 linhas sem valor de RRG** (glosa sem recurso respondido) e **313 sem justificativa**.
- O motivo vem como texto único "código - descrição": separar em dois campos.
- O arquivo contém o **nome do beneficiário**. Pelo princípio de minimização (seção 13), guardar apenas o identificador/senha e mascarar o nome na interface.

### 20.6 Status de glosa derivável do arquivo

- **Recuperada total/parcial:** valor recuperado > 0.
- **Mantida:** valor mantido > 0 e recuperado = 0.
- **Sem resposta de recurso:** campos RRG vazios.
- *Aceita* e *não aceita* ficam para o sistema.

### 20.7 Ajustes no spec a partir desta análise

1. Incluir o tipo de item **agregado MAT/MED/OPME** e o fluxo de abertura do agregado em itens (seção 6).
2. Tornar a **data opcional** na importação e criar a regra de data de referência (seção 9).
3. Acrescentar a **chave de linha** e a marcação de possível duplicidade (seção 5.4).
4. Acrescentar as validações de 20.2 a 20.5 ao resumo de conferência (seção 5.1).
5. Cadastrar o perfil de mapeamento "Palmas Medical — confirmados-itens" com as 21 colunas como primeiro perfil real.

### 20.8 Perguntas em aberto que esta planilha gera

1. De onde sai o **detalhamento dos itens do OPME** (XML da conta, relatório do sistema hospitalar, NF)?
2. Existe um export **com data de atendimento ou de realização** do procedimento?
3. A glosa 1705 nas linhas agregadas é "valor a maior" mesmo, ou diferença de tabela/percentual (a justificativa cita NF + 18%)?
4. Existe planilha equivalente do **Santa Thereza**?

---

## 21. Metodologia de desenvolvimento: Spec-Driven Development (SDD)

> Premissa: a **spec é a fonte da verdade**. Código, testes e documentação derivam dela, e mudança de comportamento começa mudando a spec.

### 21.1 Estrutura do repositório

```
repo/
  specs/
    constitution.md        (regras fixas do projeto: stack, precisão monetária, LGPD, padrões)
    00-visao.md            (este documento, versão resumida)
    features/
      001-importacao-xlsx/
        spec.md            (o quê e por quê)
        plan.md            (como: modelos, serviços, endpoints, telas)
        tasks.md           (tarefas pequenas e ordenadas)
        acceptance.md      (critérios de aceite testáveis)
      002-mapeamento-colunas/
      ...
  docs/adr/                (decisões de arquitetura, uma por arquivo)
  api/openapi.yaml         (contrato gerado pelo drf-spectacular e versionado)
  tests/fixtures/          (planilhas e XMLs anonimizados + totais esperados)
  CLAUDE.md                (instruções para o agente de desenvolvimento)
  backend/  app/
```

### 21.2 Fluxo de cada feature

1. **Specify:** escrever `spec.md` (problema, usuários, regras de negócio, fora de escopo).
2. **Clarify:** listar dúvidas e fechar antes de codar (ex.: as perguntas da seção 17 e 20.8).
3. **Plan:** escrever `plan.md` (modelos Django, serializers, endpoints, telas Flutter, impactos no banco).
4. **Tasks:** quebrar em tarefas pequenas, cada uma com um teste que prova que terminou.
5. **Implement:** implementar tarefa por tarefa, testes primeiro quando possível.
6. **Validate:** rodar os critérios de aceite contra os fixtures reais; só então marcar como concluído.

### 21.3 Regras do método

- **Spec antes do código:** PR que muda comportamento deve alterar a spec no mesmo PR (ou antes).
- **Rastreabilidade:** cada regra tem um ID (`RN-001`, `RN-002`...) citado no teste que a cobre e no código-chave.
- **Contrato de API:** o `openapi.yaml` é commitado; o app Flutter consome o contrato e o CI falha se o backend divergir dele.
- **Constituição do projeto** (`constitution.md`), regras que valem para toda feature:
  - valores monetários sempre em `Decimal`, nunca `float`;
  - nenhuma linha é descartada em silêncio (erro vai para a fila de erros);
  - todo total exibido tem conferência contra o arquivo original;
  - nome de paciente nunca é exibido sem máscara;
  - código de item é texto, nunca número.
- **Fixtures reais anonimizados** são a base dos testes. Cada fixture tem um arquivo de **totais esperados** (golden file).
- **Definition of Done:** spec atualizada, testes dos critérios passando, migrations revisadas, OpenAPI atualizado, resumo de conferência batendo.

### 21.4 Template de spec de feature

```
# Feature NNN: <nome>

## Contexto e objetivo
## Usuários e permissões
## Regras de negócio (RN-001, RN-002...)
## Fluxo principal
## Casos de borda e erros
## Critérios de aceite (Dado / Quando / Então)
## Dados de teste (fixtures)
## Fora de escopo
## Perguntas em aberto
```

### 21.5 Exemplo real: critérios de aceite da feature 001 (importação)

Com a planilha de Palmas Medical como fixture:

- **Dado** o arquivo `confirmados-itens` (491 linhas), **quando** importado, **então** 491 linhas são lidas e gravadas, 0 vão para a fila de erros.
- **Então** a soma de *Valor Glosa* no banco é **R$ 397.712,01**, igual à do arquivo.
- **Então** a soma de *Valor Processado Item* é **R$ 478.391,86** e a de *Valor Liberado Item* é **R$ 80.679,85**.
- **Então** a regra processado − liberado = glosa passa em 491 de 491 linhas.
- **Então** 114 linhas ficam marcadas como "possível duplicidade" e nenhuma é removida.
- **Então** 20 linhas ficam com o tipo "agregado MAT/MED/OPME", somando R$ 363.620,90 de glosa.
- **Então** 9 linhas com divergência de código de operadora e 5 com divergência entre recuperada + mantida e glosa aparecem no relatório de conferência.
- **Dado** o mesmo arquivo reenviado, **então** o sistema avisa duplicidade pelo hash e não duplica os dados.

### 21.6 Ordem sugerida das specs de feature

1. `001` Importação XLSX com conferência de totais
2. `002` Perfis de mapeamento de colunas
3. `003` Cadastros: unidades, convênios, motivos de glosa
4. `004` Classificação de itens (camadas 1 a 5) e fila de revisão
5. `005` Agregado MAT/MED/OPME e abertura em itens (depende da resposta 20.8.1)
6. `006` Importação XML
7. `007` Gestão de glosas (status, justificativa, ação em lote)
8. `008` Busca rápida
9. `009` Filtros e relatórios com exportação
10. `010` Pagamentos
11. `011` Dashboard

### 21.7 Uso com agente de desenvolvimento

- `CLAUDE.md` aponta para `specs/constitution.md` e para a spec da feature em andamento.
- O agente trabalha **uma tarefa de `tasks.md` por vez**, roda os testes e só então avança.
- Ferramentas como o GitHub Spec Kit seguem esse mesmo fluxo e podem ser adotadas como opção, mas o método funciona só com os arquivos acima.

---

## 22. Otimizações de Desempenho Web (Flutter Web + infra nginx)

> Spec: `.specs/otimizacoes-desempenho-web/SPEC.md`. Última atualização: 01/12/2026.

### 22.1 Resultados (Lighthouse 13.x, `:8080`, perfil frio)

| Métrica | Baseline JS | Fase 1 (wasm single-thread) | Fase 2 (atual — skwasm multithread + self-host) | Meta |
| :--- | :--- | :--- | :--- | :--- |
| Performance | 0.67 | 0.81 | **0.91** | ≥ 0.85 ✅ |
| TBT | 1700 ms | ~450 ms | **232 ms** | ≤ 300 ms ✅ |
| FCP / LCP | — | 1.6 s / 1.6 s | **0.6 s / 0.6 s** | ≤ 1.8 s ✅ |
| Bootup (JS/Wasm) | 3.0 s | 1.5 s | **0.8 s** | ≤ 1.2 s ✅ |
| Main-thread work | 3.9 s | 2.3 s | **1.5 s** | ≤ 2.0 s ✅ |
| Render-blocking | ~980 ms | ~950 ms | **0 ms** | 0 ms ✅ |
| a11y / BP / SEO | 100 / 81 / 91 | 100 / 81 / 100 | **100 / 81 / 100** | ≥ 95 / ≥ 80 / ≥ 95 ✅ |
| Requisições externas | 4 (Google/gstatic) | 4 | **0** (100% same-origin) | 0 ✅ |

### 22.2 O que foi feito

1. **Self-host da engine (`frontend/web/flutter_bootstrap.js`)**: `canvasKitBaseUrl: "canvaskit/"` serve `skwasm.{js,wasm}` do próprio nginx (zero dependência de `gstatic.com`), habilitando funcionamento offline e redes restritas.
2. **Fontes locais empacotadas (`frontend/assets/fonts/` + `pubspec.yaml`)**: `Inter` (400/500/600/700), `JetBrains Mono` (400/500/600/700) e `Roboto` (400, evita fallback externo) em subset Latin (~320 KB total). Removido `<link>` do Google Fonts em `web/index.html` (eliminou ~980 ms de render-blocking) e adicionados `<link rel="preload" href="main.dart.wasm">` e `<link rel="modulepreload" href="main.dart.mjs">`.
3. **Skwasm multithread via COOP/COEP (`nginx/conf.d/isolation-headers.inc`)**: `Cross-Origin-Opener-Policy: same-origin` e `Cross-Origin-Embedder-Policy: require-corp` nas rotas do frontend. Ativa Web Workers + `SharedArrayBuffer`, reduzindo TBT de ~450 ms para **232 ms** e removendo o aviso de deprecation de `SharedArrayBuffer`. Reversível em 1 include.
4. **Service worker offline-first corrigido (`frontend/web/flutter_service_worker.js` + `build-web-stable.sh`)**:
   - Registrado em `index.html` após `flutter-first-frame` (o loader do Flutter 3.50 não registrava SW sem `serviceWorkerUrl` deprecated).
   - `PRECACHE_URLS` gerado automaticamente por build apenas com os arquivos do alvo ativo (wasm + skwasm + fontes locais — sem baixar `main.dart.js` de 4,3 MB sem uso).
   - Estratégia **cache-first puro** para assets versionados por hash SHA-256 do build (zero re-download em cache hit), **network-first com fallback offline** para navegação e sempre fresh para `/api/`. Validado offline com `opme_nginx` parado.
5. **nginx (`nginx/conf.d/default.conf`, `security-headers.inc`, `nginx.conf`)**:
   - `include /etc/nginx/mime.types` + `mjs` (corrigiu MIME `octet-stream` que desativava o gzip). `gzip_comp_level 6`.
   - Headers de segurança (incluindo **HSTS**) extraídos para `security-headers.inc` e incluídos em **todos** os `location` (antes `add_header` local descartava o HSTS do `server{}`).
   - Assets sem hash servidos com `Cache-Control: no-cache` (revalidação ETag; cache-first fica sob controle atômico do SW).
   - `/robots.txt` próprio (SEO 91 → 100).
6. **Build incremental sem quebrar o bind mount (`frontend/build-web-stable.sh`)**: troca `flutter clean` por limpeza do conteúdo de `build/web` (`find build/web -mindepth 1 -delete`), mantendo o inode do diretório montado no `opme_nginx` (fim do 403 pós-build e builds incrementais em ~2 s). Valida `dart2wasm` no `buildConfig`.
7. **Main thread & Testes**: `RepaintBoundary` em `PaginatedRowEntrance`, `ShimmerBox` e `StatusPulseBadge`. Testes de glosas corrigidos (overflow nos dropdowns `material_ui` e asserts endurecidos com finders escopados em `AnimatedKpiCard` e `DataTable` — 37 testes verdes).
8. **Gate Lighthouse + CI**: `scripts/lighthouse-check.sh` com defaults atualizados (`PERF_MIN=0.85`, `TBT_MAX=300`) e job informativo (`continue-on-error: true`) em `.github/workflows/ci.yml`. HTMLs exportados adicionados ao `.gitignore`.

### 22.3 Pendências opcionais / próximas evoluções

- **Best Practices (81)**: limitado por 2 fatores do próprio Flutter Web em produção: `valid-source-maps` (build usa `--no-source-maps` intencionalmente) e 1 aviso interno do SDK (`Intl.v8BreakIterator` no runtime `main.dart.mjs`).
- **HTTP/2 e Brotli (produção)**: habilitar `http2 on` quando houver TLS na porta 443 e, opcionalmente, usar imagem nginx com `ngx_brotli` (~20–25% menor em wasm/js).
- **Profiling em telas densas**: se houver lentidão em uso real em `relatorios_screen`/`configuracoes_screen`, rodar `flutter run --profile -d chrome` antes de refatorar `ref.watch` com `.select()`.

---

## 23. Desempenho do Frontend (Contas/Tema) & Remoção de Glosa/Status/Atendimento

> Spec: `.specs/perf-frontend-contas-tema-sanitizacao/SPEC.md`. Última atualização: 01/12/2026.
> Execução: subagent-driven (TDD por tarefa + revisão independente). Commits `9ecc061..dc7524d` no branch `perf-contas-glosa-atendimento` (mergeada em `main`).

### 23.1 Problemas resolvidos

| Problema | Causa raiz | Correção |
| :--- | :--- | :--- |
| Freeze ao selecionar/rolar **Contas Médicas** | `PaginatedRowEntrance` (1 `AnimationController` + 1 `Timer`) por **célula** no `DataTable` — ~400 controllers por página | Desktop usa `RepaintBoundary` por célula (sem vSync); animação só nos cards mobile (`ListView.builder`) |
| Freeze ao mudar para **modo claro/escuro** | `themeAnimationDuration: 250ms` anima a árvore inteira; `buildTheme` recria `ThemeData` a cada build | `themeAnimationDuration: Duration.zero`; `buildTheme` memoizado por `(brightness, compact)` |
| **Aba/sessão de Glosas** ainda no detalhe da conta | `_buildGlosasTab`, estado `_glosas*`, tab "Itens & Glosas" | Removidos; restam 2 abas: "Itens da Conta" e "Resumo & Composição" |
| **Status e Atendimento** nas telas de contas | filtro "Status da Conta", ordenação por `data_atendimento`, `_DateFilterField`, linha "Data de Atendimento" | Removidos; card retitulado "Dados da Conta e Rastreabilidade" |

### 23.2 Arquivos alterados

- `frontend/lib/shared/widgets/paginated_table.dart` — desktop: `RepaintBoundary` por célula; mobile: `PaginatedRowEntrance` preservado.
- `frontend/lib/shared/widgets/animations.dart` — doc de `PaginatedRowEntrance` (uso restrito a listas virtualizadas).
- `frontend/lib/features/contas/presentation/screens/contas_lista_screen.dart` — Status/Atendimento/ordenação removidos; página fixada em 50.
- `frontend/lib/features/contas/presentation/screens/conta_detalhe_screen.dart` — aba/sessão de Glosas removida; linha "Data de Atendimento" removida.
- `frontend/lib/core/theme/app_theme.dart` — cache `(Brightness, bool) → ThemeData`.
- `frontend/lib/main.dart` — `themeAnimationDuration: Duration.zero`.
- Testes novos: `performance_contas_test.dart`, `theme_switch_performance_test.dart`, `ui_sanitizacao_test.dart`.

### 23.3 Validação

- `cd frontend && flutter test` → **45/45 PASS**.
- `flutter analyze` nos arquivos tocados → limpo (apenas avisos pré-existentes).
- Gate SDD: `python3 ~/.agents/skills/spec-driven-development/scripts/sdd_gate.py .specs/perf-frontend-contas-tema-sanitizacao` → `exit 0`.
