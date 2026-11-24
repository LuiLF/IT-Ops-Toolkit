$destino = "google.com"
$porta = 443
$resultado = Test-NetConnection -ComputerName $destino -Port $porta
$config = Get-NetIPConfiguration
$gateway = $config.IPv4DefaultGateway.NextHop

if ($resultado.TcpTestSucceeded) {
    Write-Host "Conectado"
}
else {
    Write-Host "Não conectou"
}

if ($gateway) {
    Write-Host "Gateway configurado"
    $gatewayTest = Test-Connection $gateway -Quiet

    if ($gatewayTest) {
        Write-Host "Gateway respondeu"
    }
    else {
        Write-Host "Gateway configurado mas não responde"
    }
    
    Test-NetConnection $destino -Port $porta
}
else {
    Write-Host "Gateway não configurado"
}
