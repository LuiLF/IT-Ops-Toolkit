# ------ Testes automatizados de diagnóstico de rede ------
# Suíte Pester: os testes executam as funções reais do script, substituindo
# comandos externos ou dependências por mocks quando necessário.
# Describe agrupa cenários de uma função; It define um cenário individual.
# BeforeAll roda uma vez antes dos testes; BeforeEach prepara cada cenário
# e AfterEach remove os recursos temporários criados pelo cenário.
# Mock substitui o comportamento de um comando no escopo do teste.
# Should valida um resultado; Should -Invoke valida chamadas a comandos simulados.
# -Times N -Exactly exige a quantidade exata de chamadas; -Scope It restringe
# a verificação ao cenário atual, incluindo sua preparação. ParameterFilter
# seleciona somente as chamadas cujos parâmetros correspondem à condição.
# Os mocks isolam dependências: estes testes não comprovam conectividade real
# nem a gravação física do relatório. A validação em ambiente real é complementar.

BeforeAll {
    # Dot-sourcing carrega as funções do script sem executar o menu.
    # PSScriptRoot aponta para tests; .. retorna à pasta network.
    . "$PSScriptRoot\..\network-diagnostics.ps1"
}

# ---------------- Classificação de rotas -----------------

# Testes de função pura: não consultam as rotas reais.
# Os três valores de próximo salto representam os estados previstos.
Describe "Get-DefaultRouteState" {
    It "Deve identificar uma rota convencional" {
        Get-DefaultRouteState -gateway "192.168.1.1" |
        Should -Be "Convencional"
    }

    It "Deve identificar uma rota on-link" {
        Get-DefaultRouteState -gateway "0.0.0.0" |
        Should -Be "On-link"
    }

    It "Deve identificar uma rota ausente" {
        Get-DefaultRouteState -gateway $null |
        Should -Be "Ausente"
    }
}

# --------------------- Resolução DNS ---------------------

# Simula uma resposta de consulta e uma exceção genérica.
# O objetivo é verificar a distinção entre sucesso e resultado indeterminado.
Describe "Test-DnsResolution" {
    It "Deve identificar uma resolução DNS bem-sucedida" {
        # Devolve um objeto semelhante ao retorno de Resolve-DnsName sem consultar o DNS real.
        Mock Resolve-DnsName {
            [PSCustomObject]@{
                Name      = "google.com"
                IPAddress = "142.250.218.14"
                Type      = "A"
            }
        }

        Test-DnsResolution -destino "google.com" |
            Should -Be $true
    }

    It "Deve tratar uma exceção durante a consulta DNS" {
        Mock Resolve-DnsName {
            # Força uma exceção terminante para exercitar o catch da função testada.
            Write-Error "Falha simulada na consulta DNS" -ErrorAction Stop
        }

        Test-DnsResolution -destino "google.com" |
            Should -BeNullOrEmpty
    }
}
# ---------------- Seleção de rota padrão -----------------

# A tabela simulada contém duas rotas padrão e uma rota específica.
# A rota de interface 20 tem a menor métrica total válida (20 + 5).
# A rota específica não pode vencer apenas por ter métrica menor.
Describe 'Get-PreferredDefaultRoute' {
    BeforeEach {
        # BeforeEach recria a mesma tabela de rotas para cada cenário deste grupo.
        Mock Get-NetRoute {
            [pscustomobject]@{ DestinationPrefix='0.0.0.0/0'; InterfaceIndex=10; RouteMetric=10; InterfaceMetric=30 }
            [pscustomobject]@{ DestinationPrefix='0.0.0.0/0'; InterfaceIndex=20; RouteMetric=20; InterfaceMetric=5 }
            [pscustomobject]@{ DestinationPrefix='192.0.2.0/24'; InterfaceIndex=30; RouteMetric=1; InterfaceMetric=1 }
        }
    }
    It 'Seleciona a menor métrica total entre rotas padrão' {
        (Get-PreferredDefaultRoute).InterfaceIndex | Should -Be 20
    }
    It 'Restringe a seleção à interface solicitada' {
        # O filtro deve prevalecer mesmo que outra interface tenha menor métrica total.
        (Get-PreferredDefaultRoute -InterfaceIndex 10).InterfaceIndex | Should -Be 10
    }
    It 'Retorna vazio quando não existe rota na interface' {
        Get-PreferredDefaultRoute -InterfaceIndex 99 | Should -BeNullOrEmpty
    }
}

# ---------------------- Teste ICMP -----------------------

# Verifica que uma resposta negativa ($false) não é confundida com
# um erro de execução ($null). Não envia pacotes reais.
Describe 'Test-DiagnosticIcmp' {
    It 'Preserva uma resposta negativa' {
        Mock Test-Connection { $false }
        Test-DiagnosticIcmp -destino '192.0.2.1' | Should -Be $false
    }
    It 'Distingue exceção de falha de conectividade' {
        Mock Test-Connection { throw 'Erro ICMP simulado' }
        Test-DiagnosticIcmp -destino '192.0.2.1' | Should -BeNullOrEmpty
    }
}

# ----------------------- Teste TCP -----------------------

# Valida a propriedade TcpTestSucceeded do objeto retornado,
# inclusive quando a conexão falha ou o teste lança uma exceção.
Describe 'Test-DiagnosticTcp' {
    It 'Preserva uma conexão malsucedida' {
        Mock Test-NetConnection { [pscustomobject]@{ TcpTestSucceeded=$false } }
        (Test-DiagnosticTcp -destino 'example.com' -porta 443).TcpTestSucceeded | Should -Be $false
    }
    It 'Retorna estado indeterminado diante de exceção' {
        Mock Test-NetConnection { throw 'Erro TCP simulado' }
        (Test-DiagnosticTcp -destino 'example.com' -porta 443).TcpTestSucceeded | Should -BeNullOrEmpty
    }
}

# --------------------- Correção DNS ----------------------

# Simula a autorização, a limpeza do cache e o reteste.
# Verifica estados retornados e se as operações são chamadas quando apropriado.
Describe 'Invoke-DnsCorrection' {
    BeforeEach {
        # A preparação assume autorização e sucesso. Cada It pode substituir esses mocks.
        Mock Read-Host { 'S' }
        Mock Clear-DnsClientCache {}
        Mock Test-DnsResolution { $true }
    }
    It 'Não limpa o cache sem autorização' {
        Mock Read-Host { 'N' }
        (Invoke-DnsCorrection -destino 'example.com').Estado | Should -Be 'Cancelada pelo usuário'
        # O estado Cancelada não basta: nenhuma chamada de limpeza deve ocorrer.
        Should -Invoke Clear-DnsClientCache -Times 0 -Exactly -Scope It
    }
    It 'Limpa o cache simulado e realiza reteste' {
        $r = Invoke-DnsCorrection -destino 'example.com'
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste | Should -Be $true
        Should -Invoke Clear-DnsClientCache -Times 1 -Exactly -Scope It
    }
    It 'Não realiza reteste quando a limpeza falha' {
        Mock Clear-DnsClientCache { throw 'Falha simulada de limpeza' }
        $r = Invoke-DnsCorrection -destino 'example.com'
        $r.Estado | Should -Be 'Falha na execução'
        $r.Reteste | Should -BeNullOrEmpty
        # Uma limpeza malsucedida não deve iniciar o reteste.
        Should -Invoke Test-DnsResolution -Times 0 -Exactly -Scope It
    }
}

# --------------------- Correção DHCP ---------------------

# Usa um adaptador fictício e substitui o executável por uma função de teste.
# Não realiza renovação DHCP real; valida seleção, autorização, código de saída
# e retestes associados à interface escolhida.
Describe 'Invoke-DhcpCorrection' {
    BeforeEach {
        # Nunca encaminhar a chamada ao ipconfig real. A função substituta recebe os argumentos posicionais e simula o código de saída.
        function script:Invoke-FakeDhcpNative { $global:LASTEXITCODE = 0 }
        # ParameterFilter limita a substituição de Get-Command à busca por ipconfig.exe.
        Mock Get-Command { [pscustomobject]@{ Source='Invoke-FakeDhcpNative' } } -ParameterFilter { $Name -eq 'ipconfig.exe' }
        # Falha antes de qualquer renovação se o mock não estiver ativo.
        (Get-Command ipconfig.exe -CommandType Application -ErrorAction Stop).Source | Should -Be 'Invoke-FakeDhcpNative'
        Mock Read-Host { 'S' }
        # Fornece um IPv4 fictício e uma rota convencional para o cenário padrão.
        Mock Get-NetIPConfiguration { [pscustomobject]@{ IPv4Address=[pscustomobject]@{ IPAddress='192.0.2.10' } } }
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='192.0.2.1' } }
        Mock Test-DiagnosticIcmp { $true }
        $adaptador = [pscustomobject]@{ InterfaceAlias='Adaptador de teste'; InterfaceIndex=10 }
    }
    AfterEach {
        # Remove a função auxiliar após cada teste para evitar reutilização involuntária.
        Remove-Item Function:Invoke-FakeDhcpNative -ErrorAction SilentlyContinue
    }
    It 'Não recomenda renovação sem adaptador elegível' {
        (Invoke-DhcpCorrection -adaptador @()).Estado | Should -Be 'Não recomendada'
    }
    It 'Cancela renovação sem autorização' {
        Mock Read-Host { 'N' }
        (Invoke-DhcpCorrection -adaptador $adaptador).Estado | Should -Be 'Cancelada pelo usuário'
        # A única chamada esperada é a verificação preventiva feita no BeforeEach.
        # Uma chamada adicional indicaria que a função tentou localizar ipconfig após o cancelamento.
        Should -Invoke Get-Command -ParameterFilter { $Name -eq 'ipconfig.exe' } -Times 1 -Exactly -Scope It
    }
    It 'Retesta rota convencional após renovação simulada' {
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste.EstadoRota | Should -Be 'Convencional'
        $r.Reteste.ICMP | Should -Be $true
        # Confirma que o reteste consulta especificamente a interface renovada (índice 10).
        Should -Invoke Get-PreferredDefaultRoute -ParameterFilter { $InterfaceIndex -eq 10 } -Times 1 -Exactly -Scope It
    }
    It 'Não testa gateway em rota on-link após renovação' {
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='0.0.0.0' } }
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste.EstadoRota | Should -Be 'On-link'
        $r.Reteste.ICMP | Should -BeNullOrEmpty
        # Rotas on-link não possuem gateway convencional a ser testado.
        Should -Invoke Test-DiagnosticIcmp -Times 0 -Exactly -Scope It
    }
    It 'Identifica ausência de rota após renovação' {
        Mock Get-PreferredDefaultRoute { $null }
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste.EstadoRota | Should -Be 'Ausente'
        $r.Reteste.Gateway | Should -Be $false
    }
    It 'Interrompe reteste quando a renovação retorna código não zero' {
        # Simula falha do comando nativo por código de saída, sem lançar exceção.
        function script:Invoke-FakeDhcpNative { $global:LASTEXITCODE = 1 }
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Falha na execução'
        $r.Reteste | Should -BeNullOrEmpty
        # A falha de renovação deve interromper o fluxo antes da consulta de reteste.
        Should -Invoke Get-NetIPConfiguration -Times 0 -Exactly -Scope It
    }
}

# -------------- Orquestração do diagnóstico --------------

# Simula as dependências para executar a orquestração sem alterar a rede
# nem gravar relatórios. Valida o encaminhamento dos resultados e o bloqueio
# de correções em cenários saudáveis, sem correções ou indeterminados.
Describe 'Invoke-NetworkDiagnostics' {
    BeforeEach {
        # Estado inicial saudável e sem privilégios administrativos, simulado em cada teste.
        Mock Test-Administrator { $false }
        Mock Test-DiagnosticTcp { [pscustomobject]@{ TcpTestSucceeded=$true } }
        Mock Test-DiagnosticIcmp { $true }
        Mock Test-DnsResolution { $true }
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='192.0.2.1'; InterfaceIndex=10; InterfaceAlias='Teste'; RouteMetric=10; InterfaceMetric=10 } }
        # Os retornos tornam as correções elegíveis quando o cenário introduzir falhas.
        Mock Invoke-DnsTroubleshooting { @{ '8.8.8.8'=$true; '1.1.1.1'=$true } }
        Mock Invoke-GatewayTroubleshooting { [pscustomobject]@{ InterfaceAlias='Teste'; InterfaceIndex=10 } }
        Mock Invoke-ExternalTroubleshooting {}
        Mock Invoke-TcpTroubleshooting {}
        Mock Invoke-DnsCorrection { @{ Estado='Executada com sucesso'; Reteste=$true } }
        Mock Invoke-DhcpCorrection { @{ Estado='Executada com sucesso'; Reteste=$null } }
        Mock Read-Host { 'S' }
        # Impede a gravação real; as verificações inspecionam os argumentos da exportação.
        Mock Export-NetworkReport {}
    }
    It 'Exporta diagnóstico saudável sem acionar correções' {
        Invoke-NetworkDiagnostics
        # Confere uma única exportação com rota convencional, TCP positivo e correções não acionadas.
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $estadoRota -eq 'Convencional' -and $resultados.TCP -eq $true -and $correcoes.DNS.Estado -eq 'Não acionada' -and $correcoes.DHCP.Estado -eq 'Não acionada' }
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
    }
    It 'Bloqueia ambas as correções no modo sem correções' {
        Mock Test-DnsResolution { $false }
        Mock Get-PreferredDefaultRoute { $null }
        # DNS e rota falham, mas o modo selecionado deve impedir ambas as correções.
        Invoke-NetworkDiagnostics -SemCorrecoes
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
        # O relatório simulado deve registrar que o modo bloqueou as duas correções.
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $correcoes.DNS.Estado -eq 'Desabilitada pelo modo de diagnóstico' -and $correcoes.DHCP.Estado -eq 'Desabilitada pelo modo de diagnóstico' }
    }
    It 'Preserva estados indeterminados e não aciona correções' {
        # Introduz uma exceção na consulta de rota e resultados nulos nos demais testes.
        Mock Get-PreferredDefaultRoute { throw 'Erro de rota simulado' }
        Mock Test-DiagnosticTcp { [pscustomobject]@{ TcpTestSucceeded=$null } }
        Mock Test-DiagnosticIcmp { $null }
        Mock Test-DnsResolution { $null }
        Invoke-NetworkDiagnostics
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
        # Valida a preservação dos estados nulos, das correções não acionadas e do registro de erro.
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $estadoRota -eq 'Indeterminada' -and $null -eq $resultados.TCP -and $null -eq $resultados.ICMP -and $null -eq $resultados.DNS -and $correcoes.DNS.Estado -eq 'Não acionada: teste indeterminado' -and $correcoes.DHCP.Estado -eq 'Não acionada: teste indeterminado' -and $errosDiagnostico.Count -gt 0 }
    }
}
