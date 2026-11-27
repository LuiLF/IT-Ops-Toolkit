# Network

Módulo voltado ao diagnóstico e troubleshooting de redes em ambientes Windows.

## Objetivo

Automatizar testes de conectividade, identificar possíveis problemas de rede e auxiliar na resolução de falhas.

## Funcionalidades implementadas

### Diagnóstico de rede

- Teste de conectividade TCP.
- Identificação dinâmica do gateway padrão IPv4.
- Verificação da comunicação com o gateway via ICMP.
- Teste de conectividade externa via ICMP.
- Verificação da resolução DNS.
- Tratamento de erros.
- Exibição padronizada dos resultados com diferenciação por cores.
- Interpretação automatizada dos resultados.
- Identificação de possíveis causas de falhas.

### Troubleshooting assistido

- DNS: identificação dos servidores configurados e testes com servidores DNS públicos alternativos.
- Gateway: análise das interfaces de rede, endereçamento IPv4, rota padrão, APIPA e tabela ARP.
- Conectividade externa: rastreamento de rota com Tracert.
- TCP: teste de conectividade com um destino alternativo.
- Recomendações contextualizadas de acordo com os resultados obtidos.

### Correções automatizadas

- Limpeza do cache DNS.
- Renovação direcionada do DHCP.
- Identificação de interfaces elegíveis para renovação DHCP.
- Seleção de adaptador em cenários com múltiplas interfaces elegíveis.
- Acionamento contextualizado das correções.
- Autorização explícita do usuário antes da execução.
- Avisos sobre possíveis impactos na conectividade.
- Tratamento de erros durante as operações.
- Retestes após a execução das correções.

### Interface e interação

- Menu interativo em linha de comando.
- Modo de diagnóstico completo, com correções mediante autorização.
- Modo de diagnóstico sem correções.
- Organização visual das etapas de diagnóstico e troubleshooting.
- Armazenamento estruturado dos resultados durante a execução.
- Resumo final dos testes iniciais, correções e retestes.

### Relatórios de diagnóstico

- Exportação opcional de relatórios em formato TXT.
- Registro da data e horário da geração.
- Registro dos resultados iniciais, estados das correções, retestes e conclusão.
- Criação automática do diretório de relatórios.
- Tratamento de nomes duplicados para evitar sobrescrita.
- Codificação UTF-8.
- Exclusão de informações pessoais e identificadores locais de rede do conteúdo exportado.
- Armazenamento local no diretório `reports/`, ignorado pelo Git.

## Funcionalidades planejadas

- Suporte aprimorado a múltiplas interfaces e gateways.
- Aprimoramento do tratamento de erros e privilégios administrativos.
- Automação dos testes de interpretação dos diagnósticos.
- Ampliação da validação dos cenários de falha.
- Revisão final da compatibilidade e estabilidade.

## Execução

A partir da raiz do repositório:

```powershell
.\network\network-diagnostics.ps1
```

### Menu principal

| Opção | Funcionalidade |
| --- | --- |
| 1 | Executar diagnóstico completo |
| 2 | Executar diagnóstico sem correções |
| 3 | Sobre a ferramenta |
| 0 | Sair |

Após o diagnóstico, o usuário poderá optar pela geração de um relatório.

Os relatórios são armazenados no diretório `reports/`, na raiz do repositório, seguindo o padrão:

```text
network-diagnostics_yyyy-MM-dd_HH-mm-ss.txt
```

## Compatibilidade

- Windows
- Windows PowerShell 5.1

## Segurança das operações

- Nenhuma correção é executada sem autorização do usuário.
- As correções são oferecidas de acordo com os resultados do troubleshooting.
- A renovação DHCP é direcionada ao adaptador selecionado.
- O modo de diagnóstico sem correções impede a execução das operações corretivas.
- Não são realizadas alterações permanentes nos servidores DNS ou nas regras de firewall.
- Nenhum relatório é gerado sem autorização do usuário.
- Os relatórios não incluem endereços IP locais, endereços MAC, nomes de usuários ou nomes de computadores.
- Os relatórios são armazenados localmente e ignorados pelo Git.

## Validação

- Testes de conectividade realizados em ambiente Windows.
- Validação de 24 combinações simuladas de resultados para a interpretação automatizada dos diagnósticos.
- Testes de acionamento das funções de troubleshooting.
- Verificação do comportamento em condições normais de conectividade.
- Testes de autorização e cancelamento das correções.
- Execução real da limpeza do cache DNS e da renovação DHCP.
- Validação do acionamento contextualizado das correções mediante simulações.
- Verificação dos resultados dos retestes após as correções.
- Testes de navegação e execução das opções do menu.
- Validação do bloqueio das correções no modo de diagnóstico sem correções.
- Validação do armazenamento e da apresentação dos resultados.
- Testes de geração e cancelamento da exportação dos relatórios.
- Validação da exportação de retestes mediante dados simulados.
- Verificação do tratamento de nomes duplicados.
- Verificação da privacidade dos relatórios e das regras do `.gitignore`.

## Limitações conhecidas

- O diagnóstico é baseado nos destinos e protocolos testados.
- A ausência de resposta ICMP não indica necessariamente uma falha de conectividade.
- O cache DNS pode influenciar os resultados das consultas.
- Ambientes com múltiplos gateways e interfaces ainda necessitam de tratamento aprimorado.
- A seleção entre múltiplos adaptadores elegíveis ainda necessita de validação.
- A renovação DHCP pode interromper temporariamente a conectividade.
- Algumas operações podem exigir privilégios administrativos, dependendo do ambiente.
- Os relatórios apresentam resultados resumidos, sem incluir toda a saída do troubleshooting.
- Falhas durante a gravação podem resultar em relatórios incompletos.
- Foram observadas inconsistências visuais no terminal integrado do VS Code após a execução do diagnóstico.
- As simulações não substituem a validação em cenários reais de falha.

## Status

**Versão de desenvolvimento: v0.5**

Diagnóstico automatizado, troubleshooting assistido, correções mediante autorização, interface interativa e geração de relatórios implementados.

Próxima etapa: revisão técnica, ampliação dos testes, validação final e preparação para a publicação da v1.0.0.