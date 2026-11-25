
$destino = "google.com"
$porta = 443
$resultado = Test-NetConnection -ComputerName $destino -Port $porta
$config = Get-NetIPConfiguration
$gateway = $config.IPv4DefaultGateway.NextHop
$externa = Test-Connection -ComputerName 1.1.1.1 -Count 2 -Quiet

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
