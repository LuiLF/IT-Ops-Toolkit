$destino = "google.com"
$porta = 443
$ipExterno = "1.1.1.1"

$resultado = Test-NetConnection -ComputerName $destino -Port $porta
$config = Get-NetIPConfiguration
$gateway = $config.IPv4DefaultGateway.NextHop
$gatewayTest = $null
$externa = Test-Connection -ComputerName $ipExterno -Count 2 -Quiet

# Testes iniciais

if ($resultado.TcpTestSucceeded) {
    Write-Host "[TCP] Conexão estabelecida" -ForegroundColor Green
}
else {
    Write-Host "[TCP] Conexão não estabelecida" -ForegroundColor Red
}

if ($gateway) {
    Write-Host "[Gateway] Configurado" -ForegroundColor Green
    $gatewayTest = Test-Connection $gateway -Count 2 -Quiet

    if ($gatewayTest) {
        Write-Host "[Gateway] Respondeu ao ICMP" -ForegroundColor Green
    }
    else {
        Write-Host "[Gateway] Não respondeu ao ICMP" -ForegroundColor Red
    }
}
else {
    Write-Host "[Gateway] Não configurado" -ForegroundColor Red
}

if ($externa) {
    Write-Host "[ICMP externo] Respondeu ao ICMP" -ForegroundColor Green
}
else {
    Write-Host "[ICMP externo] Não respondeu ao ICMP" -ForegroundColor Red
}

try {
    Resolve-DnsName -Name $destino -Type A -ErrorAction Stop | Out-Null
    Write-Host "[DNS] Resolução bem-sucedida" -ForegroundColor Green
    $dnsTest = $true
}
catch {
    Write-Host "[DNS] Falha na resolução" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    $dnsTest = $false
}

# Interpretação dos resultados

function Get-NetworkDiagnosis {
    param ($gateway, $gatewayTest, $externa, $dnsTest, $resultado)

    Write-Host "`n===== DIAGNÓSTICO =====" -ForegroundColor Cyan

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

    Write-Host "`n===== TROUBLESHOOTING DNS =====" -ForegroundColor Cyan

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
        Write-Host "[Recomendação] Verifique os servidores DNS configurados e o cache DNS."
    }
    elseif ($resultadosDns["8.8.8.8"]) {
        Write-Host "[DNS] Apenas o Google DNS conseguiu resolver." -ForegroundColor Yellow
        Write-Host "[Recomendação] Investigue a comunicação com os demais servidores DNS e possíveis restrições de rede."
    }
    elseif ($resultadosDns["1.1.1.1"]) {
        Write-Host "[DNS] Apenas o Cloudflare DNS conseguiu resolver." -ForegroundColor Yellow
        Write-Host "[Recomendação] Investigue a comunicação com os demais servidores DNS e possíveis restrições de rede."
    }
    else {
        Write-Host "[DNS] Possível problema mais amplo de resolução DNS." -ForegroundColor Yellow
        Write-Host "[Recomendação] Teste outro domínio e verifique a conectividade e possíveis bloqueios de consultas DNS."
    }

    Write-Host "[Recomendação] Consulte as políticas de rede antes de alterar servidores DNS."
    return $resultadosDns
}

# Troubleshooting Gateway

function Invoke-GatewayTroubleshooting {
    param ($gateway)

    $interfacesAfetadas = @()

    Write-Host "`n===== TROUBLESHOOTING GATEWAY =====" -ForegroundColor Cyan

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
            Write-Host "[Recomendação] Verifique a conexão física, a configuração do adaptador e a disponibilidade do DHCP."

            foreach ($endereco in $apipa) {
                $interfaceDhcp = Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $endereco.InterfaceIndex -ErrorAction SilentlyContinue

                if ($interfaceDhcp.Dhcp -eq "Enabled" -and $interfaceDhcp.ConnectionState -eq "Connected" -and $interfaceDhcp.InterfaceIndex -notin $interfacesAfetadas.InterfaceIndex) {
                    $interfacesAfetadas += $interfaceDhcp
                }
            }
        }
        else {
            Write-Host "[APIPA] Nenhum endereço APIPA identificado." -ForegroundColor Green
            Write-Host "[Recomendação] Verifique a configuração IPv4 e a existência de uma rota padrão."
        }
    }
    else {
        Write-Host "`n[Tabela ARP]"

        $neighbor = Get-NetNeighbor -IPAddress $gateway -ErrorAction SilentlyContinue

        $neighbor | Format-Table | Out-Host

        if (-not $neighbor) {
            Write-Host "[ARP] Nenhum registro encontrado para o gateway." -ForegroundColor Yellow
            Write-Host "[Recomendação] Verifique a comunicação local e repita o teste com o gateway."
        }
        elseif ($neighbor.State -eq "Reachable") {
            Write-Host "[ARP] Evidência recente de comunicação com o gateway." -ForegroundColor Green
            Write-Host "[Recomendação] Investigue um possível bloqueio de ICMP."
        }
        elseif ($neighbor.State -in @("Unreachable", "Incomplete")) {
            Write-Host "[ARP] Possível falha de comunicação local." -ForegroundColor Red
            Write-Host "[Recomendação] Verifique o adaptador, os cabos e a conexão com o roteador."
        }
        else {
            Write-Host "[ARP] Estado do vizinho: $($neighbor.State)" -ForegroundColor Yellow
            Write-Host "[Recomendação] Verifique novamente a comunicação com o gateway."
        }
    }

    return $interfacesAfetadas
}

# Troubleshooting externo

function Invoke-ExternalTroubleshooting {
    param ($ipExterno)

    Write-Host "`n===== TROUBLESHOOTING EXTERNO =====" -ForegroundColor Cyan

    Write-Host "`n[Rastreamento de rota]"
    tracert -d -h 15 -w 1000 $ipExterno | Out-Host

    Write-Host "[Recomendação] Analise os saltos e verifique possíveis problemas de roteamento."
    Write-Host "[Recomendação] A ausência de resposta em um salto não indica necessariamente uma falha."
}

# Troubleshooting TCP

function Invoke-TcpTroubleshooting {
    param ($porta)

    Write-Host "`n===== TROUBLESHOOTING TCP =====" -ForegroundColor Cyan

    $alternativo = Test-NetConnection -ComputerName cloudflare.com -Port $porta

    if ($alternativo.TcpTestSucceeded) {
        Write-Host "[TCP] Conexão com destino alternativo estabelecida." -ForegroundColor Green
        Write-Host "[Recomendação] Investigue possíveis restrições ou indisponibilidade do destino original."
    }
    else {
        Write-Host "[TCP] Conexão com destino alternativo também falhou." -ForegroundColor Red
        Write-Host "[Recomendação] Verifique regras de firewall, conectividade e possíveis restrições de rede."
    }
}

# Correção DNS

function Invoke-DnsCorrection {
    param ($destino)

    Write-Host "`n===== CORREÇÃO DNS =====" -ForegroundColor Cyan

    Write-Host "A limpeza remove os registros DNS armazenados localmente." -ForegroundColor Yellow
    $resposta = Read-Host "Deseja limpar o cache DNS? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        Write-Host "[DNS] Limpando cache do DNS" -ForegroundColor Yellow

        try {
            Clear-DnsClientCache -ErrorAction Stop
            Write-Host "[DNS] Cache limpo com sucesso." -ForegroundColor Green
        }
        catch {
            Write-Host "[DNS] Falha na limpeza do cache." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Yellow
            return
        }
        
        try {
            Resolve-DnsName -Name $destino -Type A -ErrorAction Stop | Out-Null
            Write-Host "[DNS] Resolução DNS bem-sucedida após a limpeza" -ForegroundColor Green
        }
        catch {
            Write-Host "[DNS] Falha na resolução DNS." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "[DNS] Limpeza cancelada." -ForegroundColor Yellow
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

    $adaptador = @($adaptador | Where-Object { $null -ne $_ })

    if ($adaptador.Count -eq 0) {
        Write-Host "Nenhum adaptador elegível foi encontrado."
        return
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
            return
        }
    }
    Write-Host "Adaptador selecionado: $($selecionado.InterfaceAlias)"

    Write-Host "A conexão poderá ser temporariamente interrompida." -ForegroundColor Yellow

    $resposta = Read-Host "Deseja renovar o DHCP de $($selecionado.InterfaceAlias)? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        if ($selecionado.InterfaceAlias -match '[*?]') {
            Write-Host "[DHCP] Nome de adaptador incompatível com renovação direcionada." -ForegroundColor Red
            return
        }

        ipconfig /renew "$($selecionado.InterfaceAlias)" | Out-Host

        if ($LASTEXITCODE -eq 0) {
            Write-Host "[DHCP] Renovação bem-sucedida." -ForegroundColor Green
        }
        else {
            Write-Host "[DHCP] Falha na renovação. Código de saída: $LASTEXITCODE" -ForegroundColor Red
            return
        }
    }
    else {
        Write-Host "[DHCP] Renovação cancelada." -ForegroundColor Yellow
        return
    }

    try {
        $novaConfig = Get-NetIPConfiguration -InterfaceIndex $selecionado.InterfaceIndex -ErrorAction Stop
    }
    catch {
        Write-Host "[DHCP] Não foi possível consultar a interface após a renovação." -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Yellow
        return
    }
    $novoIp = $novaConfig.IPv4Address.IPAddress
    $novoGateway = $novaConfig.IPv4DefaultGateway.NextHop

    Write-Host "`n===== RETESTE DHCP =====" -ForegroundColor Cyan

    if (-not $novoIp) {
        Write-Host "[IPv4] Nenhum endereço IPv4 encontrado." -ForegroundColor Red
        return
    }

    Write-Host "[IPv4] Endereço atual: $novoIp"

    if (@($novoIp) -like "169.254.*") {
        Write-Host "[APIPA] Possível falha na obtenção de endereço via DHCP." -ForegroundColor Yellow
        return
    }
    else {
        Write-Host "[APIPA] Nenhum endereço APIPA identificado." -ForegroundColor Green
    }

    if ($novoGateway) {
        Write-Host "[Gateway] Configurado" -ForegroundColor Green

        $novoGatewayTest = Test-Connection -ComputerName $novoGateway -Count 2 -Quiet

        if ($novoGatewayTest) {
            Write-Host "[Gateway] Respondeu ao ICMP" -ForegroundColor Green
        }
        else {
            Write-Host "[Gateway] Não respondeu ao ICMP" -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "[Gateway] Não configurado" -ForegroundColor Yellow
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
        Invoke-DnsCorrection -destino $destino
    }
    else {
        Write-Host "[DNS] Correção automática não recomendada neste cenário." -ForegroundColor Yellow
    }
}

if (-not $gateway -or -not $gatewayTest) {
    $interfacesAfetadas = @(Invoke-GatewayTroubleshooting -gateway $gateway)

    if ($interfacesAfetadas.Count -gt 0) {
        Invoke-DhcpCorrection -adaptador $interfacesAfetadas
    }
    else {
        Write-Host "[DHCP] Correção automática não recomendada neste cenário." -ForegroundColor Yellow
    }
}