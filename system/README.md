# System

Módulo voltado à automação do diagnóstico e troubleshooting de sistemas em ambientes Windows.

## Objetivo

Coletar informações sobre o sistema, identificar condições que merecem atenção e auxiliar na investigação de problemas operacionais por meio de diagnósticos, correlações e recomendações contextualizadas.

O módulo opera em modo somente leitura, sem executar correções automáticas ou modificar configurações do sistema.

## Funcionalidades

### Inventário do sistema

- Identificação do sistema operacional, versão, compilação e arquitetura.
- Identificação dos processadores, núcleos e processadores lógicos.
- Levantamento da memória RAM instalada, utilizável e reservada (estimativa).
- Identificação das unidades locais, sistemas de arquivos e capacidades.
- Consulta da última inicialização e do tempo de atividade.

### Diagnóstico de desempenho

- Amostragem de utilização de CPU, com valores médio, mínimo e máximo.
- Verificação da utilização e da disponibilidade de memória RAM.
- Avaliação da ocupação e do espaço livre das unidades locais.
- Interpretação dos resultados conforme limites de referência definidos pelo Toolkit.
- Tratamento de medições incompletas, inconsistentes ou indisponíveis.

### Diagnóstico de processos

- Duas coletas para calcular a utilização de CPU por processo.
- Normalização do consumo de CPU conforme a quantidade de processadores lógicos.
- Verificação do PID e do horário de inicialização para evitar a comparação de processos distintos.
- Classificação dos processos com maior utilização de CPU e memória.
- Apresentação de Working Set, memória privada e cobertura das medições.

### Diagnóstico de serviços

- Consulta de 12 serviços do Windows relacionados à operação do sistema.
- Classificação dos serviços como essenciais, contextuais ou sob demanda.
- Verificação do estado, tipo de inicialização e PID associado.
- Interpretação contextualizada de serviços parados, pausados ou desabilitados.
- Diferenciação entre estados esperados e informações indeterminadas.

### Análise de eventos

- Consulta aos registros System e Application utilizando `Get-WinEvent`.
- Coleta de eventos críticos, erros e avisos das últimas 24 horas, por padrão.
- Limite padrão de 500 eventos por registro.
- Agrupamento por registro, provedor e ID, com contagem e identificação de recorrências.
- Preservação dos horários e da mensagem da ocorrência mais recente de cada grupo, quando disponível.
- Interpretação de eventos conhecidos e recomendações conforme o catálogo interno.
- Diferenciação entre ausência de correspondências, falhas de consulta e limite de coleta atingido.

### Integração, interface e relatórios

- Diagnóstico completo ou execução individual de cada área.
- Consolidação das avaliações e definição de um status geral.
- Correlação entre desempenho, processos e eventos de armazenamento, quando aplicável.
- Conclusão em linguagem acessível e recomendações contextualizadas.
- Menu interativo e apresentação dos resultados em português, com diferenciação por cores no terminal.
- Exportação opcional de relatórios TXT, reutilizando os dados coletados.

## Arquitetura

O script está organizado em funções distribuídas por responsabilidade, mantendo a implementação em um único arquivo.

| Seção | Responsabilidade |
| --- | --- |
| Consultas CIM e inventário | Coleta e organização das informações do sistema |
| Desempenho | Coleta de métricas e interpretação dos limites de utilização |
| Processos | Amostragem, identificação e classificação do consumo de recursos |
| Serviços | Consulta de estados e avaliação conforme a criticidade |
| Eventos | Consulta, agrupamento e interpretação de ocorrências |
| Integração | Consolidação das avaliações, correlações e status geral |
| Interface e relatórios | Formatação dos resultados, conclusão e exportação |
| Menu principal | Seleção do modo de diagnóstico e interação com o usuário |

As informações são estruturadas em objetos PowerShell (`PSCustomObject`), separando a coleta, a interpretação e a apresentação dos dados. As funções podem ser carregadas por dot-sourcing sem iniciar o menu, permitindo execução isolada e testes automatizados.

### Estrutura do módulo

```text
system/
├── assets/
│   ├── system-overview.gif
│   ├── disk-health-vs-eventlog.png
│   ├── disk-event-assessment.png
│   ├── disk-smart-validation.png
│   └── pester-results.png
├── reports/
├── tests/
│   └── system-diagnostics.Tests.ps1
├── system-diagnostics.ps1
└── README.md
```

O diretório `reports/` é criado automaticamente durante a exportação e não é versionado pelo Git.

## Fluxo de funcionamento

1. Identificação dos privilégios administrativos da sessão.
2. Coleta das informações conforme o modo selecionado.
3. Interpretação dos dados e identificação de limitações.
4. Consolidação das avaliações e correlação das evidências no diagnóstico completo.
5. Apresentação do resumo, da conclusão e dos resultados.
6. Exportação opcional do relatório, sem repetir a coleta.

## Critérios de diagnóstico

### Classificação dos resultados

| Status | Significado |
| --- | --- |
| OK | Nenhuma anormalidade identificada na verificação realizada |
| Aviso | Condição que merece atenção ou investigação contextual |
| Problema | Condição que atingiu um critério de maior criticidade |
| Indeterminado | Informações insuficientes, indisponíveis ou inconsistentes |

O status geral segue a prioridade Problema > Aviso > Indeterminado > OK. As correlações complementam a interpretação, sem serem contabilizadas como novas avaliações. Limitações parciais de coleta também podem ser apresentadas por meio de notas.

### Limites de desempenho

| Métrica | Aviso | Problema |
| --- | --- | --- |
| CPU (média) | ≥ 80% | ≥ 95% |
| RAM | ≥ 80% de uso ou < 1 GiB disponível | ≥ 90% de uso ou < 0,5 GiB disponível |
| Armazenamento | ≥ 85% de ocupação ou < 10 GiB livres | ≥ 95% de ocupação ou < 5 GiB livres |

Quando mais de um limite é atingido, prevalece a classificação de maior criticidade. Um pico isolado de CPU não determina sozinho uma condição de sobrecarga.

Esses limites são heurísticas adotadas pelo projeto, não padrões universais de falha. O resultado deve ser interpretado considerando a carga de trabalho, os sintomas e o contexto operacional.

### Serviços e eventos

A avaliação de serviços considera sua criticidade, seu estado e seu tipo de inicialização. Um serviço sob demanda configurado para inicialização manual pode estar parado sem representar falha.

Na análise de eventos, o provedor e o ID são considerados em conjunto. Eventos como `disk` ID 7 e `Microsoft-Windows-Ntfs` ID 55 recebem classificação de maior criticidade. Ocorrências repetidas três ou mais vezes na coleta são sinalizadas como recorrentes.

Registros históricos não confirmam, isoladamente, uma falha ativa. Da mesma forma, a correlação entre evidências não comprova causalidade.

## Requisitos e compatibilidade

Ambiente utilizado no desenvolvimento e na validação:

- Windows 10 Home (compilação 19045).
- Windows PowerShell 5.1.

O diagnóstico utiliza recursos nativos do Windows e não exige módulos externos durante a execução. Não é necessário iniciar o PowerShell como administrador, embora determinadas métricas e registros possam depender das permissões disponíveis.

O Pester é necessário apenas para executar os testes automatizados. Outros ambientes e versões do PowerShell não foram validados nesta etapa.

## Execução

A partir da raiz do repositório (`IT-Ops-Toolkit/`):

```powershell
.\system\system-diagnostics.ps1
```

Caso a política de execução impeça a inicialização de um script previamente revisado, é possível ajustar temporariamente a política da sessão atual:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process
```

Essa alteração é limitada à sessão atual do PowerShell e está sujeita às políticas do ambiente.

### Menu principal

| Opção | Funcionalidade |
| --- | --- |
| 1 | Executar diagnóstico completo |
| 2 | Inventário do sistema |
| 3 | Diagnóstico de desempenho |
| 4 | Diagnóstico de processos |
| 5 | Diagnóstico de serviços |
| 6 | Análise de eventos |
| 0 | Sair |

O diagnóstico completo integra os resultados de todas as áreas. As opções individuais permitem consultar uma área específica sem executar as demais.

### Execução isolada das funções

```powershell
. .\system\system-diagnostics.ps1

Get-SystemInventory
Get-SystemPerformance
Get-ProcessPerformance -IntervalSeconds 2 -TopCount 5
Get-SystemServices
Get-SystemEvents -Hours 72 -MaxEvents 500
```

O exemplo de análise de eventos amplia a janela para 72 horas. O intervalo padrão do menu permanece em 24 horas.

### Relatórios

Após cada diagnóstico, o usuário pode optar por exportar os resultados. No modo completo, o terminal apresenta uma visão mais compacta de serviços e eventos, enquanto o TXT preserva os detalhes técnicos disponíveis.

Os relatórios são armazenados localmente em `system/reports/`, seguindo o padrão:

```text
system-diagnostics_yyyyMMdd_HHmmss_fff.txt
```

A exportação utiliza `-NoClobber` para impedir a sobrescrita de um arquivo existente. O relatório inclui o horário, os privilégios da sessão, o tempo de execução, os resultados coletados, as avaliações, as recomendações e as limitações aplicáveis ao modo selecionado.

## Segurança das operações

- Nenhuma correção ou alteração de configuração é executada pelo diagnóstico.
- Não há elevação automática de privilégios administrativos.
- Nenhum relatório é exportado sem autorização do usuário.
- Os relatórios são armazenados localmente e ignorados pelo Git.
- Não há envio automático dos dados coletados a serviços externos.

Mensagens originais dos eventos podem conter nomes de usuário, nomes de computador, SIDs, caminhos e outros dados específicos do ambiente. Os relatórios e as evidências devem ser revisados e anonimizados antes do compartilhamento público.

## Testes e validação

### Validação manual

Durante o desenvolvimento, foram realizados:

- Consultas reais de inventário, desempenho, processos, serviços e eventos em ambiente Windows.
- Verificação de métricas indisponíveis e falhas de consulta.
- Simulação de limites de desempenho e estados de serviços.
- Validação da janela de eventos, recorrências e limite de coleta.
- Investigação de eventos reais de armazenamento e validação das correlações.
- Validação do menu, das opções individuais e da exportação de relatórios.
- Execução final do diagnóstico completo sem privilégios administrativos.

### Testes automatizados

A suíte de testes foi desenvolvida utilizando o Pester e está disponível em:

[`system-diagnostics.Tests.ps1`](./tests/system-diagnostics.Tests.ps1)

Os testes utilizam mocks, dados simulados e arquivos temporários, evitando a necessidade de provocar falhas reais no sistema.

| Área | Cenários aprovados |
| --- | ---: |
| Inventário e consultas CIM | 4 |
| Coleta de desempenho | 4 |
| Regras de desempenho | 23 |
| Diagnóstico de processos | 5 |
| Diagnóstico de serviços | 12 |
| Coleta e interpretação de eventos | 12 |
| Integração e correlações | 6 |
| Apresentação e relatórios | 5 |
| **Total** | **71** |

A suíte contempla, entre outros cenários, amostras inválidas, reutilização de PID, serviços sob demanda, falhas de acesso aos eventos, classificações inesperadas e a regressão de um problema de exportação com linhas vazias.

### Execução dos testes

Versão do Pester utilizada na validação: 6.2.0.

Caso necessário, instale a versão utilizada:

```powershell
Install-Module -Name Pester -RequiredVersion 6.2.0 -Scope CurrentUser
```

A partir da raiz do repositório:

```powershell
Import-Module Pester -RequiredVersion 6.2.0

Invoke-Pester -Path .\system\tests\system-diagnostics.Tests.ps1 -Output Detailed
```

Resultado obtido após a revisão técnica e a padronização da interface em português:

```text
Tests Passed: 71, Failed: 0, Skipped: 0, Inconclusive: 0, NotRun: 0
```

Os scripts utilizam UTF-8 com BOM para preservar os caracteres acentuados no Windows PowerShell 5.1.

## Evidências

### Execução do diagnóstico

Demonstração do diagnóstico completo em uma sessão sem privilégios administrativos, incluindo a apresentação dos resultados, a exportação do relatório TXT e o encerramento da ferramenta.

![Demonstração do diagnóstico de sistema e da exportação do relatório](./assets/system-overview.gif)

Na demonstração, a unidade `R:` foi criada com `subst` para ocultar o caminho pessoal. Ela representa um caminho alternativo para arquivos existentes, não um segundo disco físico.

### Testes automatizados

Resultado da execução dos 71 testes automatizados com Pester.

![Resultados dos testes com Pester](./assets/pester-results.png)

## Caso real: identificação de setores defeituosos

### Contexto

Durante a validação do módulo em 29/11/2026, foram identificadas ocorrências do provedor `disk`, ID 7, relacionadas ao HDD utilizado no ambiente de desenvolvimento.

A consulta com `Get-Disk` apresentava `HealthStatus` igual a `Healthy`. Apesar disso, o registro System continha nove ocorrências com mensagens indicando um setor defeituoso no dispositivo. A quantidade de ocorrências não representa necessariamente nove setores distintos.

![Comparação entre Get-Disk e os eventos de armazenamento](./assets/disk-health-vs-eventlog.png)

### Diagnóstico e interpretação

O Toolkit agrupou os eventos pelo provedor e ID, classificou o resultado como problema e apresentou uma recomendação de backup e investigação do dispositivo.

![Identificação de eventos de setores defeituosos pelo Toolkit](./assets/disk-event-assessment.png)

O caso demonstra a importância de analisar fontes complementares de informação: o espaço livre e o status geral apresentado por uma consulta isolada não garantem a integridade física de um disco. A correlação implementada alerta para a coexistência de ocupação normal e eventos de armazenamento, sem presumir a associação entre um volume e o dispositivo mencionado no evento.

### Validação complementar com S.M.A.R.T.

Para complementar a investigação, os atributos S.M.A.R.T. do HDD foram consultados separadamente com o CrystalDiskInfo. A ferramenta apresentou o status de saúde `Alerta` e os seguintes valores brutos:

| Atributo | Valor bruto |
| --- | ---: |
| 05 — Reallocated Sectors Count (setores realocados) | 0 |
| C5 — Current Pending Sector Count (setores pendentes) | 1 |
| C6 — Uncorrectable Sector Count (setores incorrigíveis) | 1 |

![Validação complementar dos atributos S.M.A.R.T. com CrystalDiskInfo](./assets/disk-smart-validation.png)

O número de série foi ocultado na evidência para preservar a privacidade do dispositivo.

Os atributos C5 e C6 corroboram os indícios de problemas de leitura encontrados nos eventos do Windows. Esses valores não permitem determinar se correspondem ao mesmo setor, nem estabelecer uma relação direta entre cada ocorrência registrada e um setor físico distinto.

O CrystalDiskInfo foi utilizado como ferramenta externa de investigação, não como parte do Toolkit ou dependência para sua execução. A leitura de atributos S.M.A.R.T. não é realizada pelo módulo System nesta versão.

### Recomendações e conclusão

A recomendação foi priorizar o backup dos dados e investigar a condição do HDD com ferramentas complementares. A consulta aos atributos S.M.A.R.T. reforçou a necessidade dessa investigação. O módulo não executou reparos nem confirmou a causa física dos registros.

Como a janela padrão é de 24 horas, as ocorrências deixaram de aparecer nas coletas posteriores quando ficaram fora desse intervalo. Isso não comprova que a condição do disco tenha sido resolvida.

## Limitações conhecidas

- Os limites de utilização são heurísticos e podem gerar avisos ou classificações de problema durante cargas de trabalho legítimas.
- A amostragem de CPU (cinco medições por padrão, separadas por um segundo) pode não capturar problemas intermitentes.
- Os rankings de processos podem ter cobertura parcial devido a permissões, mudanças de processos e métricas indisponíveis.
- Working Set pode incluir páginas compartilhadas; memória privada não equivale necessariamente à RAM residente.
- A análise de armazenamento verifica a ocupação, não o desempenho de I/O ou a saúde física do disco. A leitura de atributos SMART não faz parte desta versão.
- O tempo de atividade pode ser influenciado pela Inicialização Rápida do Windows.
- Os serviços avaliados representam uma seleção de 12 serviços, não todos os serviços instalados.
- A análise de eventos está restrita aos registros, níveis, janela e limite definidos na coleta. Atingir o limite sinaliza uma possível redução de cobertura.
- O catálogo de eventos não contempla todos os provedores e IDs existentes. Eventos desconhecidos recebem interpretação genérica.
- O relatório apresenta a mensagem mais recente disponível por grupo, e não todas as mensagens originais de todas as ocorrências.
- Eventos históricos e correlações não confirmam falhas ativas nem relações de causa e efeito.
- Falhas de gravação podem resultar em relatórios incompletos.
- Os testes automatizados não representam cobertura integral do código nem substituem a investigação de falhas reais.

## Status

Implementação e validação concluídas.

[Voltar ao IT-Ops-Toolkit](../README.md)