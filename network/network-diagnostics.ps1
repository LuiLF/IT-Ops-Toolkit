# Diagnóstico de rede

# ===== 01 — Utilitários =====

function Write-Section {
    param ([string]$titulo)

    Write-Host ""
    Write-Host ("-" * 56) -ForegroundColor Cyan
    Write-Host $titulo -ForegroundColor Cyan
    Write-Host ("-" * 56) -ForegroundColor Cyan
}

# Registra erros na lista da execução atual, sem interromper o diagnóstico.
function Write-DiagnosticError {
    param ($etapa, $detalhe)
    $mensagem = "[$etapa] $detalhe"
    Write-Host $mensagem -ForegroundColor Yellow
    if ($null -ne $errosDiagnostico) { $errosDiagnostico.Add($mensagem) }
}

function Test-Administrator {
    $identidade = [Security.Principal.WindowsIdentity]::GetCurrent()
    $usuario = [Security.Principal.WindowsPrincipal]::new($identidade)

    return $usuario.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ===== 02 — Testes de conectividade =====

# Distingue falha DNS conhecida de erro de execução indeterminado.
function Test-DnsResolution {
    param ($destino, $servidor)
    try {
        $parametros = @{ Name = $destino; Type = 'A'; ErrorAction = 'Stop' }
        if ($servidor) { $parametros.Server = $servidor }
        Resolve-DnsName @parametros | Out-Null
        return $true
    }
    catch {
        Write-DiagnosticError "DNS $destino $servidor" $_.Exception.Message
        $codigo = ($_.FullyQualifiedErrorId -split ',')[0]
        if ($codigo -in @('DNS_ERROR_RCODE_NAME_ERROR', 'DNS_ERROR_RCODE_SERVER_FAILURE', 'DNS_ERROR_RCODE_REFUSED', 'DNS_INFO_NO_RECORDS', 'DNS_ERROR_RCODE_FORMAT_ERROR', 'DNS_ERROR_RCODE_NOT_IMPLEMENTED', 'ERROR_TIMEOUT', 'DNS_ERROR_NO_DNS_SERVERS', 'DNS_ERROR_RECORD_DOES_NOT_EXIST')) { return $false }
        return $null
    }
}

function Test-DiagnosticIcmp {
    param ($destino)
    try {
        $resposta = Test-Connection -ComputerName $destino -Count 2 -Quiet -ErrorAction Stop
        if ($resposta -is [bool]) { return $resposta }
        Write-DiagnosticError "ICMP $destino" 'Resultado ausente ou inesperado.'
    }
    catch { Write-DiagnosticError "ICMP $destino" $_.Exception.Message }
    return $null
}

function Test-DiagnosticTcp {
    param ($destino, $porta)
    try {
        $resposta = Test-NetConnection -ComputerName $destino -Port $porta -ErrorAction Stop
        if ($resposta.TcpTestSucceeded -is [bool]) { return $resposta }
        Write-DiagnosticError "TCP $destino" 'Resultado ausente ou inesperado.'
    }
    catch { Write-DiagnosticError "TCP $destino" $_.Exception.Message }
    return [pscustomobject]@{ TcpTestSucceeded = $null }
}

# ===== 03 — Análise dos resultados =====

# Seleciona a rota padrão de menor métrica total, opcionalmente por interface.
function Get-PreferredDefaultRoute {
    param ([int]$InterfaceIndex)

    $filtrarInterface = $PSBoundParameters.ContainsKey('InterfaceIndex')

    Get-NetRoute -AddressFamily IPv4 -PolicyStore ActiveStore -ErrorAction Stop |
    Where-Object { $_.DestinationPrefix -eq "0.0.0.0/0" -and
        (-not $filtrarInterface -or $_.InterfaceIndex -eq $InterfaceIndex) } |
    Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
    Select-Object -First 1
}

function Get-DefaultRouteState {
    param ($gateway)

    if ($gateway -and $gateway -ne "0.0.0.0") {
        return "Convencional"
    }
    elseif ($gateway -eq "0.0.0.0") {
        return "On-link"
    }
    else {
        return "Ausente"
    }
}

function Test-InitialResults {
    param ($resultados, $estadoRota)

    return ($resultados.TCP -eq $true -and
        $resultados.ICMP -eq $true -and
        $resultados.DNS -eq $true -and
        ($estadoRota -eq "On-link" -or
        ($estadoRota -eq "Convencional" -and $resultados.Gateway -eq $true)))
}

function Get-NetworkDiagnosis {
    param ($gateway, $gatewayTest, $externa, $dnsTest, $resultado, $estadoRota = (Get-DefaultRouteState -gateway $gateway))

    Write-Section "INTERPRETAÇÃO DOS RESULTADOS"

    if ($estadoRota -eq "Indeterminada" -or $null -eq $externa -or $null -eq $dnsTest -or $null -eq $resultado.TcpTestSucceeded -or ($estadoRota -eq "Convencional" -and $null -eq $gatewayTest)) {
        Write-Host "Diagnóstico parcial: há testes indeterminados. Consulte os resultados individuais." -ForegroundColor Yellow
        return
    }
    if ($estadoRota -eq "On-link") {
        Write-Host "[Rota] Rota padrão on-link; teste ICMP do gateway não aplicável." -ForegroundColor Cyan
    }

    if (($gatewayTest -or $estadoRota -eq "On-link") -and $estadoRota -ne "Ausente" -and $externa -and $dnsTest -and $resultado.TcpTestSucceeded) {
        Write-Host "Nenhuma falha identificada nos testes realizados." -ForegroundColor Green
    }
    else {
        # Diagnóstico do gateway

        if ($estadoRota -eq "Ausente") {
            Write-Host "[Gateway] Possível problema de configuração ou ausência de rota padrão IPv4." -ForegroundColor Yellow
        }
        elseif ($estadoRota -eq "Convencional" -and ($false -eq $gatewayTest)) {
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

            if (($false -eq $externa)) {
                Write-Host "[ICMP] Possível bloqueio de ICMP ou indisponibilidade do destino de teste." -ForegroundColor Yellow
            }

            if ($false -eq $dnsTest) {
                Write-Host "[DNS] Possível falha pontual ou inconsistência na resolução DNS." -ForegroundColor Yellow
            }
        }
        else {
            if ($externa) {
                Write-Host "[Rede] Existe conectividade externa via IP." -ForegroundColor Green

                if ($false -eq $dnsTest) {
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
                    if ($estadoRota -eq "On-link" -or ($gateway -and $gatewayTest)) {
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

# ===== 04 — Troubleshooting =====

function Invoke-DnsTroubleshooting {
    param ($destino)

    Write-Section "TROUBLESHOOTING DNS"

    Write-Host "`n[Servidores DNS configurados]"
    try { Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop | Format-Table | Out-Host }
    catch { Write-DiagnosticError "Servidores DNS" $_.Exception.Message }

    $servidores = @("8.8.8.8", "1.1.1.1")
    $resultadosDns = @{}

    foreach ($servidor in $servidores) {
        $resultadosDns[$servidor] = Test-DnsResolution -destino $destino -servidor $servidor
        Write-Host "[DNS $servidor] $(if ($null -eq $resultadosDns[$servidor]) { 'Indeterminado' } elseif ($resultadosDns[$servidor]) { 'Sucesso' } else { 'Falha' })"
    }

    if ($null -eq $resultadosDns["8.8.8.8"] -or $null -eq $resultadosDns["1.1.1.1"]) { Write-Host "[DNS] Comparação parcial: teste indeterminado." -ForegroundColor Yellow }
    elseif ($resultadosDns["8.8.8.8"] -and $resultadosDns["1.1.1.1"]) {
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

function Invoke-GatewayTroubleshooting {
    param ($gateway, $ifIndex, $estadoRota = (Get-DefaultRouteState -gateway $gateway))

    $interfacesAfetadas = @()

    Write-Section "TROUBLESHOOTING GATEWAY"

    if ($estadoRota -eq "On-link") {
        Write-Host "[Rota] Consulta ARP do gateway não aplicável à rota on-link." -ForegroundColor Cyan
        return $interfacesAfetadas
    }

    try {
        if ($estadoRota -eq "Ausente") {
            Write-Host "`n[Interfaces de rede]"
            Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop |
            Format-Table | Out-Host

            Write-Host "`n[Endereçamento IPv4]"
            Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Format-Table | Out-Host

            Write-Host "`n[Rota padrão]"
            Get-NetRoute -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object DestinationPrefix -eq "0.0.0.0/0" |
            Format-Table | Out-Host

            $apipa = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object IPAddress -like "169.254.*"

            if ($apipa) {
                Write-Host "[APIPA] Possível falha na obtenção de endereço via DHCP." -ForegroundColor Yellow
                Write-Host "[Recomendação] Verifique a conexão física, a configuração do adaptador e a disponibilidade do DHCP." -ForegroundColor Gray

                foreach ($endereco in $apipa) {
                    $interfaceDhcp = Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $endereco.InterfaceIndex -ErrorAction Stop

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

            $neighbor = Get-NetNeighbor -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -eq $gateway -and $_.InterfaceIndex -eq $ifIndex }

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
    }
    catch {
        Write-DiagnosticError "Troubleshooting gateway" $_.Exception.Message
        return @()
    }
    return $interfacesAfetadas
}

function Invoke-ExternalTroubleshooting {
    param ($ipExterno)

    Write-Section "TROUBLESHOOTING EXTERNO"

    Write-Host "`n[Rastreamento de rota]"
    try {
        $comando = Get-Command tracert.exe -CommandType Application -ErrorAction Stop
        & $comando.Source -d -h 15 -w 1000 $ipExterno | Out-Host
        $codigo = $LASTEXITCODE
        if ($codigo -ne 0) { Write-DiagnosticError 'tracert' "Código de saída: $codigo" }
    }
    catch { Write-DiagnosticError 'tracert' $_.Exception.Message }

    Write-Host "[Recomendação] Analise os saltos e verifique possíveis problemas de roteamento." -ForegroundColor Gray
    Write-Host "[Recomendação] A ausência de resposta em um salto não indica necessariamente uma falha." -ForegroundColor Gray
}

function Invoke-TcpTroubleshooting {
    param ($porta)

    Write-Section "TROUBLESHOOTING TCP"

    $alternativo = Test-DiagnosticTcp -destino cloudflare.com -porta $porta

    if ($null -eq $alternativo.TcpTestSucceeded) { Write-Host "[TCP] Teste alternativo indeterminado." -ForegroundColor Yellow }
    elseif ($alternativo.TcpTestSucceeded) {
        Write-Host "[TCP] Conexão com destino alternativo estabelecida." -ForegroundColor Green
        Write-Host "[Recomendação] Investigue possíveis restrições ou indisponibilidade do destino original." -ForegroundColor Gray
    }
    else {
        Write-Host "[TCP] Conexão com destino alternativo também falhou." -ForegroundColor Red
        Write-Host "[Recomendação] Verifique regras de firewall, conectividade e possíveis restrições de rede." -ForegroundColor Gray
    }
}

# ===== 05 — Correções =====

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
            Write-DiagnosticError "Operação" $_.Exception.Message
            return @{
                Estado  = "Falha na execução"
                Reteste = $null
            }
        }

        Write-Section "RETESTE DNS"

        $reteste = Test-DnsResolution -destino $destino
        Write-Host "[DNS] Reteste: $(if ($null -eq $reteste) { 'Indeterminado' } elseif ($reteste) { 'Sucesso' } else { 'Falha' })"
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

        try {
            $comando = Get-Command ipconfig.exe -CommandType Application -ErrorAction Stop
            & $comando.Source /renew "$($selecionado.InterfaceAlias)" | Out-Host
            $codigo = $LASTEXITCODE
        }
        catch {
            Write-DiagnosticError 'Renovação DHCP' $_.Exception.Message
            return @{ Estado = 'Falha na execução'; Reteste = $null }
        }

        if ($codigo -eq 0) {
            Write-Host "[DHCP] Renovação bem-sucedida." -ForegroundColor Green
        }
        else {
            Write-DiagnosticError "Renovação DHCP" "Código de saída: $codigo"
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
        Write-DiagnosticError "Operação" $_.Exception.Message
        return @{ Estado = "Executada com sucesso"; Reteste = @{ IPv4 = $null; APIPA = $null; Gateway = $null; ICMP = $null; EstadoRota = "Indeterminada" } }
    }
    $novoIp = $novaConfig.IPv4Address.IPAddress

    $reteste = @{
        IPv4       = [bool]$novoIp
        APIPA      = $null
        Gateway    = $null
        ICMP       = $null
        EstadoRota = $null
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

    # Seleciona apenas a rota padrão da interface renovada.
    try {
        $novaRota = Get-PreferredDefaultRoute -InterfaceIndex $selecionado.InterfaceIndex
    }
    catch {
        $reteste.EstadoRota = "Indeterminada"
        Write-Host "[Rota] Não foi possível consultar a rota após a renovação." -ForegroundColor Yellow
        Write-DiagnosticError "Operação" $_.Exception.Message
        return @{ Estado = "Executada com sucesso"; Reteste = $reteste }
    }

    $novoGateway = $novaRota.NextHop
    $reteste.EstadoRota = Get-DefaultRouteState -gateway $novoGateway
    if ($reteste.EstadoRota -eq "Convencional") {
        $reteste.Gateway = $true
        Write-Host "[Gateway] Configurado." -ForegroundColor Green

        $novoGatewayTest = Test-DiagnosticIcmp -destino $novoGateway

        $reteste.ICMP = $novoGatewayTest

        if ($null -eq $novoGatewayTest) { Write-Host "[Gateway] Reteste indeterminado." -ForegroundColor Yellow }
        elseif ($novoGatewayTest) {
            Write-Host "[Gateway] Respondeu ao ICMP." -ForegroundColor Green
        }
        else {
            Write-Host "[Gateway] Não respondeu ao ICMP." -ForegroundColor Yellow
        }
    }
    elseif ($reteste.EstadoRota -eq "On-link") {
        Write-Host "[Rota] Rota padrão on-link; gateway e ICMP não aplicáveis." -ForegroundColor Cyan
    }
    else {
        $reteste.Gateway = $false
        Write-Host "[Rota] Nenhuma rota padrão IPv4 na interface renovada." -ForegroundColor Yellow
    }

    return @{ Estado = "Executada com sucesso"; Reteste = $reteste }
}

# ===== 06 — Apresentação e relatórios =====

# Interpretação compartilhada pelo resumo e pelo relatório.
function Get-InitialTestDisplay {
    param ($teste, $valor, $estadoRota)

    if ($teste -eq "Gateway" -and $estadoRota -eq "On-link") {
        return @{ Texto = "Não aplicável (on-link)"; Cor = "Cyan" }
    }
    if ($null -eq $valor) {
        $texto = if ($teste -eq "Gateway" -and $estadoRota -eq "Ausente") { "Não realizado" } else { "Indeterminado" }
        return @{ Texto = $texto; Cor = "Yellow" }
    }
    if ($valor) { return @{ Texto = "Sucesso"; Cor = "Green" } }
    return @{ Texto = "Falha no teste"; Cor = "Red" }
}

function Get-DnsRetestDisplay {
    param ($valor)

    if ($null -eq $valor) { return @{ Texto = "Reteste indeterminado."; Cor = "Yellow" } }
    if ($valor) { return @{ Texto = "Resolução bem-sucedida."; Cor = "Green" } }
    return @{ Texto = "Falha na resolução."; Cor = "Red" }
}

function Get-DhcpRetestDisplay {
    param ($teste, $valor, $estadoRota)

    if ($teste -in @("Gateway", "ICMP") -and $estadoRota -eq "On-link") {
        return @{ Texto = "Não aplicável (on-link)"; Cor = "Cyan" }
    }
    if ($null -eq $valor) { return @{ Texto = "Indeterminado ou não realizado"; Cor = "Gray" } }
    if ($valor) { return @{ Texto = "Sim"; Cor = $null } }
    return @{ Texto = "Não"; Cor = $null }
}

function Show-NetworkSummary {
    param ($resultados, $correcoes, [Parameter(Mandatory = $true)][string]$estadoRota)

    Write-Section "RESUMO FINAL DO DIAGNÓSTICO"

    Write-Host "`n[Testes iniciais]"
    Write-Host "[Rota padrão IPv4] $estadoRota"

    foreach ($teste in $resultados.Keys) {
        $exibicao = Get-InitialTestDisplay -teste $teste -valor $resultados[$teste] -estadoRota $estadoRota
        Write-Host "[$teste] $($exibicao.Texto)" -ForegroundColor $exibicao.Cor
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
    if ($correcoes.DNS.Estado -eq "Executada com sucesso") {
        Write-Host "`n[Reteste DNS]"

        $exibicao = Get-DnsRetestDisplay -valor $correcoes.DNS.Reteste
        Write-Host $exibicao.Texto -ForegroundColor $exibicao.Cor
    }

    if ($null -ne $correcoes.DHCP.Reteste) {
        Write-Host "`n[Reteste DHCP]"

        $reteste = $correcoes.DHCP.Reteste
        if ($reteste.EstadoRota) {
            Write-Host "[Rota padrão IPv4] $($reteste.EstadoRota)"
        }

        foreach ($teste in @("IPv4", "APIPA", "Gateway", "ICMP")) {
            $exibicao = Get-DhcpRetestDisplay -teste $teste -valor $reteste[$teste] -estadoRota $reteste.EstadoRota
            if ($exibicao.Cor) { Write-Host "[$teste] $($exibicao.Texto)" -ForegroundColor $exibicao.Cor }
            else { Write-Host "[$teste] $($exibicao.Texto)" }
        }
    }
    Write-Host "`n[Conclusão]"

    if (Test-InitialResults -resultados $resultados -estadoRota $estadoRota) {

        Write-Host "Nenhuma falha identificada nos testes iniciais." -ForegroundColor Green
    }
    else {
        Write-Host "Foram identificadas falhas ou limitações nos testes iniciais." -ForegroundColor Yellow
        Write-Host "Consulte os resultados, recomendações e retestes apresentados."
    }
}

function Export-NetworkReport {
    param (
        $resultados,
        $correcoes,
        $estadoRota,
        $administrador,
        $errosDiagnostico
    )

    try {
        $pastaRelatorios = Join-Path -Path $PSScriptRoot -ChildPath "reports"

        # Preparação do diretório

        if (-not (Test-Path -LiteralPath $pastaRelatorios -PathType Container -ErrorAction Stop)) {
            New-Item -Path $pastaRelatorios -ItemType Directory -ErrorAction Stop | Out-Null
        }

        # Nome e caminho do relatório

        $data = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
        $nomeArquivo = "network-diagnostics_$data.txt"
        $caminho = Join-Path -Path $pastaRelatorios -ChildPath $nomeArquivo

        # Proteção contra nomes duplicados

        $contador = 1

        while (Test-Path -LiteralPath $caminho -ErrorAction Stop) {
            $nomeArquivo = "network-diagnostics_${data}_$contador.txt"
            $caminho = Join-Path -Path $pastaRelatorios -ChildPath $nomeArquivo
            $contador++
        }

        # Cabeçalho do relatório

        $conteudo = @(
            "Relatório de diagnóstico de rede"
            "Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
            "Privilégios administrativos: $(if ($null -eq $administrador) { 'Indeterminados' } elseif ($administrador) { 'Sim' } else { 'Não' })"
            ""
            "===== TESTES INICIAIS ====="
            "[Rota padrão IPv4] $estadoRota"
        )

        # Resultados dos testes iniciais

        foreach ($teste in $resultados.Keys) {
            $exibicao = Get-InitialTestDisplay -teste $teste -valor $resultados[$teste] -estadoRota $estadoRota
            $conteudo += "[$teste] $($exibicao.Texto)"
        }

        # Estados das correções

        $conteudo += ""
        $conteudo += "===== CORREÇÕES ====="

        foreach ($correcao in $correcoes.Keys) {
            $estado = $correcoes[$correcao].Estado
            $conteudo += "[$correcao] $estado"
        }

        # Reteste DNS

        if ($correcoes.DNS.Estado -eq "Executada com sucesso") {
            $conteudo += ""
            $conteudo += "===== RETESTE DNS ====="

            $exibicao = Get-DnsRetestDisplay -valor $correcoes.DNS.Reteste
            $conteudo += $exibicao.Texto
        }

        # Reteste DHCP

        if ($null -ne $correcoes.DHCP.Reteste) {
            $conteudo += ""
            $conteudo += "===== RETESTE DHCP ====="

            $reteste = $correcoes.DHCP.Reteste
            if ($reteste.EstadoRota) {
                $conteudo += "[Rota padrão IPv4] $($reteste.EstadoRota)"
            }

            foreach ($teste in @("IPv4", "APIPA", "Gateway", "ICMP")) {
                $exibicao = Get-DhcpRetestDisplay -teste $teste -valor $reteste[$teste] -estadoRota $reteste.EstadoRota
                $conteudo += "[$teste] $($exibicao.Texto)"
            }
        }

        if ($errosDiagnostico.Count -gt 0) {
            $conteudo += ""
            $conteudo += "===== ERROS E LIMITAÇÕES ====="
            $conteudo += @($errosDiagnostico.ToArray())
        }

        # Conclusão

        $conteudo += ""
        $conteudo += "===== CONCLUSÃO ====="

        if (Test-InitialResults -resultados $resultados -estadoRota $estadoRota) {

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
        Write-DiagnosticError "Operação" $_.Exception.Message
    }
}

# ===== 07 — Orquestração do diagnóstico =====

function Invoke-NetworkDiagnostics {
    param ([switch]$SemCorrecoes)

    $destino = "google.com"
    $porta = 443
    $ipExterno = "1.1.1.1"

    Write-Section "DIAGNÓSTICO DE REDE"

    $errosDiagnostico = [System.Collections.Generic.List[string]]::new()
    $administrador = $null
    try { $administrador = Test-Administrator }
    catch { Write-DiagnosticError 'Privilégios' $_.Exception.Message }

    if ($null -eq $administrador) { Write-Host "Privilégios administrativos: Indeterminados" -ForegroundColor Yellow }
    elseif ($administrador) {
        Write-Host "Privilégios administrativos: Sim" -ForegroundColor Cyan
    }
    else {
        Write-Host "Privilégios administrativos: Não" -ForegroundColor Cyan
    }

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

    $resultado = Test-DiagnosticTcp -destino $destino -porta $porta
    $consultaRotaOk = $true
    $rotaPreferencial = $null
    try {
        $rotaPreferencial = Get-PreferredDefaultRoute

    }

    catch {
        $consultaRotaOk = $false
        Write-DiagnosticError "Rota padrão" $_.Exception.Message
    }

    if ($null -eq $rotaPreferencial) {
        $gateway = $null
        $ifIndex = $null
        $interfaceAlias = $null
    }
    else {
        $gateway = $rotaPreferencial.NextHop
        $ifIndex = $rotaPreferencial.InterfaceIndex
        $interfaceAlias = $rotaPreferencial.InterfaceAlias
    }

    $estadoRota = if ($consultaRotaOk) { Get-DefaultRouteState -gateway $gateway } else { "Indeterminada" }
    $gatewayTest = $null
    $externa = Test-DiagnosticIcmp -destino $ipExterno

    # Testes iniciais

    if ($null -eq $resultado.TcpTestSucceeded) { Write-Host "[TCP] Indeterminado." -ForegroundColor Yellow }
    elseif ($resultado.TcpTestSucceeded) {
        Write-Host "[TCP] Conexão estabelecida." -ForegroundColor Green
    }
    else {
        Write-Host "[TCP] Conexão não estabelecida." -ForegroundColor Red
    }

    if ($null -ne $rotaPreferencial) {
        Write-Host "[Interface preferencial] $interfaceAlias"
        Write-Host "[Métrica total] $($rotaPreferencial.RouteMetric + $rotaPreferencial.InterfaceMetric)"
    }

    Write-Host "[Rota padrão IPv4] $estadoRota"

    if ($estadoRota -eq "Convencional") {
        Write-Host "[Gateway] Configurado." -ForegroundColor Green
        $gatewayTest = Test-DiagnosticIcmp -destino $gateway

        if ($null -eq $gatewayTest) { Write-Host "[Gateway] Indeterminado." -ForegroundColor Yellow }
        elseif ($gatewayTest) {
            Write-Host "[Gateway] Respondeu ao ICMP." -ForegroundColor Green
        }
        else {
            Write-Host "[Gateway] Não respondeu ao ICMP." -ForegroundColor Red
        }
    }
    elseif ($estadoRota -eq "On-link") {
        Write-Host "[Gateway] Teste não aplicável: rota on-link." -ForegroundColor Cyan
    }
    elseif ($estadoRota -eq "Indeterminada") { Write-Host "[Rota] Consulta indeterminada." -ForegroundColor Yellow }
    else {
        Write-Host "[Rota] Nenhuma rota padrão IPv4 encontrada." -ForegroundColor Red
    }

    if ($null -eq $externa) { Write-Host "[ICMP externo] Indeterminado." -ForegroundColor Yellow }
    elseif ($externa) {
        Write-Host "[ICMP externo] Respondeu ao ICMP." -ForegroundColor Green
    }
    else {
        Write-Host "[ICMP externo] Não respondeu ao ICMP." -ForegroundColor Red
    }

    $dnsTest = Test-DnsResolution -destino $destino
    if ($null -eq $dnsTest) { Write-Host "[DNS] Indeterminado." -ForegroundColor Yellow }
    elseif ($dnsTest) { Write-Host "[DNS] Resolução bem-sucedida." -ForegroundColor Green }
    else { Write-Host "[DNS] Falha na resolução." -ForegroundColor Red }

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

    Get-NetworkDiagnosis -gateway $gateway -gatewayTest $gatewayTest -externa $externa -dnsTest $dnsTest -resultado $resultado -estadoRota $estadoRota

    # Acionamento do troubleshooting

    if (($gatewayTest -or $estadoRota -eq "On-link") -and ($false -eq $externa) -and ($false -eq $resultado.TcpTestSucceeded)) {
        Invoke-ExternalTroubleshooting -ipExterno $ipExterno
    }

    if (($false -eq $resultado.TcpTestSucceeded) -and $dnsTest) {
        Invoke-TcpTroubleshooting -porta $porta
    }

    if ($false -eq $dnsTest) {
        $dnsAlternativo = Invoke-DnsTroubleshooting -destino $destino

        if (($true -eq $dnsAlternativo["8.8.8.8"]) -or ($true -eq $dnsAlternativo["1.1.1.1"])) {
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

    if ($estadoRota -eq "Ausente" -or ($estadoRota -eq "Convencional" -and ($false -eq $gatewayTest))) {
        $interfacesAfetadas = @(Invoke-GatewayTroubleshooting -gateway $gateway -ifIndex $ifIndex -estadoRota $estadoRota)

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
    if ($null -eq $dnsTest) { $correcoes.DNS.Estado = "Não acionada: teste indeterminado" }
    if ($estadoRota -eq "Indeterminada" -or ($estadoRota -eq "Convencional" -and $null -eq $gatewayTest)) { $correcoes.DHCP.Estado = "Não acionada: teste indeterminado" }
    Show-NetworkSummary -resultados $resultados -correcoes $correcoes -estadoRota $estadoRota

    $resposta = Read-Host "`nDeseja salvar o relatório? (S/N)"

    if ($resposta.Trim() -in @("S", "Sim")) {
        Export-NetworkReport -resultados $resultados -correcoes $correcoes -estadoRota $estadoRota -administrador $administrador -errosDiagnostico $errosDiagnostico
    }
    else {
        Write-Host "[Relatório] Exportação cancelada." -ForegroundColor Gray
    }
}

# ===== 08 — Menu principal =====

function Show-NetworkMenu {
    do {
        Clear-Host

        Write-Host ("=" * 56) -ForegroundColor Cyan
        Write-Host "DIAGNÓSTICO DE REDE" -ForegroundColor Cyan
        Write-Host ("=" * 56) -ForegroundColor Cyan

        Write-Host ""
        Write-Host "[1] Executar diagnóstico completo"
        Write-Host "[2] Executar diagnóstico sem correções"
        Write-Host "[0] Sair"

        $opcao = Read-Host "`nEscolha uma opção"

        switch ($opcao) {
            "1" {
                $progressoAnterior = $global:ProgressPreference

                try {
                    $global:ProgressPreference = "SilentlyContinue"
                    Invoke-NetworkDiagnostics
                }
                finally {
                    $global:ProgressPreference = $progressoAnterior
                }
            }
            "2" {
                $progressoAnterior = $global:ProgressPreference

                try {
                    $global:ProgressPreference = "SilentlyContinue"
                    Invoke-NetworkDiagnostics -SemCorrecoes
                }
                finally {
                    $global:ProgressPreference = $progressoAnterior
                }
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
}

# Ao carregar por dot-sourcing, disponibiliza as funções sem abrir o menu.
if ($MyInvocation.InvocationName -ne '.') {
    Show-NetworkMenu
}
