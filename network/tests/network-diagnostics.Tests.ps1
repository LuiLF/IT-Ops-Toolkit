BeforeAll {
    . "$PSScriptRoot\..\network-diagnostics.ps1"
}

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

Describe "Test-DnsResolution" {
    It "Deve identificar uma resolução DNS bem-sucedida" {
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
            Write-Error "Falha simulada na consulta DNS" -ErrorAction Stop
        }

        Test-DnsResolution -destino "google.com" |
            Should -BeNullOrEmpty
    }
}
Describe 'Get-PreferredDefaultRoute' {
    BeforeEach {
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
        (Get-PreferredDefaultRoute -InterfaceIndex 10).InterfaceIndex | Should -Be 10
    }
    It 'Retorna vazio quando não existe rota na interface' {
        Get-PreferredDefaultRoute -InterfaceIndex 99 | Should -BeNullOrEmpty
    }
}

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

Describe 'Invoke-DnsCorrection' {
    BeforeEach {
        Mock Read-Host { 'S' }
        Mock Clear-DnsClientCache {}
        Mock Test-DnsResolution { $true }
    }
    It 'Não limpa o cache sem autorização' {
        Mock Read-Host { 'N' }
        (Invoke-DnsCorrection -destino 'example.com').Estado | Should -Be 'Cancelada pelo usuário'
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
        Should -Invoke Test-DnsResolution -Times 0 -Exactly -Scope It
    }
}

Describe 'Invoke-DhcpCorrection' {
    BeforeEach {
        # Nunca encaminhar a chamada ao ipconfig real. A função substituta recebe os argumentos posicionais e simula o código de saída.
        function script:Invoke-FakeDhcpNative { $global:LASTEXITCODE = 0 }
        Mock Get-Command { [pscustomobject]@{ Source='Invoke-FakeDhcpNative' } } -ParameterFilter { $Name -eq 'ipconfig.exe' }
        # Falha antes de qualquer renovação se o mock não estiver ativo.
        (Get-Command ipconfig.exe -CommandType Application -ErrorAction Stop).Source | Should -Be 'Invoke-FakeDhcpNative'
        Mock Read-Host { 'S' }
        Mock Get-NetIPConfiguration { [pscustomobject]@{ IPv4Address=[pscustomobject]@{ IPAddress='192.0.2.10' } } }
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='192.0.2.1' } }
        Mock Test-DiagnosticIcmp { $true }
        $adaptador = [pscustomobject]@{ InterfaceAlias='Adaptador de teste'; InterfaceIndex=10 }
    }
    AfterEach {
        Remove-Item Function:Invoke-FakeDhcpNative -ErrorAction SilentlyContinue
    }
    It 'Não recomenda renovação sem adaptador elegível' {
        (Invoke-DhcpCorrection -adaptador @()).Estado | Should -Be 'Não recomendada'
    }
    It 'Cancela renovação sem autorização' {
        Mock Read-Host { 'N' }
        (Invoke-DhcpCorrection -adaptador $adaptador).Estado | Should -Be 'Cancelada pelo usuário'
        Should -Invoke Get-Command -ParameterFilter { $Name -eq 'ipconfig.exe' } -Times 1 -Exactly -Scope It
    }
    It 'Retesta rota convencional após renovação simulada' {
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste.EstadoRota | Should -Be 'Convencional'
        $r.Reteste.ICMP | Should -Be $true
        Should -Invoke Get-PreferredDefaultRoute -ParameterFilter { $InterfaceIndex -eq 10 } -Times 1 -Exactly -Scope It
    }
    It 'Não testa gateway em rota on-link após renovação' {
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='0.0.0.0' } }
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Executada com sucesso'
        $r.Reteste.EstadoRota | Should -Be 'On-link'
        $r.Reteste.ICMP | Should -BeNullOrEmpty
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
        function script:Invoke-FakeDhcpNative { $global:LASTEXITCODE = 1 }
        $r = Invoke-DhcpCorrection -adaptador $adaptador
        $r.Estado | Should -Be 'Falha na execução'
        $r.Reteste | Should -BeNullOrEmpty
        Should -Invoke Get-NetIPConfiguration -Times 0 -Exactly -Scope It
    }
}

Describe 'Invoke-NetworkDiagnostics' {
    BeforeEach {
        Mock Test-Administrator { $false }
        Mock Test-DiagnosticTcp { [pscustomobject]@{ TcpTestSucceeded=$true } }
        Mock Test-DiagnosticIcmp { $true }
        Mock Test-DnsResolution { $true }
        Mock Get-PreferredDefaultRoute { [pscustomobject]@{ NextHop='192.0.2.1'; InterfaceIndex=10; InterfaceAlias='Teste'; RouteMetric=10; InterfaceMetric=10 } }
        Mock Invoke-DnsTroubleshooting { @{ '8.8.8.8'=$true; '1.1.1.1'=$true } }
        Mock Invoke-GatewayTroubleshooting { [pscustomobject]@{ InterfaceAlias='Teste'; InterfaceIndex=10 } }
        Mock Invoke-ExternalTroubleshooting {}
        Mock Invoke-TcpTroubleshooting {}
        Mock Invoke-DnsCorrection { @{ Estado='Executada com sucesso'; Reteste=$true } }
        Mock Invoke-DhcpCorrection { @{ Estado='Executada com sucesso'; Reteste=$null } }
        Mock Read-Host { 'S' }
        Mock Export-NetworkReport {}
    }
    It 'Exporta diagnóstico saudável sem acionar correções' {
        Invoke-NetworkDiagnostics
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $estadoRota -eq 'Convencional' -and $resultados.TCP -eq $true -and $correcoes.DNS.Estado -eq 'Não acionada' -and $correcoes.DHCP.Estado -eq 'Não acionada' }
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
    }
    It 'Bloqueia ambas as correções no modo sem correções' {
        Mock Test-DnsResolution { $false }
        Mock Get-PreferredDefaultRoute { $null }
        Invoke-NetworkDiagnostics -SemCorrecoes
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $correcoes.DNS.Estado -eq 'Desabilitada pelo modo de diagnóstico' -and $correcoes.DHCP.Estado -eq 'Desabilitada pelo modo de diagnóstico' }
    }
    It 'Preserva estados indeterminados e não aciona correções' {
        Mock Get-PreferredDefaultRoute { throw 'Erro de rota simulado' }
        Mock Test-DiagnosticTcp { [pscustomobject]@{ TcpTestSucceeded=$null } }
        Mock Test-DiagnosticIcmp { $null }
        Mock Test-DnsResolution { $null }
        Invoke-NetworkDiagnostics
        Should -Invoke Invoke-DnsCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Invoke-DhcpCorrection -Times 0 -Exactly -Scope It
        Should -Invoke Export-NetworkReport -Times 1 -Exactly -Scope It -ParameterFilter { $estadoRota -eq 'Indeterminada' -and $null -eq $resultados.TCP -and $null -eq $resultados.ICMP -and $null -eq $resultados.DNS -and $correcoes.DNS.Estado -eq 'Não acionada: teste indeterminado' -and $correcoes.DHCP.Estado -eq 'Não acionada: teste indeterminado' -and $errosDiagnostico.Count -gt 0 }
    }
}
