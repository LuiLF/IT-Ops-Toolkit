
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
}

# Troubleshooting Gateway

function Invoke-GatewayTroubleshooting {
    param ($gateway)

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

# Execução do diagnóstico

Get-NetworkDiagnosis -gateway $gateway -gatewayTest $gatewayTest -externa $externa -dnsTest $dnsTest -resultado $resultado

# Acionamento do troubleshooting

if (-not $dnsTest) {
    Invoke-DnsTroubleshooting -destino $destino
}

if (-not $gateway -or -not $gatewayTest) {
    Invoke-GatewayTroubleshooting -gateway $gateway
}

if ($gatewayTest -and -not $externa -and -not $resultado.TcpTestSucceeded) {
    Invoke-ExternalTroubleshooting -ipExterno $ipExterno
}

if (-not $resultado.TcpTestSucceeded -and $dnsTest) {
    Invoke-TcpTroubleshooting -porta $porta
}
