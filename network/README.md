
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

## Funcionalidades planejadas

- Correções automatizadas mediante autorização.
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

## Validação

- Testes de conectividade realizados em ambiente Windows.
- Validação de 24 combinações simuladas de resultados para a interpretação automatizada dos diagnósticos.
- Testes de acionamento das funções de troubleshooting.
- Verificação do comportamento em condições normais de conectividade.
- Testes realizados sem alterações nas configurações de rede do computador.

## Limitações conhecidas

- O diagnóstico é baseado nos destinos e protocolos testados.
- A ausência de resposta ICMP não indica necessariamente uma falha de conectividade.
- O cache DNS pode influenciar os resultados das consultas.
- Ambientes com múltiplos gateways e interfaces ainda necessitam de tratamento aprimorado.
- As simulações não substituem a validação em cenários reais de falha.

## Status

**Versão de desenvolvimento: v0.3**

Troubleshooting assistido implementado.

Próxima etapa: correções automatizadas mediante autorização do usuário.
