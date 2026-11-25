# Network

Módulo voltado ao diagnóstico e troubleshooting de redes em ambientes Windows.

## Objetivo

Automatizar testes de conectividade, identificar possíveis problemas de rede e auxiliar na resolução de falhas.

## Funcionalidades implementadas

- Teste de conectividade TCP.
- Identificação dinâmica do gateway padrão IPv4.
- Verificação da comunicação com o gateway via ICMP.
- Teste de conectividade externa via ICMP.
- Verificação da resolução DNS.
- Tratamento de erros.
- Exibição padronizada dos resultados com diferenciação por cores.

## Funcionalidades planejadas

- Interpretação automatizada dos resultados.
- Identificação de possíveis causas de falhas.
- Recomendações de troubleshooting.
- Correções automatizadas mediante autorização.
- Geração de relatórios de diagnóstico.

## Execução

A partir da raiz do repositório:

`.\network\network-diagnostics.ps1`

## Compatibilidade

- Windows
- Windows PowerShell 5.1

## Validação

Os caminhos condicionais de sucesso e falha foram verificados por meio de testes reais e simulações controladas, sem alterações nas configurações de rede do computador.

## Status

Em desenvolvimento — Automação básica dos testes concluída. Próxima etapa: interpretação automatizada dos diagnósticos.