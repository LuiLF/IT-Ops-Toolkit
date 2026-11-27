# IT-Ops-Toolkit | Network Troubleshooter v0.5
# Windows PowerShell 5.1

# Funções de apresentação

function Write-Section {
    param ([string]$titulo)

    Write-Host ""
    Write-Host ("-" * 56) -ForegroundColor Cyan
    Write-Host $titulo -ForegroundColor Cyan
    Write-Host ("-" * 56) -ForegroundColor Cyan
}

# Interpretação dos resultados

function Get-NetworkDiagnosis {
    param ($gateway, $gatewayTest, $externa, $dnsTest, $resultado)

    Write-Section "INTERPRETAÇÃO DOS RESULTADOS"

    if ($gatewayTest -and $externa -and $dnsTest -and $resultado.TcpTestSucceeded) {
        Write-Host "Nenhuma falha identificada nos testes realizados." -ForegroundColor Green
    }
    else {
        # Diagnóstico do gateway

        if (-not $gateway) {
            Write-Host "[Gateway] Possível problema de configuração ou ausência de rota padrão IPv4." -ForegroundColor Yellow
        }
        elseif (-not $gatewayTest) {
            if ($externa -or $resultado.TcpTestSucceeded) {
                Write-Host "[Gateway] Possível bloqueio de ICMP no gateway." -ForegroundColor Yellow
            }
            else {
                Write-Host "[Gateway] Possível problema de comunicação local." -ForegroundColor Yellow
            }
        }

        # Diagnóstico da conectividade externa

        if ($resultado.TcpTestSucceeded) {
            Write-Host "[TCP] Conectividade com o destino confirmada." -ForegroundColor Green

            if (-not $externa) {
                Write-Host "[ICMP] Possível bloqueio de ICMP ou indisponibilidade do destino de teste." -ForegroundColor Yellow
            }

            if (-not $dnsTest) {
                Write-Host "[DNS] Possível falha pontual ou inconsistência na resolução DNS." -ForegroundColor Yellow
            }
        }
        else {
            if ($externa) {
                Write-Host "[Rede] Existe conectividade externa via IP." -ForegroundColor Green

                if (-not $dnsTest) {
                    Write-Host "[DNS] Possível problema de resolução DNS." -ForegroundColor Yellow
                }
                else {
                    Write-Host "[TCP] Possível bloqueio de porta ou indisponibilidade do destino." -ForegroundColor Yellow
                }
            }
            else {
                if ($dnsTest) {
                    Write-Host "[Rede] Resolução DNS funcional, mas conectividade externa limitada nos testes realizados." -ForegroundColor Yellow
                }
                else {
                    if ($gateway -and $gatewayTest) {
                        Write-Host "[Rede] Possível problema de conectividade externa ou roteamento." -ForegroundColor Yellow
                    }
                    else {
                        Write-Host "[Rede] Possível problema de conectividade local ou roteamento." -ForegroundColor Yellow
                    }
                }
            }
        }
    }
}

# Troubleshooting DNS

function Invoke-DnsTroubleshooting {
    param ($destino)

    Write-Section "TROUBLESHOOTING DNS"

    Write-Host "`n[Servidores DNS configurados]"
    Get-DnsClientServerAddress -AddressFamily IPv4 |
    Format-Table | Out-Host

    $servidores = @("8.8.8.8", "1.1.1.1")
    $resultadosDns = @{}

    foreach ($servidor in $servidores) {
        try {
            Resolve-DnsName -Name $destino -Type A -Server $servidor -ErrorAction Stop | Out-Null
            Write-Host "[DNS $servidor] Resolução bem-sucedida" -ForegroundColor Green
            $resultadosDns[$servidor] = $true
        }
        catch {
            Write-Host "[DNS $servidor] Falha na resolução" -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            $resultadosDns[$servidor] = $false
        }
    }

    if ($resultadosDns["8.8.8.8"] -and $resultadosDns["1.1.1.1"]) {
        Write-Host "[DNS] Possível problema no DNS padrão." -ForegroundColor Yellow
        Write-Host "[Recomendação] Verifique os servidores DNS configurados e o cache DNS." -ForegroundColor Gray
    }
    elseif ($resultadosDns["8.8.8.8"]) {
        Write-Host "[DNS] Apenas o Google DNS conseguiu resolver." -ForegroundColor Yellow
        Write-Host "[Recomendação] Investigue a comunicação com os demais servidores DNS e possíveis restrições de rede." -ForegroundColor Gray
    }
    elseif ($resultadosDns["1.1.1.1"]) {
        Write-Host "[DNS] Apenas o Cloudflare DNS conseguiu resolver." -ForegroundColor Yellow
        Write-Host "[Recomendação] Investigue a comunicação com os demais servidores DNS e possíveis restrições de rede." -ForegroundColor Gray
    }
    else {
        Write-Host "[DNS] Possível problema mais amplo de resolução DNS." -ForegroundColor Yellow
        Write-Host "[Recomendação] Teste outro domínio e verifique a conectividade e possíveis bloqueios de consultas DNS." -ForegroundColor Gray
    }

    Write-Host "[Recomendação] Consulte as políticas de rede antes de alterar servidores DNS." -ForegroundColor Gray
    return $resultadosDns
}

# Troubleshooting Gateway

function Invoke-GatewayTroubleshooting {
    param ($gateway)

    $interfacesAfetadas = @()

    Write-Section "TROUBLESHOOTING GATEWAY"

    if (-not $gateway) {
        Write-Host "`n[Interfaces de rede]"
        Get-NetIPInterface -AddressFamily IPv4 |
        Format-Table | Out-Host

        Write-Host "`n[Endereçamento IPv4]"
        Get-NetIPAddress -AddressFamily IPv4 |
        Format-Table | Out-Host

        Write-Host "`n[Rota padrão]"
        Get-NetRoute -AddressFamily IPv4 |
        Where-Object DestinationPrefix -eq "0.0.0.0/0" |
        Format-Table | Out-Host

        $apipa = Get-NetIPAddress -AddressFamily IPv4 |
        Where-Object IPAddress -like "169.254.*"

        if ($apipa) {
            Write-Host "[APIPA] Possível falha na obtenção de endereço via DHCP." -ForegroundColor Yellow
            Write-Host "[Recomendação] Verifique a conexão física, a configuração do adaptador e a disponibilidade do DHCP." -ForegroundColor Gray

            foreach ($endereco in $apipa) {
                $interfaceDhcp = Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $endereco.InterfaceIndex -ErrorAction SilentlyContinue

                if ($interfaceDhcp.Dhcp -eq "Enabled" -and $interfaceDhcp.ConnectionState -eq "Connected" -and $interfaceDhcp.InterfaceIndex -notin $interfacesAfetadas.InterfaceIndex) {
                    $interfacesAfetadas += $interfaceDhcp
                }
            }
        }
        else {
            Write-Host "[APIPA] Nenhum endereço APIPA identificado." -ForegroundColor Green
            Write-Host "[Recomendação] Verifique a configuração IPv4 e a existência de uma rota padrão." -ForegroundColor Gray
        }
        
    }
    else {
        Write-Host "`n[Tabela ARP]"

        $neighbor = Get-NetNeighbor -IPAddress $gateway -ErrorAction SilentlyContinue

        $neighbor | Format-Table | Out-Host

        if (-not $neighbor) {
            Write-Host "[ARP] Nenhum registro encontrado para o gateway." -ForegroundColor Yellow
            Write-Host "[Recomendação] Verifique a comunicação local e repita o teste com o gateway." -ForegroundColor Gray
        }
        elseif ($neighbor.State -eq "Reachable") {
            Write-Host "[ARP] Evidência recente de comunicação com o gateway." -ForegroundColor Green
            Write-Host "[Recomendação] Investigue um possível bloqueio de ICMP." -ForegroundColor Gray
        }
        elseif ($neighbor.State -in @("Unreachable", "Incomplete")) {
            Write-Host "[ARP] Possível falha de comunicação local." -ForegroundColor Red
            Write-Host "[Recomendação] Verifique o adaptador, os cabos e a conexão com o roteador." -ForegroundColor Gray
        }
        else {
            Write-Host "[ARP] Estado do vizinho: $($neighbor.State)" -ForegroundColor Yellow
            Write-Host "[Recomendação] Verifique novamente a comunicação com o gateway." -ForegroundColor Gray
        }
    }
    return $interfacesAfetadas
}

# Troubleshooting externo

function Invoke-ExternalTroubleshooting {
    param ($ipExterno)

    Write-Section "TROUBLESHOOTING EXTERNO"

    Write-Host "`n[Rastreamento de rota]"
    tracert -d -h 15 -w 1000 $ipExterno | Out-Host

    Write-Host "[Recomendação] Analise os saltos e verifique possíveis problemas de roteamento." -ForegroundColor Gray
    Write-Host "[Recomendação] A ausência de resposta em um salto não indica necessariamente uma falha." -ForegroundColor Gray
}

# Troubleshooting TCP

function Invoke-TcpTroubleshooting {
    param ($porta)

    Write-Section "TROUBLESHOOTING TCP"

    $alternativo = Test-NetConnection -ComputerName cloudflare.com -Port $porta

    if ($alternativo.TcpTestSucceeded) {
        Write-Host "[TCP] Conexão com destino alternativo estabelecida." -ForegroundColor Green
        Write-Host "[Recomendação] Investigue possíveis restrições ou indisponibilidade do destino original." -ForegroundColor Gray
    }
    else {
        Write-Host "[TCP] Conexão com destino alternativo também falhou." -ForegroundColor Red
        Write-Host "[Recomendação] Verifique regras de firewall, conectividade e possíveis restrições de rede." -ForegroundColor Gray
    }
}

# Correção DNS

function Invoke-DnsCorrection {
    param ($destino)

    Write-Section "CORREÇÃO DNS"

    Write-Host "A limpeza remove os registros DNS armazenados localmente." -ForegroundColor Yellow
    $resposta = Read-Host "Deseja limpar o cache DNS? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        Write-Host "[DNS] Limpando cache DNS..." -ForegroundColor Yellow

        try {
            Clear-DnsClientCache -ErrorAction Stop | Out-Null
            Write-Host "[DNS] Cache limpo com sucesso." -ForegroundColor Green
        }
        catch {
            Write-Host "[DNS] Falha na limpeza do cache." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            return @{
                Estado  = "Falha na execução"
                Reteste = $null
            }
        }

        Write-Section "RETESTE DNS"

        try {
            Resolve-DnsName -Name $destino -Type A -ErrorAction Stop | Out-Null
            Write-Host "[DNS] Resolução DNS bem-sucedida após a limpeza." -ForegroundColor Green
            $reteste = $true
        }
        catch {
            Write-Host "[DNS] Falha na resolução DNS." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            $reteste = $false
        }
        return @{
            Estado  = "Executada com sucesso"
            Reteste = $reteste
        }
    }
    else {
        Write-Host "[DNS] Limpeza cancelada." -ForegroundColor Yellow
        return @{
            Estado  = "Cancelada pelo usuário"
            Reteste = $null
        }
    }
}

# Verificação de privilégios (reservada para futuras correções)

function Test-Administrator {
    $identidade = [Security.Principal.WindowsIdentity]::GetCurrent()
    $usuario = [Security.Principal.WindowsPrincipal]::new($identidade)

    return $usuario.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Correção DHCP

function Invoke-DhcpCorrection {
    param ($adaptador)

    Write-Section "CORREÇÃO DHCP"

    $adaptador = @($adaptador | Where-Object { $null -ne $_ })

    if ($adaptador.Count -eq 0) {
        Write-Host "Nenhum adaptador elegível foi encontrado."
        return @{ Estado = "Não recomendada"; Reteste = $null }
    }
    elseif ($adaptador.Count -eq 1) {
        Write-Host "Adaptador encontrado: $($adaptador.InterfaceAlias)"
        $selecionado = $adaptador[0]
    }
    else {
        Write-Host "Múltiplos adaptadores elegíveis encontrados."
        $adaptador | Format-Table | Out-Host

        for ($i = 0; $i -lt $adaptador.Count; $i++) {
            Write-Host "[$i] $($adaptador[$i].InterfaceAlias)"
        }
        $indice = Read-Host "Escolha um adaptador (0 a $($adaptador.Count - 1))"
        $numero = 0
        $valido = [int]::TryParse($indice, [ref]$numero)

        if ($numero -lt $adaptador.Count -and $numero -gt -1 -and $valido) {
            $selecionado = $adaptador[$numero]
        }
        else {
            Write-Host "Seleção inválida." -ForegroundColor Red
            return @{ Estado = "Seleção inválida"; Reteste = $null }
        }
    }
    Write-Host "`nAdaptador selecionado: $($selecionado.InterfaceAlias)"

    Write-Host "A conexão poderá ser temporariamente interrompida." -ForegroundColor Yellow

    $resposta = Read-Host "Deseja renovar o DHCP de $($selecionado.InterfaceAlias)? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        if ($selecionado.InterfaceAlias -match '[*?]') {
            Write-Host "[DHCP] Nome de adaptador incompatível com renovação direcionada." -ForegroundColor Red
            return @{ Estado = "Não executada: adaptador incompatível"; Reteste = $null }
        }

        ipconfig /renew "$($selecionado.InterfaceAlias)" | Out-Host

        if ($LASTEXITCODE -eq 0) {
            Write-Host "[DHCP] Renovação bem-sucedida." -ForegroundColor Green
        }
        else {
            Write-Host "[DHCP] Falha na renovação. Código de saída: $LASTEXITCODE" -ForegroundColor Red
            return @{ Estado = "Falha na execução"; Reteste = $null }
        }
    }
    else {
        Write-Host "[DHCP] Renovação cancelada." -ForegroundColor Yellow
        return @{ Estado = "Cancelada pelo usuário"; Reteste = $null }
    }

    try {
        $novaConfig = Get-NetIPConfiguration -InterfaceIndex $selecionado.InterfaceIndex -ErrorAction Stop
    }
    catch {
        Write-Host "[DHCP] Não foi possível consultar a interface após a renovação." -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Yellow
        return @{ Estado = "Executada com sucesso"; Reteste = $null }
    }
    $novoIp = $novaConfig.IPv4Address.IPAddress
    $novoGateway = $novaConfig.IPv4DefaultGateway.NextHop

    $reteste = @{
        IPv4    = [bool]$novoIp
        APIPA   = $null
        Gateway = $null
        ICMP    = $null
    }

    Write-Section "RETESTE DHCP"

    if (-not $novoIp) {
        Write-Host "[IPv4] Nenhum endereço IPv4 encontrado." -ForegroundColor Red
        return @{ Estado = "Executada com sucesso"; Reteste = $reteste }
    }

    Write-Host "[IPv4] Endereço atual: $novoIp"

    $reteste.APIPA = [bool](@($novoIp) -like "169.254.*")

    if ($reteste.APIPA) {
        Write-Host "[APIPA] Possível falha na obtenção de endereço via DHCP." -ForegroundColor Yellow
        return @{ Estado = "Executada com sucesso"; Reteste = $reteste }
    }
    else {
        Write-Host "[APIPA] Nenhum endereço APIPA identificado." -ForegroundColor Green
    }

    $reteste.Gateway = [bool]$novoGateway

    if ($novoGateway) {
        Write-Host "[Gateway] Configurado." -ForegroundColor Green

        $novoGatewayTest = Test-Connection -ComputerName $novoGateway -Count 2 -Quiet

        $reteste.ICMP = $novoGatewayTest

        if ($novoGatewayTest) {
            Write-Host "[Gateway] Respondeu ao ICMP." -ForegroundColor Green
        }
        else {
            Write-Host "[Gateway] Não respondeu ao ICMP." -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "[Gateway] Não configurado." -ForegroundColor Yellow
    }

    return @{ Estado = "Executada com sucesso"; Reteste = $reteste }
}

function Export-NetworkReport {
    param ($resultados, $correcoes)

    try {
        $raizProjeto = Split-Path -Parent $PSScriptRoot
        $pastaRelatorios = Join-Path -Path $raizProjeto -ChildPath "reports"

        # Preparação do diretório

        if (-not (Test-Path -LiteralPath $pastaRelatorios -PathType Container)) {
            New-Item -Path $pastaRelatorios -ItemType Directory -ErrorAction Stop | Out-Null
        }

        # Nome e caminho do relatório

        $data = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
        $nomeArquivo = "network-diagnostics_$data.txt"
        $caminho = Join-Path -Path $pastaRelatorios -ChildPath $nomeArquivo

        # Proteção contra nomes duplicados

        $contador = 1

        while (Test-Path -LiteralPath $caminho) {
            $nomeArquivo = "network-diagnostics_${data}_$contador.txt"
            $caminho = Join-Path -Path $pastaRelatorios -ChildPath $nomeArquivo
            $contador++
        }

        # Cabeçalho do relatório

        $conteudo = @(
            "IT-Ops-Toolkit | Network Troubleshooter v0.5"
            "Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
            ""
            "===== TESTES INICIAIS ====="
        )

        # Resultados dos testes iniciais

        foreach ($teste in $resultados.Keys) {
            $valor = $resultados[$teste]

            if ($null -eq $valor) {
                $conteudo += "[$teste] Não realizado"
            }
            elseif ($valor) {
                $conteudo += "[$teste] Sucesso"
            }
            else {
                $conteudo += "[$teste] Falha no teste"
            }
        }

        # Estados das correções

        $conteudo += ""
        $conteudo += "===== CORREÇÕES ====="

        foreach ($correcao in $correcoes.Keys) {
            $estado = $correcoes[$correcao].Estado
            $conteudo += "[$correcao] $estado"
        }

        # Reteste DNS

        if ($null -ne $correcoes.DNS.Reteste) {
            $conteudo += ""
            $conteudo += "===== RETESTE DNS ====="

            if ($correcoes.DNS.Reteste) {
                $conteudo += "Resolução bem-sucedida."
            }
            else {
                $conteudo += "Falha na resolução."
            }
        }

        # Reteste DHCP

        if ($null -ne $correcoes.DHCP.Reteste) {
            $conteudo += ""
            $conteudo += "===== RETESTE DHCP ====="

            $reteste = $correcoes.DHCP.Reteste

            foreach ($teste in @("IPv4", "APIPA", "Gateway", "ICMP")) {
                $valor = $reteste[$teste]

                if ($null -eq $valor) {
                    $conteudo += "[$teste] Não realizado"
                }
                elseif ($valor) {
                    $conteudo += "[$teste] Sim"
                }
                else {
                    $conteudo += "[$teste] Não"
                }
            }
        }

        # Conclusão

        $conteudo += ""
        $conteudo += "===== CONCLUSÃO ====="

        if ($resultados.Values -notcontains $false -and
            $resultados.Values -notcontains $null) {

            $conteudo += "Nenhuma falha identificada nos testes iniciais."
        }
        else {
            $conteudo += "Foram identificadas falhas ou limitações nos testes iniciais."
            $conteudo += "Consulte os resultados e retestes apresentados."
        }

        # Gravação do relatório

        New-Item -Path $caminho -ItemType File -ErrorAction Stop | Out-Null

        Set-Content -LiteralPath $caminho -Value $conteudo -Encoding UTF8 -ErrorAction Stop

        Write-Host "[Relatório] Salvo com sucesso." -ForegroundColor Green
        Write-Host "Arquivo: $caminho"
    }
    catch {
        Write-Host "[Relatório] Falha ao gerar o relatório." -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Yellow
    }
}

# Fluxo principal de diagnóstico

function Invoke-NetworkDiagnostics {
    param ([switch]$SemCorrecoes)


    $destino = "google.com"
    $porta = 443
    $ipExterno = "1.1.1.1"

    Write-Section "DIAGNÓSTICO DE REDE"

    if ($SemCorrecoes) {
        Write-Host "Modo: sem correções" -ForegroundColor Cyan
    }
    else {
        Write-Host "Modo: completo (correções mediante autorização)" -ForegroundColor Cyan
    }

    Write-Host "Destino TCP: ${destino}:$porta | ICMP externo: $ipExterno"
    Write-Section "TESTES INICIAIS"
    Write-Host "Executando testes de conectividade..."
    Write-Host ""

    $resultado = Test-NetConnection -ComputerName $destino -Port $porta
    $config = Get-NetIPConfiguration
    $gateway = $config.IPv4DefaultGateway.NextHop
    $gatewayTest = $null
    $externa = Test-Connection -ComputerName $ipExterno -Count 2 -Quiet

    # Testes iniciais

    if ($resultado.TcpTestSucceeded) {
        Write-Host "[TCP] Conexão estabelecida." -ForegroundColor Green
    }
    else {
        Write-Host "[TCP] Conexão não estabelecida." -ForegroundColor Red
    }

    if ($gateway) {
        Write-Host "[Gateway] Configurado." -ForegroundColor Green
        $gatewayTest = Test-Connection $gateway -Count 2 -Quiet

        if ($gatewayTest) {
            Write-Host "[Gateway] Respondeu ao ICMP." -ForegroundColor Green
        }
        else {
            Write-Host "[Gateway] Não respondeu ao ICMP." -ForegroundColor Red
        }
    }
    else {
        Write-Host "[Gateway] Não configurado." -ForegroundColor Red
    }

    if ($externa) {
        Write-Host "[ICMP externo] Respondeu ao ICMP." -ForegroundColor Green
    }
    else {
        Write-Host "[ICMP externo] Não respondeu ao ICMP." -ForegroundColor Red
    }

    try {
        Resolve-DnsName -Name $destino -Type A -ErrorAction Stop | Out-Null
        Write-Host "[DNS] Resolução bem-sucedida." -ForegroundColor Green
        $dnsTest = $true
    }
    catch {
        Write-Host "[DNS] Falha na resolução." -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Yellow
        $dnsTest = $false
    }

    $resultados = [ordered]@{
        TCP     = $resultado.TcpTestSucceeded
        Gateway = $gatewayTest
        ICMP    = $externa
        DNS     = $dnsTest
    }
    $correcoes = [ordered]@{
        DNS  = @{
            Estado  = "Não acionada"
            Reteste = $null
        }
        DHCP = @{
            Estado  = "Não acionada"
            Reteste = $null
        }
    }

    # Execução do diagnóstico

    Get-NetworkDiagnosis -gateway $gateway -gatewayTest $gatewayTest -externa $externa -dnsTest $dnsTest -resultado $resultado

    # Acionamento do troubleshooting

    if ($gatewayTest -and -not $externa -and -not $resultado.TcpTestSucceeded) {
        Invoke-ExternalTroubleshooting -ipExterno $ipExterno
    }

    if (-not $resultado.TcpTestSucceeded -and $dnsTest) {
        Invoke-TcpTroubleshooting -porta $porta
    }

    if (-not $dnsTest) {
        $dnsAlternativo = Invoke-DnsTroubleshooting -destino $destino

        if ($dnsAlternativo["8.8.8.8"] -or $dnsAlternativo["1.1.1.1"]) {
            if (-not $SemCorrecoes) {
                $correcoes.DNS = Invoke-DnsCorrection -destino $destino
            }
            else {
                Write-Host "[DNS] Correção desabilitada pelo modo de diagnóstico." -ForegroundColor Yellow
                $correcoes.DNS.Estado = "Desabilitada pelo modo de diagnóstico"
            }
        }
        else {
            Write-Host "[DNS] Correção automática não recomendada neste cenário." -ForegroundColor Yellow
            $correcoes.DNS.Estado = "Não recomendada"
        }
    }

    if (-not $gateway -or -not $gatewayTest) {
        $interfacesAfetadas = @(Invoke-GatewayTroubleshooting -gateway $gateway)

        if ($interfacesAfetadas.Count -gt 0) {
            if (-not $SemCorrecoes) {
                $correcoes.DHCP = Invoke-DhcpCorrection -adaptador $interfacesAfetadas
            }
            else {
                Write-Host "[DHCP] Correção desabilitada pelo modo de diagnóstico." -ForegroundColor Yellow
                $correcoes.DHCP.Estado = "Desabilitada pelo modo de diagnóstico"
            }
        }
        else {
            Write-Host "[DHCP] Correção automática não recomendada neste cenário." -ForegroundColor Yellow
            $correcoes.DHCP.Estado = "Não recomendada"
        }
    }
    Show-NetworkSummary -resultados $resultados -correcoes $correcoes

    $resposta = Read-Host "`nDeseja salvar o relatório? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        Export-NetworkReport -resultados $resultados -correcoes $correcoes
    }
    else {
        Write-Host "[Relatório] Exportação cancelada." -ForegroundColor Gray
    }
}

function Show-NetworkSummary {
    param ($resultados, $correcoes)

    Write-Section "RESUMO FINAL DO DIAGNÓSTICO"

    Write-Host "`n[Testes iniciais]"

    foreach ($teste in $resultados.Keys) {
        $valor = $resultados[$teste]

        if ($null -eq $valor) {
            Write-Host "[$teste] Não realizado" -ForegroundColor Yellow
        }
        elseif ($valor) {
            Write-Host "[$teste] Sucesso" -ForegroundColor Green
        }
        else {
            Write-Host "[$teste] Falha no teste" -ForegroundColor Red
        }
    }
    Write-Host "`n[Correções]"

    foreach ($correcao in $correcoes.Keys) {
        $estado = $correcoes[$correcao].Estado

        switch ($estado) {
            "Executada com sucesso" {
                $cor = "Green"
            }
            "Falha na execução" {
                $cor = "Red"
            }
            "Não acionada" {
                $cor = "Gray"
            }
            default {
                $cor = "Yellow"
            }
        }

        Write-Host "[$correcao] $estado" -ForegroundColor $cor
    }
    if ($null -ne $correcoes.DNS.Reteste) {
        Write-Host "`n[Reteste DNS]"

        if ($correcoes.DNS.Reteste) {
            Write-Host "Resolução bem-sucedida." -ForegroundColor Green
        }
        else {
            Write-Host "Falha na resolução." -ForegroundColor Red
        }
    }

    if ($null -ne $correcoes.DHCP.Reteste) {
        Write-Host "`n[Reteste DHCP]"

        $reteste = $correcoes.DHCP.Reteste

        foreach ($teste in @("IPv4", "APIPA", "Gateway", "ICMP")) {
            $valor = $reteste[$teste]

            if ($null -eq $valor) {
                Write-Host "[$teste] Não realizado" -ForegroundColor Gray
            }
            elseif ($valor) {
                Write-Host "[$teste] Sim"
            }
            else {
                Write-Host "[$teste] Não"
            }
        }
    }
    Write-Host "`n[Conclusão]"

    if ($resultados.Values -notcontains $false -and
        $resultados.Values -notcontains $null) {

        Write-Host "Nenhuma falha identificada nos testes iniciais." -ForegroundColor Green
    }
    else {
        Write-Host "Foram identificadas falhas ou limitações nos testes iniciais." -ForegroundColor Yellow
        Write-Host "Consulte os resultados, recomendações e retestes apresentados."
    }
}

# Menu principal

do {
    Clear-Host

    Write-Host ("=" * 56) -ForegroundColor Cyan
    Write-Host "                    IT-OPS-TOOLKIT" -ForegroundColor Cyan
    Write-Host "           Network Troubleshooter | v0.5"
    Write-Host ("=" * 56) -ForegroundColor Cyan

    Write-Host ""
    Write-Host "[1] Executar diagnóstico completo"
    Write-Host "[2] Executar diagnóstico sem correções"
    Write-Host "[3] Sobre a ferramenta"
    Write-Host "[0] Sair"

    $opcao = Read-Host "`nEscolha uma opção"

    switch ($opcao) {
        "1" {
            Invoke-NetworkDiagnostics
        }
        "2" {
            Invoke-NetworkDiagnostics -SemCorrecoes
        }
        "3" {
            Write-Section "SOBRE A FERRAMENTA"
            Write-Host "Ferramenta de diagnóstico e troubleshooting de rede."
            Write-Host "Compatível com Windows PowerShell 5.1."
            Write-Host "Nenhuma correção é executada sem autorização."
        }
        "0" {
            Write-Host "Encerrando a ferramenta..."
        }
        default {
            Write-Host "Opção inválida." -ForegroundColor Red
        }
    }

    if ($opcao -ne "0") {
        Write-Host "`nPressione Enter para retornar ao menu... " -NoNewline
        Read-Host | Out-Null
    }

} while ($opcao -ne "0")
