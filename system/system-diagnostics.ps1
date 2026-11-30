# -------------------- Consultas CIM --------------------

# Executa consultas CIM e mantém falhas fora do fluxo de dados.
function Get-InventoryCimData {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ClassName,

        [string]$Filter
    )

    try {
        if ($Filter) {
            $dados = @(Get-CimInstance -ClassName $ClassName -Filter $Filter -ErrorAction Stop)
        }
        else {
            $dados = @(Get-CimInstance -ClassName $ClassName -ErrorAction Stop)
        }

        if ($dados.Count -eq 0) {
            Write-Warning "Nenhuma instância retornada pela classe $ClassName."
            return
        }

        $dados
    }
    catch {
        # Não inclui detalhes potencialmente sensíveis da exceção.
        Write-Warning "Falha na consulta CIM da classe $ClassName ($($_.Exception.GetType().Name))."
    }
}

# -------------------- Inventário --------------------

# Coleta informações básicas do sistema operacional.
function Get-OperatingSystemInventory {
    param(
        [AllowNull()]
        [object]$SistemaOperacional = (Get-InventoryCimData -ClassName Win32_OperatingSystem)
    )

    if ($null -eq $SistemaOperacional) {
        return
    }

    [PSCustomObject]@{
        Name         = $SistemaOperacional.Caption
        Build        = $SistemaOperacional.BuildNumber
        Version      = $SistemaOperacional.Version
        Architecture = $SistemaOperacional.OSArchitecture
    }
}

# Coleta informações de cada processador físico do sistema.
function Get-ProcessorInventory {
    $processadores = @(Get-InventoryCimData -ClassName Win32_Processor)

    foreach ($processador in $processadores) {
        [PSCustomObject]@{
            Name              = $processador.Name
            Cores             = $processador.NumberOfCores
            LogicalProcessors = $processador.NumberOfLogicalProcessors
        }
    }
}

# Coleta a capacidade instalada e utilizável da memória RAM.
function Get-MemoryInventory {
    param(
        [AllowNull()]
        [object]$SistemaOperacional = (Get-InventoryCimData -ClassName Win32_OperatingSystem)
    )

    $modulosMemoria = @(Get-InventoryCimData -ClassName Win32_PhysicalMemory)

    $instaladaGiB = $null
    $utilizavelGiB = $null
    $reservadaGiB = $null

    # Não soma um inventário incompleto como se representasse toda a RAM.
    if ($modulosMemoria.Count -gt 0) {
        $capacidadesInvalidas = @(
            $modulosMemoria | Where-Object {
                $null -eq $_.Capacity -or $_.Capacity -le 0
            }
        )

        if ($capacidadesInvalidas.Count -eq 0) {
            $memoriaTotal = $modulosMemoria | Measure-Object -Property Capacity -Sum
            $instaladaGiB = $memoriaTotal.Sum / 1GB
        }
        else {
            Write-Warning "Capacidade instalada indeterminada: dados de memória incompletos."
        }
    }

    if ($null -ne $SistemaOperacional) {
        if ($null -ne $SistemaOperacional.TotalVisibleMemorySize -and
            $SistemaOperacional.TotalVisibleMemorySize -gt 0) {
            $utilizavelGiB = $SistemaOperacional.TotalVisibleMemorySize / 1MB
        }
        else {
            Write-Warning "Capacidade utilizável indeterminada."
        }
    }

    # A diferença é estimada; não representa somente a memória reservada à GPU.
    if ($null -ne $instaladaGiB -and $null -ne $utilizavelGiB) {
        if ($instaladaGiB -ge $utilizavelGiB) {
            $reservadaGiB = $instaladaGiB - $utilizavelGiB
        }
        else {
            Write-Warning "Capacidades inconsistentes: memória utilizável superior à instalada."
        }
    }

    # Arredonda apenas os valores conhecidos, preservando dados ausentes como null.
    [PSCustomObject]@{
        InstalledGiB = if ($null -ne $instaladaGiB) { [Math]::Round($instaladaGiB, 2) } else { $null }
        UsableGiB    = if ($null -ne $utilizavelGiB) { [Math]::Round($utilizavelGiB, 2) } else { $null }
        ReservedGiB  = if ($null -ne $reservadaGiB) { [Math]::Round($reservadaGiB, 2) } else { $null }
    }
}

# Coleta informações das unidades lógicas de armazenamento local.
function Get-StorageInventory {
    $unidades = @(Get-InventoryCimData -ClassName Win32_LogicalDisk -Filter "DriveType = 3")

    foreach ($unidade in $unidades) {
        $totalGiB = $null

        if ($null -ne $unidade.Size -and $unidade.Size -gt 0) {
            $totalGiB = [Math]::Round($unidade.Size / 1GB, 2)
        }
        else {
            Write-Warning "Capacidade indeterminada para uma unidade de armazenamento."
        }

        [PSCustomObject]@{
            Drive      = $unidade.DeviceID
            FileSystem = $unidade.FileSystem
            TotalGiB   = $totalGiB
        }
    }
}

# Coleta a última inicialização e o intervalo decorrido desde então.
# A Inicialização Rápida pode preservar o uptime entre desligamentos.
function Get-UptimeInventory {
    param(
        [AllowNull()]
        [object]$SistemaOperacional = (Get-InventoryCimData -ClassName Win32_OperatingSystem)
    )

    if ($null -eq $SistemaOperacional) {
        return
    }

    $ultimaInicializacao = $null
    $uptime = $null
    $uptimeHoras = $null

    if ($SistemaOperacional.LastBootUpTime -is [datetime]) {
        $ultimaInicializacao = $SistemaOperacional.LastBootUpTime
        $agora = Get-Date

        if ($ultimaInicializacao -le $agora) {
            $uptime = $agora - $ultimaInicializacao
            $uptimeHoras = [Math]::Round($uptime.TotalHours, 2)
        }
        else {
            Write-Warning "Uptime indeterminado: data de inicialização posterior à data atual."
        }
    }
    else {
        Write-Warning "Uptime indeterminado: data de inicialização ausente ou inválida."
    }

    [PSCustomObject]@{
        LastBootTime = $ultimaInicializacao
        Uptime       = $uptime
        UptimeHours  = $uptimeHoras
    }
}

# -------------------- Integração do inventário --------------------

# Consolida os dados e reutiliza a mesma consulta ao sistema operacional.
function Get-SystemInventory {
    $os = Get-InventoryCimData -ClassName Win32_OperatingSystem

    # Mesmo se a consulta falhar, passa $null explicitamente para evitar novas tentativas.
    [PSCustomObject]@{
        OperatingSystem = Get-OperatingSystemInventory -SistemaOperacional $os
        Processor       = @(Get-ProcessorInventory)
        Memory          = Get-MemoryInventory -SistemaOperacional $os
        Storage         = @(Get-StorageInventory)
        Uptime          = Get-UptimeInventory -SistemaOperacional $os
    }
}

# -------------------- Desempenho --------------------

# Coleta amostras de utilização da CPU e calcula suas estatísticas.
function Get-CpuPerformance {
    param(
        [ValidateRange(1, 60)]
        [int]$SampleCount = 5,

        [ValidateRange(1, 60)]
        [int]$IntervalSeconds = 1
    )

    # Armazena somente amostras válidas; 0% é um valor válido.
    # O intervalo é uma espera entre consultas, não um período exato de medição.
    $amostras = @(
        for ($i = 1; $i -le $SampleCount; $i++) {
            $cpu = @(Get-InventoryCimData `
                -ClassName Win32_PerfFormattedData_PerfOS_Processor `
                -Filter "Name = '_Total'")

            if ($cpu.Count -eq 1) {
                $valor = $cpu[0].PercentProcessorTime

                if ($null -ne $valor -and $valor -ge 0 -and $valor -le 100) {
                    $valor
                }
            }

            # Evita uma espera desnecessária após a última coleta.
            if ($i -lt $SampleCount) {
                Start-Sleep -Seconds $IntervalSeconds
            }
        }
    )

    $media = $null
    $minimo = $null
    $maximo = $null

    # Calcula estatísticas somente quando existem amostras válidas.
    if ($amostras.Count -gt 0) {
        $estatisticas = $amostras |
            Measure-Object -Average -Minimum -Maximum

        # Preserva a precisão para aplicar os limites de diagnóstico.
        $media = $estatisticas.Average
        $minimo = $estatisticas.Minimum
        $maximo = $estatisticas.Maximum
    }

    [PSCustomObject]@{
        RequestedSamples = $SampleCount
        SampleCount      = $amostras.Count
        IntervalSeconds  = $IntervalSeconds
        Samples          = $amostras
        AveragePercent   = $media
        MinimumPercent   = $minimo
        MaximumPercent   = $maximo
    }
}

# Coleta a utilização atual da memória física visível ao sistema.
function Get-MemoryPerformance {

    $memoria = Get-InventoryCimData -ClassName Win32_OperatingSystem

    $total = $null
    $disponivel = $null
    $utilizada = $null
    $percentualUtilizado = $null
    $percentualDisponivel = $null

    # Valida os dados antes de realizar os cálculos.
    if ($null -ne $memoria -and
        $null -ne $memoria.TotalVisibleMemorySize -and
        $null -ne $memoria.FreePhysicalMemory -and
        $memoria.TotalVisibleMemorySize -gt 0 -and
        $memoria.FreePhysicalMemory -ge 0 -and
        $memoria.FreePhysicalMemory -le $memoria.TotalVisibleMemorySize) {

        $total = $memoria.TotalVisibleMemorySize / 1MB
        $disponivel = $memoria.FreePhysicalMemory / 1MB
        $utilizada = $total - $disponivel

        $percentualUtilizado = ($utilizada / $total) * 100
        $percentualDisponivel = ($disponivel / $total) * 100
    }

    # A apresentação futura é responsável pelo arredondamento.
    [PSCustomObject]@{
        TotalGiB         = $total
        UsedGiB          = $utilizada
        AvailableGiB     = $disponivel
        UsedPercent      = $percentualUtilizado
        AvailablePercent = $percentualDisponivel
    }
}

# Coleta a ocupação das unidades lógicas de armazenamento local.
function Get-StoragePerformance {

    $unidades = @(Get-InventoryCimData -ClassName Win32_LogicalDisk -Filter "DriveType = 3")

    foreach ($unidade in $unidades) {

        $total = $null
        $livre = $null
        $ocupado = $null
        $percentualOcupado = $null
        $percentualLivre = $null

        # Valida a capacidade e o espaço livre antes dos cálculos.
        if ($null -ne $unidade.Size -and
            $null -ne $unidade.FreeSpace -and
            $unidade.Size -gt 0 -and
            $unidade.FreeSpace -ge 0 -and
            $unidade.FreeSpace -le $unidade.Size) {

            $total = $unidade.Size / 1GB
            $livre = $unidade.FreeSpace / 1GB
            $ocupado = $total - $livre

            $percentualOcupado = ($ocupado / $total) * 100
            $percentualLivre = ($livre / $total) * 100
        }

        # A apresentação futura é responsável pelo arredondamento.
        [PSCustomObject]@{
            Drive       = $unidade.DeviceID
            TotalGiB    = $total
            UsedGiB     = $ocupado
            FreeGiB     = $livre
            UsedPercent = $percentualOcupado
            FreePercent = $percentualLivre
        }
    }
}

# -------------------- Interpretação de desempenho --------------------

# Padroniza os resultados das avaliações de desempenho.
function New-PerformanceAssessmentResult {
    param(
        [string]$Check,
        [string]$Status,
        [string]$Message,
        [string]$Recommendation,
        [object]$Data
    )

    [PSCustomObject]@{
        Category       = "Performance"
        Check          = $Check
        Status         = $Status
        Message        = $Message
        Recommendation = $Recommendation
        Data           = $Data
        Timestamp      = Get-Date
    }
}

# Interpreta as métricas coletadas sem realizar novas consultas.
function Get-PerformanceAssessment {
    param(
        [object]$Cpu,
        [object]$Memory,
        [object[]]$Storage
    )

    # Limites heurísticos adotados pelo Toolkit.
    $limites = @{
        CpuWarning         = 80
        CpuProblem         = 95
        MemoryWarning      = 80
        MemoryProblem      = 90
        MemoryLowGiB       = 1
        MemoryCriticalGiB  = 0.5
        StorageWarning     = 85
        StorageProblem     = 95
        StorageLowGiB      = 10
        StorageCriticalGiB = 5
    }

    # -------------------- CPU --------------------

    if ($null -eq $Cpu -or
        $null -eq $Cpu.AveragePercent -or
        $null -eq $Cpu.MaximumPercent -or
        $null -eq $Cpu.SampleCount -or
        $null -eq $Cpu.RequestedSamples -or
        $Cpu.SampleCount -lt 1 -or
        $Cpu.RequestedSamples -gt 60 -or
        $Cpu.SampleCount -ne $Cpu.RequestedSamples -or
        -not ($Cpu.AveragePercent -ge 0 -and $Cpu.AveragePercent -le 100) -or
        -not ($Cpu.MaximumPercent -ge $Cpu.AveragePercent -and $Cpu.MaximumPercent -le 100)) {

        $status = "Unknown"
        $mensagem = "Amostragem de CPU ausente, incompleta ou inconsistente."
        $recomendacao = "Repetir a coleta de desempenho."
    } elseif ($Cpu.AveragePercent -ge $limites.CpuProblem) {

        $status = "Problem"
        $mensagem = "Utilização média muito elevada durante a coleta."
        $recomendacao = "Investigar os processos com maior consumo de CPU e repetir a coleta."
    } elseif ($Cpu.AveragePercent -ge $limites.CpuWarning) {

        $status = "Warning"
        $mensagem = "Utilização média elevada de CPU."
        $recomendacao = "Acompanhar a utilização e investigar caso exista lentidão."
    } elseif ($Cpu.MaximumPercent -ge $limites.CpuProblem) {

        $status = "OK"
        $mensagem = "Utilização média normal, com pico elevado registrado."
        $recomendacao = "Repetir a coleta caso exista lentidão."
    } else {

        $status = "OK"
        $mensagem = "Utilização de CPU dentro dos limites esperados."
        $recomendacao = "Nenhuma ação necessária com base nesta coleta."
    }

    New-PerformanceAssessmentResult -Check "CPU" `
        -Status $status -Message $mensagem `
        -Recommendation $recomendacao -Data $Cpu

    # -------------------- Memória --------------------

    if ($null -eq $Memory -or
        $null -eq $Memory.UsedPercent -or
        $null -eq $Memory.AvailableGiB -or
        -not ($Memory.UsedPercent -ge 0 -and $Memory.UsedPercent -le 100) -or
        -not ($Memory.AvailableGiB -ge 0 -and $Memory.AvailableGiB -lt [double]::PositiveInfinity)) {

        $status = "Unknown"
        $mensagem = "Informações de memória indisponíveis ou inconsistentes."
        $recomendacao = "Repetir a coleta de desempenho."
    } elseif ($Memory.UsedPercent -ge $limites.MemoryProblem -or
              $Memory.AvailableGiB -lt $limites.MemoryCriticalGiB) {

        $status = "Problem"
        $mensagem = "Utilização muito elevada ou baixa disponibilidade de memória."
        $recomendacao = "Investigar processos com maior consumo de memória e verificar se a condição permanece."
    } elseif ($Memory.UsedPercent -ge $limites.MemoryWarning -or
              $Memory.AvailableGiB -lt $limites.MemoryLowGiB) {

        $status = "Warning"
        $mensagem = "Utilização elevada ou disponibilidade reduzida de memória."
        $recomendacao = "Acompanhar o consumo de memória e verificar os aplicativos em execução."
    } else {

        $status = "OK"
        $mensagem = "Utilização de memória dentro dos limites esperados."
        $recomendacao = "Nenhuma ação necessária com base nesta coleta."
    }

    New-PerformanceAssessmentResult -Check "Memory" `
        -Status $status -Message $mensagem `
        -Recommendation $recomendacao -Data $Memory

    # -------------------- Armazenamento --------------------

    $unidades = @($Storage | Where-Object { $null -ne $_ })

    if ($unidades.Count -eq 0) {

        New-PerformanceAssessmentResult -Check "Storage" `
            -Status "Unknown" `
            -Message "Informações de armazenamento indisponíveis." `
            -Recommendation "Repetir a coleta de desempenho." `
            -Data $null
    }

    foreach ($unidade in $unidades) {

        if ($null -eq $unidade.UsedPercent -or
            $null -eq $unidade.FreeGiB -or
            -not ($unidade.UsedPercent -ge 0 -and $unidade.UsedPercent -le 100) -or
            -not ($unidade.FreeGiB -ge 0 -and $unidade.FreeGiB -lt [double]::PositiveInfinity)) {

            $status = "Unknown"
            $mensagem = "Informações de ocupação indisponíveis ou inconsistentes."
            $recomendacao = "Verificar a disponibilidade da unidade."
        } elseif ($unidade.UsedPercent -ge $limites.StorageProblem -or
                  $unidade.FreeGiB -lt $limites.StorageCriticalGiB) {

            $status = "Problem"
            $mensagem = "Espaço de armazenamento muito reduzido."
            $recomendacao = "Investigar arquivos e aplicativos que ocupam espaço e avaliar possibilidades seguras de liberação."
        } elseif ($unidade.UsedPercent -ge $limites.StorageWarning -or
                  $unidade.FreeGiB -lt $limites.StorageLowGiB) {

            $status = "Warning"
            $mensagem = "Espaço de armazenamento reduzido."
            $recomendacao = "Acompanhar o espaço livre e identificar possibilidades de liberação."
        } else {

            $status = "OK"
            $mensagem = "Ocupação de armazenamento dentro dos limites esperados."
            $recomendacao = "Nenhuma ação necessária com base nesta coleta."
        }

        New-PerformanceAssessmentResult -Check "Storage $($unidade.Drive)" `
            -Status $status -Message $mensagem `
            -Recommendation $recomendacao -Data $unidade
    }
}

# -------------------- Integração do desempenho --------------------

# Consolida a coleta e a interpretação das métricas de desempenho.
function Get-SystemPerformance {

    $cpu = Get-CpuPerformance
    $memoria = Get-MemoryPerformance
    $armazenamento = @(Get-StoragePerformance)

    $avaliacao = @(Get-PerformanceAssessment `
        -Cpu $cpu `
        -Memory $memoria `
        -Storage $armazenamento)

    [PSCustomObject]@{
        Cpu        = $cpu
        Memory     = $memoria
        Storage    = $armazenamento
        Assessment = $avaliacao
    }
}