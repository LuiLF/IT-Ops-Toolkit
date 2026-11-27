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

## Funcionalidades planejadas

- Interface de interação com o usuário.
- Geração de relatórios de diagnóstico.
- Suporte aprimorado a múltiplas interfaces de rede.
- Ampliação dos testes e validação dos cenários de falha.

## Execução

A partir da raiz do repositório:

```powershell
.\network\network-diagnostics.ps1
```

## Compatibilidade

- Windows
- Windows PowerShell 5.1

## Segurança das operações

- Nenhuma correção é executada sem autorização do usuário.
- As correções são oferecidas de acordo com os resultados do troubleshooting.
- A renovação DHCP é direcionada ao adaptador selecionado.
- Não são realizadas alterações permanentes nos servidores DNS ou nas regras de firewall.

## Validação

- Testes de conectividade realizados em ambiente Windows.
- Validação de 24 combinações simuladas de resultados para a interpretação automatizada dos diagnósticos.
- Testes de acionamento das funções de troubleshooting.
- Verificação do comportamento em condições normais de conectividade.
- Testes de autorização e cancelamento das correções.
- Execução real da limpeza do cache DNS e da renovação DHCP.
- Validação do acionamento contextualizado das correções mediante simulações.
- Verificação dos resultados dos retestes após as correções.

## Limitações conhecidas

- O diagnóstico é baseado nos destinos e protocolos testados.
- A ausência de resposta ICMP não indica necessariamente uma falha de conectividade.
- O cache DNS pode influenciar os resultados das consultas.
- Ambientes com múltiplos gateways e interfaces ainda necessitam de tratamento aprimorado.
- A seleção entre múltiplos adaptadores elegíveis ainda necessita de validação.
- A renovação DHCP pode interromper temporariamente a conectividade.
- As simulações não substituem a validação em cenários reais de falha.

## Status

**Versão de desenvolvimento: v0.4**

Troubleshooting assistido e correções automatizadas mediante autorização implementados.

Próxima etapa: interface de interação com o usuário e geração de relatórios.