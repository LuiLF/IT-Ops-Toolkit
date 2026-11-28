# Network

Módulo voltado à automação do diagnóstico e troubleshooting de redes em ambientes Windows.

## Objetivo

Automatizar testes de conectividade, identificar possíveis causas de falhas e auxiliar na resolução de problemas de rede por meio de diagnósticos, recomendações e correções mediante autorização do usuário.

## Funcionalidades

### Diagnóstico de rede

- Teste de conectividade TCP.
- Identificação dinâmica da rota padrão IPv4, considerando as métricas de rota e interface.
- Classificação de rotas convencionais, on-link, ausentes e indeterminadas.
- Verificação da comunicação com o gateway via ICMP.
- Teste de conectividade externa via ICMP.
- Verificação da resolução DNS.
- Interpretação automatizada dos resultados.
- Diferenciação entre falhas de conectividade e erros de execução dos testes.

### Troubleshooting assistido

- **DNS:** identificação dos servidores configurados e consultas com servidores DNS públicos alternativos.
- **Gateway:** análise das interfaces de rede, endereçamento IPv4, rota padrão, APIPA e tabela ARP.
- **Conectividade externa:** rastreamento de rota com `tracert`.
- **TCP:** teste de conectividade com um destino alternativo.
- Recomendações contextualizadas de acordo com os resultados obtidos.

### Correções automatizadas

- Limpeza do cache DNS.
- Renovação direcionada do DHCP.
- Identificação e seleção de interfaces elegíveis.
- Acionamento contextualizado das correções.
- Autorização explícita do usuário antes da execução.
- Tratamento de exceções e códigos de saída.
- Retestes após a execução das correções.

### Interface e relatórios

- Menu interativo em linha de comando.
- Modo de diagnóstico completo e modo sem correções.
- Exibição padronizada dos resultados com diferenciação por cores.
- Identificação dos privilégios administrativos da sessão.
- Resumo final dos testes, correções e retestes.
- Exportação opcional de relatórios em formato TXT.
- Registro de erros e limitações identificados durante a execução.

## Arquitetura

O script está organizado em funções distribuídas por responsabilidade, mantendo a implementação em um único arquivo.

| Seção | Responsabilidade |
| --- | --- |
| Utilitários | Apresentação, registro de erros e identificação de privilégios |
| Testes de conectividade | Consultas DNS e testes TCP e ICMP |
| Análise dos resultados | Seleção de rotas, classificação e interpretação dos diagnósticos |
| Troubleshooting | Investigação complementar das falhas identificadas |
| Correções | Limpeza do cache DNS e renovação DHCP |
| Apresentação e relatórios | Resumo dos resultados e exportação |
| Orquestração | Controle do fluxo de diagnóstico |
| Menu principal | Interação com o usuário |

As funções podem ser carregadas individualmente por dot-sourcing, permitindo a execução isolada e a realização de testes automatizados sem iniciar o menu.

### Estrutura do módulo

```text
network/
├── assets/
│   ├── diagnostic-demo.gif
│   ├── diagnostic-report.png
│   ├── pester-results.png
│   └── error-handling.png
├── reports/
├── tests/
│   └── network-diagnostics.Tests.ps1
├── network-diagnostics.ps1
└── README.md
```

O diretório `reports/` é criado automaticamente durante a exportação dos relatórios e não é versionado pelo Git.

## Fluxo de funcionamento

1. Identificação dos privilégios administrativos.
2. Execução dos testes iniciais de conectividade e identificação da rota padrão IPv4.
3. Interpretação dos resultados.
4. Troubleshooting conforme as falhas identificadas.
5. Oferta de correções, quando aplicável e permitida pelo modo selecionado.
6. Retestes após as correções executadas.
7. Apresentação do resumo final.
8. Exportação opcional do relatório.

## Requisitos e compatibilidade

Ambiente utilizado no desenvolvimento e na validação:

- Windows 10.
- Windows PowerShell 5.1.
- Conectividade IPv4.

A execução do diagnóstico não exige obrigatoriamente privilégios administrativos. Determinadas operações podem depender das permissões e configurações do ambiente.

O Pester é necessário apenas para a execução dos testes automatizados.

## Execução

A partir da raiz do repositório (`IT-Ops-Toolkit/`):

```powershell
.\network\network-diagnostics.ps1
```

Caso a política de execução impeça a inicialização do script, é possível ajustar temporariamente a política da sessão atual:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process
```

Essa alteração é limitada à sessão atual do PowerShell.

### Menu principal

| Opção | Funcionalidade |
| --- | --- |
| 1 | Executar diagnóstico completo |
| 2 | Executar diagnóstico sem correções |
| 0 | Sair |

O diagnóstico completo permite a realização de correções mediante autorização. O modo sem correções realiza os testes e o troubleshooting sem executar operações corretivas.

### Relatórios

Após o diagnóstico, o usuário poderá optar pela exportação dos resultados.

Os relatórios são armazenados localmente no diretório `network/reports/`, seguindo o padrão:

```text
network-diagnostics_yyyy-MM-dd_HH-mm-ss.txt
```

O diretório é criado automaticamente quando necessário. O script trata nomes duplicados para evitar a sobrescrita de relatórios existentes.

Os relatórios incluem:

- Data e horário da geração.
- Privilégios administrativos da sessão.
- Resultados dos testes iniciais.
- Estados das correções e retestes.
- Erros e limitações identificados, quando aplicável.
- Conclusão do diagnóstico.

## Segurança das operações

- Nenhuma correção é executada sem autorização explícita do usuário.
- As correções são oferecidas de acordo com os resultados do troubleshooting.
- A renovação DHCP é direcionada ao adaptador selecionado.
- O modo sem correções impede a execução das operações corretivas.
- Não há elevação automática de privilégios administrativos.
- Não são realizadas alterações permanentes nos servidores DNS ou nas regras de firewall.
- Nenhum relatório é exportado sem autorização.
- Os relatórios são armazenados localmente e ignorados pelo Git.

Os relatórios não incluem intencionalmente identificadores pessoais ou informações detalhadas da rede. Entretanto, mensagens de erro podem conter informações específicas do ambiente e devem ser revisadas antes de qualquer compartilhamento.

## Testes e validação

### Validação manual

Durante o desenvolvimento, foram realizados:

- Testes de conectividade em ambiente Windows.
- Validação de 24 combinações simuladas de resultados para a interpretação dos diagnósticos.
- Simulações de rotas convencionais, on-link e ausentes.
- Testes de acionamento das funções de troubleshooting.
- Execução real da limpeza do cache DNS e da renovação DHCP.
- Testes de autorização e cancelamento das correções.
- Simulações de falhas durante testes e operações corretivas.
- Validação dos retestes após as correções.
- Verificação do bloqueio das correções no modo sem correções.
- Execução com e sem privilégios administrativos.
- Testes de geração e cancelamento da exportação dos relatórios.
- Verificação do tratamento de nomes duplicados.
- Validação do carregamento e da execução isolada das funções.

### Testes automatizados

A suíte de testes foi desenvolvida utilizando o Pester e está disponível em:

[`network-diagnostics.Tests.ps1`](./tests/network-diagnostics.Tests.ps1)

Os testes utilizam mocks para simular comportamentos e falhas sem depender de alterações reais nas configurações de rede.

A suíte contempla:

- Classificação de rotas.
- Seleção de interfaces e rotas.
- Resolução DNS.
- Testes TCP e ICMP.
- Correções DNS e DHCP.
- Tratamento de exceções.
- Orquestração do diagnóstico.

### Execução dos testes

Versão do Pester utilizada na validação: 6.2.0.

Caso necessário, instale o módulo:

```powershell
Install-Module -Name Pester -RequiredVersion 6.2.0 -Scope CurrentUser -Force -SkipPublisherCheck
```

A partir da raiz do repositório (`IT-Ops-Toolkit/`), execute:

```powershell
Import-Module Pester -RequiredVersion 6.2.0

Invoke-Pester -Path .\network\tests\network-diagnostics.Tests.ps1 -Output Detailed
```

Resultado obtido na validação:

```text
Tests Passed: 24, Failed: 0, Skipped: 0, Inconclusive: 0, NotRun: 0
```

A suíte também foi executada com sucesso em uma nova sessão do PowerShell.

## Evidências

### Execução do diagnóstico

Demonstração do funcionamento do menu, dos testes de conectividade e da apresentação dos resultados.

![Execução do diagnóstico de rede](./assets/diagnostic-demo.gif)

### Relatório gerado

Exemplo de relatório exportado após a execução do diagnóstico.

![Relatório de diagnóstico](./assets/diagnostic-report.png)

### Testes automatizados

Resultado da execução dos 24 testes automatizados com Pester.

![Resultados dos testes com Pester](./assets/pester-results.png)

### Tratamento de erros

Demonstração do comportamento da ferramenta diante de falhas simuladas com Pester, preservando os estados indeterminados e impedindo o acionamento indevido de correções.

![Tratamento de falha simulada](./assets/error-handling.png)

## Limitações conhecidas

- O diagnóstico é direcionado a ambientes Windows com conectividade IPv4.
- Os resultados dependem dos destinos e protocolos utilizados nos testes.
- A ausência de resposta ICMP não indica necessariamente uma falha de conectividade.
- O cache DNS pode influenciar os resultados das consultas.
- Cenários complexos de múltiplas interfaces e gateways podem exigir validação adicional.
- A renovação DHCP pode interromper temporariamente a conectividade.
- Algumas operações podem exigir permissões adicionais, dependendo do ambiente.
- Os relatórios apresentam resultados resumidos, sem incluir toda a saída do troubleshooting.
- Falhas durante a gravação podem resultar em relatórios incompletos.
- Os testes automatizados não representam cobertura integral do código.
- As simulações não substituem a validação em cenários reais de falha.

## Status

Implementação e validação concluídas.