# IT-Ops-Toolkit

Conjunto de ferramentas e scripts voltados à automação de operações de TI, diagnóstico de redes, administração de sistemas e segurança da informação.

## Objetivo

Aplicar conhecimentos de infraestrutura, redes e segurança da informação no desenvolvimento de ferramentas que auxiliem atividades operacionais de TI, com foco em automação, diagnóstico, troubleshooting e documentação técnica.

## Módulos

| Módulo | Escopo | Status |
| --- | --- | --- |
| [Network](./network/README.md) | Diagnóstico e troubleshooting de redes | Concluído |
| System | Administração e diagnóstico de sistemas | Planejado |
| Security | Verificações de segurança e integridade de arquivos | Planejado |
| Automation | Automação de tarefas operacionais e manutenção | Planejado |
| Monitoring | Monitoramento de serviços, disponibilidade e análise de logs | Planejado |

## Network

Primeiro módulo desenvolvido, voltado ao diagnóstico e troubleshooting de redes em ambientes Windows.

Principais funcionalidades:

- Testes de conectividade TCP, ICMP e resolução DNS.
- Identificação dinâmica de rotas padrão IPv4.
- Interpretação automatizada dos resultados.
- Troubleshooting e recomendações contextualizadas.
- Correções mediante autorização do usuário.
- Geração de relatórios de diagnóstico.
- Tratamento de erros e testes automatizados com Pester.

### Demonstração

![Demonstração do diagnóstico de rede](./network/assets/diagnostic-demo.gif)

A documentação completa, incluindo arquitetura, requisitos, instruções de execução, testes e limitações, está disponível no [README do módulo Network](./network/README.md).

## Tecnologias utilizadas

- Windows
- Windows PowerShell 5.1
- Pester
- Git

## Status do projeto

O módulo Network está concluído. Os demais módulos estão planejados para desenvolvimento progressivo.

## Licença

Este projeto está sob a [licença MIT](./LICENSE).