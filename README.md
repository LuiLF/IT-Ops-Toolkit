# IT-Ops-Toolkit

Conjunto de ferramentas e scripts voltados à automação de operações de TI, diagnóstico de redes, administração de sistemas e segurança da informação.

## Objetivo

Aplicar conhecimentos de infraestrutura, redes e segurança da informação no desenvolvimento de ferramentas que auxiliem atividades operacionais de TI, com foco em automação, diagnóstico, troubleshooting e documentação técnica.

## Módulos

| Módulo | Escopo | Status |
| --- | --- | --- |
| [Network](./network/README.md) | Diagnóstico e troubleshooting de redes | Concluído |
| [System](./system/README.md) | Administração e diagnóstico de sistemas | Concluído |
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

## System

Segundo módulo desenvolvido, voltado ao diagnóstico de sistemas Windows, à identificação de possíveis anormalidades e ao apoio ao troubleshooting, sem realizar correções automáticas.

Principais funcionalidades:

- Inventário de hardware, sistema operacional e tempo de atividade.
- Diagnóstico de utilização de CPU, memória e espaço em disco.
- Identificação dos processos com maior consumo de recursos.
- Avaliação de serviços conforme sua criticidade e estado.
- Coleta e interpretação de eventos dos registros System e Application.
- Correlação de evidências, conclusão do diagnóstico e exportação de relatórios.
- Tratamento de dados indisponíveis e testes automatizados com Pester.

### Demonstração

![Demonstração do diagnóstico de sistema e da exportação do relatório](./system/assets/system-overview.gif)

Durante a validação, o módulo identificou registros de setores defeituosos em um HDD cujo status geral, consultado com `Get-Disk`, era `Healthy`. Uma investigação complementar com o CrystalDiskInfo apresentou atributos S.M.A.R.T. em alerta, corroborando os indícios encontrados pelo Toolkit. O caso está documentado no [README do módulo System](./system/README.md#caso-real-identificação-de-setores-defeituosos), junto às instruções de execução, testes e limitações.

## Tecnologias utilizadas

- Windows
- Windows PowerShell 5.1
- CIM e Windows Event Log
- Pester
- Git

## Status do projeto

Os módulos Network e System estão concluídos. Os demais módulos estão planejados para desenvolvimento progressivo.

| Módulo | Testes automatizados aprovados na validação |
| --- | ---: |
| Network | 24/24 |
| System | 71/71 |

## Licença

Este projeto está sob a [licença MIT](./LICENSE).