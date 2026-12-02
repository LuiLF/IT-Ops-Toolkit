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

# -------------------- Processos --------------------

# Captura as métricas disponíveis dos processos em execução.
function Get-ProcessSnapshot {
    param(
        [System.Diagnostics.Stopwatch]$Clock
    )

    try {
        $processos = Get-Process -ErrorAction Stop
    }
    catch {
        Write-Warning "Falha na consulta dos processos."
        return
    }

    foreach ($processo in $processos) {

        # Exclui o processo que representa o tempo ocioso da CPU.
        if ($processo.Id -eq 0) {
            continue
        }

        $inicio = $null
        $tempoCpu = $null
        $workingSet = $null
        $memoriaPrivada = $null

        # Consultas independentes preservam os dados acessíveis
        # mesmo quando uma das propriedades está indisponível.
        try {
            $inicio = $processo.StartTime
        }
        catch {
            $inicio = $null
        }

        try {
            $tempoCpu = $processo.CPU
        }
        catch {
            $tempoCpu = $null
        }

        $momentoColeta = $Clock.Elapsed.TotalSeconds

        try {
            $workingSet = $processo.WorkingSet64
        }
        catch {
            $workingSet = $null
        }

        try {
            $memoriaPrivada = $processo.PrivateMemorySize64
        }
        catch {
            $memoriaPrivada = $null
        }

        [PSCustomObject]@{
            Name               = $processo.ProcessName
            PID                = $processo.Id
            StartTime          = $inicio
            CpuSeconds         = $tempoCpu
            SampleTimeSeconds  = $momentoColeta
            WorkingSetBytes    = $workingSet
            PrivateMemoryBytes = $memoriaPrivada
        }
    }
}

# Calcula a utilização de CPU por processo e gera rankings de consumo.
function Get-ProcessPerformance {
    param(
        [ValidateRange(1, 60)]
        [int]$IntervalSeconds = 2,

        [ValidateRange(1, 50)]
        [int]$TopCount = 5
    )

    $processadoresLogicos = [System.Environment]::ProcessorCount
    $cronometro = [System.Diagnostics.Stopwatch]::StartNew()

    $primeiraColeta = @(Get-ProcessSnapshot -Clock $cronometro)

    Start-Sleep -Seconds $IntervalSeconds

    $segundaColeta = @(Get-ProcessSnapshot -Clock $cronometro)

    $cronometro.Stop()

    # Indexa os processos da primeira coleta pelo PID.
    $indice = @{}

    foreach ($processo in $primeiraColeta) {
        $indice[$processo.PID] = $processo
    }

    $resultados = @(foreach ($processo in $segundaColeta) {

        $percentualCpu = $null
        $workingSet = $null
        $memoriaPrivada = $null

        # Calcula CPU somente quando a identidade do processo
        # e as duas medições podem ser confirmadas.
        if ($indice.ContainsKey($processo.PID)) {

            $anterior = $indice[$processo.PID]

            if ($null -ne $anterior.StartTime -and
                $null -ne $processo.StartTime -and
                $anterior.StartTime -eq $processo.StartTime -and
                $null -ne $anterior.CpuSeconds -and
                $null -ne $processo.CpuSeconds) {

                $diferencaCpu = $processo.CpuSeconds - $anterior.CpuSeconds

                $intervalo = $processo.SampleTimeSeconds -
                    $anterior.SampleTimeSeconds

                if ($diferencaCpu -ge 0 -and
                    $intervalo -gt 0 -and
                    $processadoresLogicos -gt 0) {

                    $percentual = ($diferencaCpu /
                        ($intervalo * $processadoresLogicos)) * 100

                    if ($percentual -ge 0 -and $percentual -le 100) {
                        $percentualCpu = $percentual
                    }
                }
            }
        }

        # A coleta de memória independe da validade da medição de CPU.
        if ($null -ne $processo.WorkingSetBytes -and
            $processo.WorkingSetBytes -ge 0) {

            $workingSet = $processo.WorkingSetBytes / 1MB
        }

        if ($null -ne $processo.PrivateMemoryBytes -and
            $processo.PrivateMemoryBytes -ge 0) {

            $memoriaPrivada = $processo.PrivateMemoryBytes / 1MB
        }

        [PSCustomObject]@{
            Name             = $processo.Name
            PID              = $processo.PID
            CpuPercent       = $percentualCpu
            WorkingSetMiB    = $workingSet
            PrivateMemoryMiB = $memoriaPrivada
        }
    })

    # Separa as métricas válidas antes de gerar os rankings.
    $cpuValida = @($resultados |
        Where-Object { $null -ne $_.CpuPercent })

    $memoriaValida = @($resultados |
        Where-Object { $null -ne $_.WorkingSetMiB })

    $topCpu = @($cpuValida |
        Sort-Object -Property CpuPercent -Descending |
        Select-Object -First $TopCount)

    $topMemoria = @($memoriaValida |
        Sort-Object -Property WorkingSetMiB -Descending |
        Select-Object -First $TopCount)

    [PSCustomObject]@{
        LogicalProcessors = $processadoresLogicos
        IntervalSeconds   = $IntervalSeconds
        FirstSampleCount  = $primeiraColeta.Count
        ProcessCount      = $segundaColeta.Count
        ValidCpuCount     = $cpuValida.Count
        ValidMemoryCount  = $memoriaValida.Count
        TopCpu            = $topCpu
        TopMemory         = $topMemoria
    }
}

# -------------------- Serviços --------------------

# Coleta os serviços relevantes para o diagnóstico.
function Get-ServiceInventory {

    $essenciais = @(
        "RpcSs"
        "DcomLaunch"
        "EventLog"
        "Winmgmt"
        "BFE"
        "MpsSvc"
    )

    $contextuais = @(
        "Dhcp"
        "Dnscache"
        "Spooler"
        "Audiosrv"
    )

    $sobDemanda = @(
        "wuauserv"
        "BITS"
    )

    $nomes = $essenciais + $contextuais + $sobDemanda

    $servicos = @(Get-InventoryCimData -ClassName Win32_Service)

    $indice = @{}

    foreach ($servico in $servicos) {
        $indice[$servico.Name] = $servico
    }

    foreach ($nome in $nomes) {

        if ($nome -in $essenciais) {
            $criticidade = "Essential"
        }
        elseif ($nome -in $contextuais) {
            $criticidade = "Contextual"
        }
        else {
            $criticidade = "OnDemand"
        }

        $encontrado = $indice.ContainsKey($nome)
        $servico = $indice[$nome]

        [PSCustomObject]@{
            Name         = $nome
            DisplayName  = $servico.DisplayName
            Criticality  = $criticidade
            Found        = $encontrado
            State        = $servico.State
            StartMode    = $servico.StartMode
            ProcessId    = $servico.ProcessId
        }
    }
}

# Interpreta os estados e configurações dos serviços.
function Get-ServiceAssessment {
    param(
        [object[]]$Services
    )

    $orientacoes = @{
        RpcSs      = "Verifique a disponibilidade das funções RPC."
        DcomLaunch = "Investigue a inicialização dos componentes COM e DCOM."
        EventLog   = "Verifique a disponibilidade do registro de eventos."
        Winmgmt    = "Investigue o funcionamento das consultas WMI e CIM."
        BFE        = "Verifique os componentes de filtragem de rede."
        MpsSvc     = "Verifique a configuração do firewall e as políticas de segurança."
        Dhcp       = "Verifique se a configuração de rede depende de DHCP."
        Dnscache   = "Verifique o funcionamento da resolução de nomes."
        Spooler    = "Confirme se o computador necessita de serviços de impressão."
        Audiosrv   = "Confirme se o computador necessita de reprodução de áudio."
        wuauserv   = "Verifique as configurações e políticas do Windows Update."
        BITS       = "Verifique a disponibilidade das transferências em segundo plano."
    }

    foreach ($servico in $Services) {

        $status = "Unknown"
        $mensagem = "Não foi possível interpretar o estado do serviço."
        $recomendacao = "Repita a consulta e verifique a disponibilidade dos dados."

        if (-not $servico.Found) {

            $mensagem = "Serviço não encontrado ou consulta indisponível."
        }
        elseif ($servico.State -notin @("Running", "Stopped", "Paused")) {

            $mensagem = "Serviço em estado transitório ou desconhecido."
            $recomendacao = "Repita o diagnóstico após alguns instantes."
        }
        elseif ($servico.StartMode -notin @("Auto", "Manual", "Disabled")) {

            $mensagem = "Tipo de inicialização indisponível ou inesperado."
        }
        elseif ($servico.StartMode -eq "Disabled") {

            if ($servico.Criticality -eq "Essential") {
                $status = "Problem"
            }
            else {
                $status = "Warning"
            }

            $mensagem = "Serviço configurado como desabilitado."
            $recomendacao = $orientacoes[$servico.Name]
        }
        elseif ($servico.State -eq "Paused") {

            $status = "Warning"
            $mensagem = "Serviço temporariamente pausado."
            $recomendacao = "Investigue o motivo da pausa. " +
                $orientacoes[$servico.Name]
        }
        elseif ($servico.State -eq "Running") {

            $status = "OK"
            $mensagem = "Serviço em execução."
            $recomendacao = "Nenhuma ação imediata recomendada."
        }
        elseif ($servico.State -eq "Stopped") {

            if ($servico.Criticality -eq "Essential") {

                $status = "Problem"
                $mensagem = "Serviço essencial parado."
                $recomendacao = $orientacoes[$servico.Name]
            }
            elseif ($servico.Criticality -eq "OnDemand" -and
                    $servico.StartMode -eq "Manual") {

                $status = "OK"
                $mensagem = "Serviço sob demanda atualmente parado."
                $recomendacao = "Nenhuma ação imediata recomendada."
            }
            else {

                $status = "Warning"
                $mensagem = "Serviço parado; verificação contextual recomendada."
                $recomendacao = $orientacoes[$servico.Name]
            }
        }

        [PSCustomObject]@{
            Category       = "Services"
            Check          = $servico.Name
            Status         = $status
            Message        = $mensagem
            Recommendation = $recomendacao
            Data           = $servico
            Timestamp      = Get-Date
        }
    }
}

# Consolida o inventário e a interpretação dos serviços.
function Get-SystemServices {

    $servicos = @(Get-ServiceInventory)

    $diagnostico = @(Get-ServiceAssessment -Services $servicos)

    [PSCustomObject]@{
        Services   = $servicos
        Assessment = $diagnostico
    }
}

# -------------------- Eventos --------------------

# Consulta os eventos relevantes dos registros do Windows.
function Get-EventInventory {
    param(
        [ValidateRange(1, 168)]
        [int]$Hours = 24,

        [ValidateRange(1, 500)]
        [int]$MaxEvents = 500
    )

    $fim = Get-Date
    $inicio = $fim.AddHours(-$Hours)

    foreach ($log in @("System", "Application")) {

        $eventos = @()
        $sucesso = $false
        $erroConsulta = $null

        $filtro = @{
            LogName   = $log
            StartTime = $inicio
            EndTime   = $fim
            Level     = @(1, 2, 3)
        }

        try {
            $eventos = @(Get-WinEvent -FilterHashtable $filtro `
                -MaxEvents $MaxEvents -ErrorAction Stop)

            $sucesso = $true
        }
        catch {
            $erroConsulta = $_.FullyQualifiedErrorId

            # Diferencia ausência de eventos de falha na consulta.
            if ($erroConsulta -like "NoMatchingEventsFound*") {

                try {
                    $registro = Get-WinEvent -ListLog $log `
                        -ErrorAction Stop

                    if ($null -eq $registro.RecordCount -or
                        $registro.RecordCount -gt 0) {

                        Get-WinEvent -LogName $log -MaxEvents 1 `
                            -ErrorAction Stop | Out-Null
                    }

                    $sucesso = $true
                    $erroConsulta = $null
                }
                catch {
                    $erroConsulta = $_.FullyQualifiedErrorId
                }
            }

            if (-not $sucesso) {
                Write-Warning "Falha na consulta do registro $log."
            }
        }

        [PSCustomObject]@{
            LogName        = $log
            StartTime      = $inicio
            EndTime        = $fim
            QuerySucceeded = $sucesso
            ErrorId        = $erroConsulta
            EventCount     = $eventos.Count
            LimitReached   = ($eventos.Count -ge $MaxEvents)
            Events         = $eventos
        }
    }
}

# Agrupa os eventos por provedor e identificador.
function Get-EventGroups {
    param(
        [object[]]$Inventory
    )

    $resultados = @(foreach ($registro in $Inventory) {

        if (-not $registro.QuerySucceeded) {
            continue
        }

        $grupos = $registro.Events |
            Group-Object -Property ProviderName, Id

        foreach ($grupo in $grupos) {

            $ordenados = @($grupo.Group |
                Sort-Object -Property TimeCreated -Descending)

            $recente = $ordenados[0]
            $antigo = $ordenados[-1]

            $nivel = ($grupo.Group |
                Measure-Object -Property Level -Minimum).Minimum

            $mensagem = $null

            try {
                $mensagem = $recente.Message
            }
            catch {
                $mensagem = $null
            }

            [PSCustomObject]@{
                LogName         = $registro.LogName
                ProviderName    = $recente.ProviderName
                EventId         = $recente.Id
                Level           = $nivel
                Count           = $grupo.Count
                Recurring       = ($grupo.Count -ge 3)
                FirstOccurrence = $antigo.TimeCreated
                LastOccurrence  = $recente.TimeCreated
                Message         = $mensagem
            }
        }
    })

    # Ordena por severidade e, posteriormente, por frequência.
    foreach ($nivel in @(1, 2, 3)) {

        $resultados |
            Where-Object { $_.Level -eq $nivel } |
            Sort-Object -Property Count -Descending
    }
}

# Interpreta os eventos coletados e fornece recomendações.
function Get-EventAssessment {
    param(
        [object[]]$Inventory,
        [object[]]$Groups
    )

    $catalogo = @{

        "disk|7" = @{
            Status = "Problem"
            Message = "Registro de bloco ou setor defeituoso no disco."
            Recommendation = "Priorize o backup e investigue a integridade do armazenamento."
        }

        "disk|51" = @{
            Status = "Warning"
            Message = "Erro de entrada ou saída durante operação de armazenamento."
            Recommendation = "Investigue o disco, a conexão e os eventos relacionados."
        }

        "disk|153" = @{
            Status = "Warning"
            Message = "Operação de entrada ou saída repetida."
            Recommendation = "Investigue possíveis instabilidades no armazenamento."
        }

        "Ntfs|55" = @{
            Status = "Problem"
            Message = "Registro de corrupção do sistema de arquivos."
            Recommendation = "Priorize o backup e investigue a integridade do volume."
        }

        "Microsoft-Windows-Kernel-Power|41" = @{
            Status = "Warning"
            Message = "Reinicialização sem desligamento adequado."
            Recommendation = "Investigue os eventos anteriores à reinicialização."
        }

        "EventLog|6008" = @{
            Status = "Warning"
            Message = "Registro de desligamento inesperado."
            Recommendation = "Verifique o contexto do desligamento e os eventos associados."
        }

        "Microsoft-Windows-WER-SystemErrorReporting|1001" = @{
            Status = "Warning"
            Message = "Registro de reinicialização após bugcheck."
            Recommendation = "Analise o código de parada e os arquivos de despejo disponíveis."
        }

        "Service Control Manager|7031" = @{
            Status = "Warning"
            Message = "Encerramento inesperado de serviço."
            Recommendation = "Identifique o serviço afetado e investigue sua estabilidade."
        }

        "Application Error|1000" = @{
            Status = "Warning"
            Message = "Registro de falha de aplicativo."
            Recommendation = "Identifique o aplicativo e o módulo associado à falha."
        }

        "Microsoft-Windows-DistributedCOM|10016" = @{
            Status = "Warning"
            Message = "Aviso relacionado a permissões DCOM."
            Recommendation = "Determinadas ocorrências são esperadas. Investigue apenas se houver sintomas relacionados."
        }

        "Microsoft-Windows-DistributedCOM|10010" = @{
            Status = "Warning"
            Message = "Tempo limite excedido no registro de componente DCOM."
            Recommendation = "Identifique o componente envolvido e verifique possíveis recorrências."
        }

        "Microsoft-Windows-Time-Service|134" = @{
            Status = "Warning"
            Message = "Falha na resolução DNS da fonte de horário."
            Recommendation = "Verifique a resolução DNS e a configuração da sincronização de horário."
        }
    }

    # Reconhece nomes alternativos de provedores.
    $catalogo["Microsoft-Windows-Ntfs|55"] = $catalogo["Ntfs|55"]

    $resultados = @(

        # Avalia a disponibilidade e a cobertura das consultas.
        foreach ($registro in $Inventory) {

            $status = $null
            $mensagem = $null
            $recomendacao = $null

            if (-not $registro.QuerySucceeded) {

                $status = "Unknown"
                $mensagem = "Falha na consulta do registro de eventos."
                $recomendacao = "Verifique a disponibilidade do registro e as permissões de leitura."
            }
            elseif ($registro.LimitReached) {

                $status = "Warning"
                $mensagem = "Limite de eventos coletados atingido."
                $recomendacao = "Considere que a coleta pode não representar todas as ocorrências do período."
            }
            elseif ($registro.EventCount -eq 0) {

                $status = "OK"
                $mensagem = "Nenhum evento relevante encontrado no período consultado."
                $recomendacao = "Nenhuma ação imediata recomendada."
            }

            if ($null -ne $status) {

                [PSCustomObject]@{
                    Category       = "Events"
                    Check          = $registro.LogName
                    Status         = $status
                    Message        = $mensagem
                    Recommendation = $recomendacao
                    Data           = $registro
                    Timestamp      = Get-Date
                }
            }
        }

        # Interpreta cada grupo de eventos.
        foreach ($grupo in $Groups) {

            $chave = "$($grupo.ProviderName)|$($grupo.EventId)"

            if ($catalogo.ContainsKey($chave)) {

                $regra = $catalogo[$chave]

                $status = $regra.Status
                $mensagem = $regra.Message
                $recomendacao = $regra.Recommendation
            }
            else {

                $status = "Warning"

                switch ($grupo.Level) {
                    1 {
                        $mensagem = "Evento crítico registrado."
                        $recomendacao = "Priorize a investigação da mensagem e do contexto."
                    }
                    2 {
                        $mensagem = "Evento de erro registrado."
                        $recomendacao = "Investigue a mensagem e possíveis sintomas relacionados."
                    }
                    3 {
                        $mensagem = "Evento de aviso registrado."
                        $recomendacao = "Verifique se existem sintomas ou ocorrências relacionadas."
                    }
                    default {
                        $status = "Unknown"
                        $mensagem = "Severidade do evento desconhecida."
                        $recomendacao = "Verifique os dados originais do evento."
                    }
                }
            }

            if ($grupo.Recurring) {
                $mensagem += " Evento recorrente: $($grupo.Count) ocorrências coletadas."
            }

            [PSCustomObject]@{
                Category       = "Events"
                Check          = "$($grupo.LogName) | $($grupo.ProviderName) | $($grupo.EventId)"
                Status         = $status
                Message        = $mensagem
                Recommendation = $recomendacao
                Data           = $grupo
                Timestamp      = Get-Date
            }
        }
    )

    # Prioriza os diagnósticos mais relevantes.
    foreach ($status in @("Problem", "Warning", "Unknown", "OK")) {

        $resultados |
            Where-Object { $_.Status -eq $status }
    }
}

# Consolida a coleta, o agrupamento e a interpretação dos eventos.
function Get-SystemEvents {
    param(
        [ValidateRange(1, 168)]
        [int]$Hours = 24,

        [ValidateRange(1, 500)]
        [int]$MaxEvents = 500
    )

    $inventario = @(Get-EventInventory `
        -Hours $Hours -MaxEvents $MaxEvents)

    $grupos = @(Get-EventGroups -Inventory $inventario)

    $diagnostico = @(Get-EventAssessment `
        -Inventory $inventario -Groups $grupos)

    [PSCustomObject]@{
        Hours      = $Hours
        MaxEvents  = $MaxEvents
        Inventory  = $inventario
        Groups     = $grupos
        Assessment = $diagnostico
    }
}

# -------------------- Integração do diagnóstico --------------------

# Relaciona evidências sem afirmar causalidade ou duplicar diagnósticos.
function Get-SystemCorrelations {
    param(
        [object[]]$Assessment,
        [object]$Processes
    )

    foreach ($avaliacao in $Assessment) {

        if ($avaliacao.Category -ne "Performance" -or
            $avaliacao.Status -notin @("Warning", "Problem")) {
            continue
        }

        if ($avaliacao.Check -eq "CPU") {
            $ranking = @($Processes.TopCpu | Where-Object { $_.CpuPercent -gt 0 })

            if ($ranking.Count -gt 0) {
                [PSCustomObject]@{
                    Check          = "CPU e processos"
                    Message        = "CPU elevada e processos com consumo registrado em uma coleta distinta. A cobertura do ranking pode ser parcial."
                    Recommendation = "Investigue os processos listados e repita a coleta se houver lentidão. O ranking não comprova a causa."
                    Data           = [PSCustomObject]@{
                        Performance = $avaliacao
                        Processes   = $ranking
                        ValidCount  = $Processes.ValidCpuCount
                        ProcessCount = $Processes.ProcessCount
                    }
                }
            }
        }
        elseif ($avaliacao.Check -eq "Memory") {
            $ranking = @($Processes.TopMemory | Where-Object { $_.WorkingSetMiB -gt 0 })

            if ($ranking.Count -gt 0) {
                [PSCustomObject]@{
                    Check          = "Memória e processos"
                    Message        = "Pressão de memória e processos com Working Set elevado em relação aos demais processos coletados."
                    Recommendation = "Investigue os processos listados. Não some seus Working Sets como memória exclusiva, pois podem incluir páginas compartilhadas."
                    Data           = [PSCustomObject]@{
                        Performance = $avaliacao
                        Processes   = $ranking
                        ValidCount  = $Processes.ValidMemoryCount
                        ProcessCount = $Processes.ProcessCount
                    }
                }
            }
        }
    }

    $ocupacaoNormal = @($Assessment | Where-Object {
        $_.Category -eq "Performance" -and $_.Check -like "Storage *" -and $_.Status -eq "OK"
    })

    $eventosDisco = @($Assessment | Where-Object {
        $_.Category -eq "Events" -and (
            ($_.Data.ProviderName -eq "disk" -and $_.Data.EventId -in @(7, 51, 153)) -or
            ($_.Data.ProviderName -in @("Ntfs", "Microsoft-Windows-Ntfs") -and $_.Data.EventId -eq 55)
        )
    })

    if ($ocupacaoNormal.Count -gt 0 -and $eventosDisco.Count -gt 0) {
        [PSCustomObject]@{
            Check          = "Ocupação e integridade do armazenamento"
            Message        = "Há unidades com ocupação normal e registros históricos de falhas de armazenamento. Espaço livre não garante integridade."
            Recommendation = "Investigue os dispositivos citados nos eventos e priorize o backup quando houver indícios de perda de integridade. Não foi confirmado o vínculo entre os volumes e os dispositivos dos eventos."
            Data           = [PSCustomObject]@{
                Storage = $ocupacaoNormal
                Events  = $eventosDisco
            }
        }
    }
}

# Resume os diagnósticos sem contar as correlações como novas ocorrências.
function Get-SystemDiagnosticSummary {
    param(
        [object[]]$Assessment
    )

    $ok = @($Assessment | Where-Object { $_.Status -eq "OK" }).Count
    $avisos = @($Assessment | Where-Object { $_.Status -eq "Warning" }).Count
    $problemas = @($Assessment | Where-Object { $_.Status -eq "Problem" }).Count
    $desconhecidos = @($Assessment | Where-Object { $_.Status -notin @("OK", "Warning", "Problem") }).Count

    $total = $ok + $avisos + $problemas + $desconhecidos

    if ($problemas -gt 0) {
        $status = "Problem"
    }
    elseif ($avisos -gt 0) {
        $status = "Warning"
    }
    elseif ($desconhecidos -gt 0 -or $total -eq 0) {
        $status = "Unknown"
    }
    else {
        $status = "OK"
    }

    [PSCustomObject]@{
        OverallStatus = $status
        Total         = $total
        OK            = $ok
        Warning       = $avisos
        Problem       = $problemas
        Unknown       = $desconhecidos
    }
}

# Executa os módulos e preserva os objetos para apresentação e relatórios.
function Get-SystemDiagnostics {

    $inicio = Get-Date
    $cronometro = [System.Diagnostics.Stopwatch]::StartNew()

    $inventario = Get-SystemInventory
    $desempenho = Get-SystemPerformance
    $processos = Get-ProcessPerformance
    $servicos = Get-SystemServices
    $eventos = Get-SystemEvents

    $avaliacoes = @(
        $desempenho.Assessment
        $servicos.Assessment
        $eventos.Assessment

        # Não trata ausência total de medições de processos como normalidade.
        if ($processos.ValidCpuCount -lt 1 -or $processos.ValidMemoryCount -lt 1) {
            [PSCustomObject]@{
                Category       = "Processes"
                Check          = "Process coverage"
                Status         = "Unknown"
                Message        = "Um ou ambos os rankings de processos não possuem medições válidas."
                Recommendation = "Repita a coleta e verifique a disponibilidade das métricas."
                Data           = $processos
                Timestamp      = Get-Date
            }
        }

        # Identifica indisponibilidade de componentes básicos do inventário.
        $processadoresIncompletos = @($inventario.Processor | Where-Object {
            $null -eq $_ -or [string]::IsNullOrWhiteSpace($_.Name) -or
            $null -eq $_.Cores -or $_.Cores -le 0 -or
            $null -eq $_.LogicalProcessors -or $_.LogicalProcessors -lt $_.Cores
        })
        $unidadesIncompletas = @($inventario.Storage | Where-Object {
            $null -eq $_ -or [string]::IsNullOrWhiteSpace($_.Drive) -or
            [string]::IsNullOrWhiteSpace($_.FileSystem) -or $null -eq $_.TotalGiB
        })

        if ($null -eq $inventario.OperatingSystem -or
            [string]::IsNullOrWhiteSpace($inventario.OperatingSystem.Name) -or
            [string]::IsNullOrWhiteSpace($inventario.OperatingSystem.Build) -or
            [string]::IsNullOrWhiteSpace($inventario.OperatingSystem.Version) -or
            [string]::IsNullOrWhiteSpace($inventario.OperatingSystem.Architecture) -or
            $inventario.Processor.Count -eq 0 -or
            $processadoresIncompletos.Count -gt 0 -or
            $null -eq $inventario.Memory.InstalledGiB -or
            $null -eq $inventario.Memory.UsableGiB -or
            $null -eq $inventario.Memory.ReservedGiB -or
            $inventario.Storage.Count -eq 0 -or
            $unidadesIncompletas.Count -gt 0 -or
            $null -eq $inventario.Uptime.UptimeHours) {
            [PSCustomObject]@{
                Category       = "Inventory"
                Check          = "Inventory coverage"
                Status         = "Unknown"
                Message        = "Uma ou mais informações básicas do inventário estão indisponíveis."
                Recommendation = "Verifique os dados ausentes e repita a consulta."
                Data           = $inventario
                Timestamp      = Get-Date
            }
        }
    )

    # Normaliza classificações inesperadas antes da ordenação.
    $avaliacoes = @(foreach ($avaliacao in $avaliacoes) {
        if ($null -eq $avaliacao) { continue }
        if ($avaliacao.Status -in @("Problem", "Warning", "Unknown", "OK")) {
            $avaliacao
        }
        else {
            [PSCustomObject]@{
                Category       = $avaliacao.Category
                Check          = $avaliacao.Check
                Status         = "Unknown"
                Message        = "Classificação de diagnóstico inesperada."
                Recommendation = "Verifique os dados e repita a coleta."
                Data           = $avaliacao
                Timestamp      = Get-Date
            }
        }
    })

    $ordenadas = @(foreach ($status in @("Problem", "Warning", "Unknown", "OK")) {
        $avaliacoes | Where-Object { $_.Status -eq $status }
    })

    $correlacoes = @(Get-SystemCorrelations -Assessment $ordenadas -Processes $processos)
    $resumo = Get-SystemDiagnosticSummary -Assessment $ordenadas

    $cronometro.Stop()

    [PSCustomObject]@{
        StartedAt       = $inicio
        FinishedAt      = Get-Date
        DurationSeconds = $cronometro.Elapsed.TotalSeconds
        Inventory       = $inventario
        Performance     = $desempenho
        Processes       = $processos
        Services        = $servicos
        Events          = $eventos
        Assessment      = $ordenadas
        Correlations    = $correlacoes
        Summary         = $resumo
    }
}

# -------------------- Interface e relatórios --------------------

# Consulta os privilégios da sessão, sem solicitar elevação.
function Test-Administrator {
    $identidade = [Security.Principal.WindowsIdentity]::GetCurrent()
    $usuario = [Security.Principal.WindowsPrincipal]::new($identidade)
    return $usuario.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Formata dados apenas para apresentação, mantendo valores ausentes explícitos.
function Format-SystemValue {
    param(
        [object]$Value,
        [string]$Unit = ""
    )

    if ($null -eq $Value -or ($Value -is [string] -and [string]::IsNullOrWhiteSpace($Value))) {
        return "Indeterminado"
    }

    if ($Value -is [bool]) {
        if ($Value) { return "Sim" }
        return "Não"
    }

    if ($Value -is [datetime]) {
        return $Value.ToString("dd/MM/yyyy HH:mm:ss")
    }

    if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) {
        $Value = "{0:0.##}" -f $Value
    }

    return "$Value$Unit"
}

# Traduz somente as classificações exibidas ao usuário.
function Format-SystemStatus {
    param([string]$Status)

    switch ($Status) {
        "OK"      { "OK" }
        "Warning" { "Aviso" }
        "Problem" { "Problema" }
        default   { "Indeterminado" }
    }
}

# Traduz rótulos internos sem alterar nomes oficiais de serviços ou eventos.
function Format-SystemCheck {
    param([object]$Assessment)

    $nome = $Assessment.Check
    switch ($Assessment.Category) {
        "Performance" {
            $nome = $nome -replace '^Memory$', 'Memória' -replace '^Storage(?= |$)', 'Armazenamento'
        }
        "Inventory" {
            if ($nome -eq "Inventory coverage") { $nome = "Cobertura do inventário" }
        }
        "Processes" {
            if ($nome -eq "Process coverage") { $nome = "Cobertura dos processos" }
        }
    }
    Format-SystemValue $nome
}

# Traduz os valores descritivos da tabela de serviços.
function Format-SystemServiceValue {
    param([object]$Value)

    if ($null -eq $Value) { return "Indeterminado" }

    switch ($Value) {
        "Essential"        { "Essencial" }
        "Contextual"       { "Contextual" }
        "OnDemand"         { "Sob demanda" }
        "Running"          { "Em execução" }
        "Stopped"          { "Parado" }
        "Paused"           { "Pausado" }
        "Start Pending"    { "Iniciando" }
        "Stop Pending"     { "Parando" }
        "Continue Pending" { "Retomando" }
        "Pause Pending"    { "Pausando" }
        "Auto"             { "Automático" }
        "Manual"           { "Manual" }
        "Disabled"         { "Desabilitado" }
        "Boot"             { "Inicialização do sistema (Boot)" }
        "System"           { "Sistema (System)" }
        "Unknown"          { "Indeterminado" }
        default            { Format-SystemValue $Value }
    }
}

# Gera os mesmos separadores utilizados no terminal e no relatório.
function Format-SystemSection {
    param([string]$Title)

    ""
    "-" * 56
    $Title
    "-" * 56
}

# Apresenta o inventário sem realizar novas consultas.
function Format-SystemInventory {
    param([object]$Data)

    Format-SystemSection "INVENTÁRIO DO SISTEMA"
    "Sistema operacional: $(Format-SystemValue $Data.OperatingSystem.Name)"
    "Versão: $(Format-SystemValue $Data.OperatingSystem.Version) | Compilação: $(Format-SystemValue $Data.OperatingSystem.Build)"
    "Arquitetura: $(Format-SystemValue $Data.OperatingSystem.Architecture)"
    "Última inicialização: $(Format-SystemValue $Data.Uptime.LastBootTime)"
    "Tempo de atividade: $(Format-SystemValue $Data.Uptime.UptimeHours ' h')"
    "[Nota] A Inicialização Rápida pode preservar o tempo de atividade entre desligamentos."

    if (@($Data.Processor | Where-Object { $null -ne $_ }).Count -eq 0) {
        "Processadores: Indeterminado"
    }
    foreach ($processador in $Data.Processor) {
        "Processador: $(Format-SystemValue $processador.Name)"
        "  Núcleos: $(Format-SystemValue $processador.Cores) | Processadores lógicos: $(Format-SystemValue $processador.LogicalProcessors)"
    }

    "RAM instalada: $(Format-SystemValue $Data.Memory.InstalledGiB ' GiB')"
    "RAM utilizável: $(Format-SystemValue $Data.Memory.UsableGiB ' GiB')"
    "RAM reservada (estimativa): $(Format-SystemValue $Data.Memory.ReservedGiB ' GiB')"

    if (@($Data.Storage | Where-Object { $null -ne $_ }).Count -eq 0) {
        "Unidades locais: Indeterminado"
    }
    foreach ($unidade in $Data.Storage) {
        "Unidade $(Format-SystemValue $unidade.Drive) | Sistema de arquivos: $(Format-SystemValue $unidade.FileSystem) | Capacidade: $(Format-SystemValue $unidade.TotalGiB ' GiB')"
    }
}

# Apresenta as medições de desempenho, sem alterar sua precisão original.
function Format-SystemPerformance {
    param([object]$Data)

    Format-SystemSection "DIAGNÓSTICO DE DESEMPENHO"
    "CPU média: $(Format-SystemValue $Data.Cpu.AveragePercent '%')"
    "CPU mínima: $(Format-SystemValue $Data.Cpu.MinimumPercent '%') | Máxima: $(Format-SystemValue $Data.Cpu.MaximumPercent '%')"
    "Amostras válidas: $(Format-SystemValue $Data.Cpu.SampleCount)/$(Format-SystemValue $Data.Cpu.RequestedSamples) | Espera: $(Format-SystemValue $Data.Cpu.IntervalSeconds ' s')"
    ""
    "RAM total utilizável: $(Format-SystemValue $Data.Memory.TotalGiB ' GiB')"
    "RAM utilizada: $(Format-SystemValue $Data.Memory.UsedGiB ' GiB') ($(Format-SystemValue $Data.Memory.UsedPercent '%'))"
    "RAM disponível: $(Format-SystemValue $Data.Memory.AvailableGiB ' GiB') ($(Format-SystemValue $Data.Memory.AvailablePercent '%'))"

    if (@($Data.Storage | Where-Object { $null -ne $_ }).Count -eq 0) {
        "Armazenamento: Indeterminado"
    }
    foreach ($unidade in $Data.Storage) {
        ""
        "Unidade $(Format-SystemValue $unidade.Drive) | Total: $(Format-SystemValue $unidade.TotalGiB ' GiB')"
        "  Ocupado: $(Format-SystemValue $unidade.UsedGiB ' GiB') ($(Format-SystemValue $unidade.UsedPercent '%'))"
        "  Livre: $(Format-SystemValue $unidade.FreeGiB ' GiB') ($(Format-SystemValue $unidade.FreePercent '%'))"
    }
    "[Nota] Ocupação não mede atividade nem saúde física do disco."
}

# Constrói tabelas somente com os objetos já coletados.
function Format-SystemProcesses {
    param([object]$Data)

    Format-SystemSection "DIAGNÓSTICO DE PROCESSOS"
    "Processadores lógicos: $(Format-SystemValue $Data.LogicalProcessors)"
    "Espera entre coletas: $(Format-SystemValue $Data.IntervalSeconds ' s')"
    "Processos encontrados: $(Format-SystemValue $Data.ProcessCount) (primeira coleta: $(Format-SystemValue $Data.FirstSampleCount))"
    "Medições válidas de CPU: $(Format-SystemValue $Data.ValidCpuCount)/$(Format-SystemValue $Data.ProcessCount)"
    "Medições válidas de memória: $(Format-SystemValue $Data.ValidMemoryCount)/$(Format-SystemValue $Data.ProcessCount)"
    "[Nota] A cobertura pode ser parcial; os rankings não comprovam a causa de lentidão."
    ""
    "[Maior uso de CPU]"
    $tabelaCpu = @(foreach ($processo in $Data.TopCpu) {
        [PSCustomObject]@{
            Processo = Format-SystemValue $processo.Name
            PID      = Format-SystemValue $processo.PID
            'CPU (%)' = Format-SystemValue $processo.CpuPercent
        }
    })
    if ($tabelaCpu.Count -gt 0) {
        ($tabelaCpu | Format-Table -AutoSize -Wrap | Out-String -Width 100).Trim() -split '\r?\n'
    }
    else { "Nenhuma medição válida disponível." }

    ""
    "[Maior uso de memória]"
    $tabelaMemoria = @(foreach ($processo in $Data.TopMemory) {
        [PSCustomObject]@{
            Processo                = Format-SystemValue $processo.Name
            PID                     = Format-SystemValue $processo.PID
            'Working Set (MiB)'     = Format-SystemValue $processo.WorkingSetMiB
            'Memória privada (MiB)' = Format-SystemValue $processo.PrivateMemoryMiB
        }
    })
    if ($tabelaMemoria.Count -gt 0) {
        ($tabelaMemoria | Format-Table -AutoSize -Wrap | Out-String -Width 100).Trim() -split '\r?\n'
    }
    else { "Nenhuma medição válida disponível." }
    "[Nota] Working Set pode incluir páginas compartilhadas; memória privada não equivale necessariamente à RAM residente."
}

# Apresenta os serviços selecionados, com estados e tipos de inicialização.
function Format-SystemServices {
    param(
        [object]$Data,
        [switch]$Compact
    )

    Format-SystemSection "DIAGNÓSTICO DE SERVIÇOS"
    if ($Compact) {
        $servicos = @($Data.Services | Where-Object { $null -ne $_ })
        $encontrados = @($servicos | Where-Object { $_.Found })
        $emExecucao = @($encontrados | Where-Object { $_.State -eq "Running" })
        $parados = @($encontrados | Where-Object { $_.State -eq "Stopped" })

        if ($servicos.Count -eq 0) {
            "Dados dos serviços indisponíveis."
        }
        else {
            "Serviços encontrados: $($encontrados.Count)/$($servicos.Count)"
            "Em execução: $($emExecucao.Count) | Parados: $($parados.Count)"
            "[Nota] Serviço parado não significa necessariamente falha."
        }
        return
    }

    $tabela = @(foreach ($servico in $Data.Services) {
        [PSCustomObject]@{
            Serviço      = Format-SystemValue $servico.Name
            Criticidade  = Format-SystemServiceValue $servico.Criticality
            Encontrado   = Format-SystemValue $servico.Found
            Estado       = Format-SystemServiceValue $servico.State
            Inicialização = Format-SystemServiceValue $servico.StartMode
            PID          = Format-SystemValue $servico.ProcessId
        }
    })
    if ($tabela.Count -gt 0) {
        ($tabela | Format-Table -AutoSize -Wrap | Out-String -Width 110).Trim() -split '\r?\n'
    }
    else { "Dados dos serviços indisponíveis." }
    "[Nota] Serviço parado não significa necessariamente falha. PID 0 indica ausência de processo associado em execução."
}

# Apresenta a cobertura e os grupos de eventos; não consulta novamente os logs.
function Format-SystemEvents {
    param(
        [object]$Data,
        [switch]$Compact
    )

    Format-SystemSection "ANÁLISE DE EVENTOS"
    "Janela: $(Format-SystemValue $Data.Hours ' h') | Limite por registro: $(Format-SystemValue $Data.MaxEvents)"
    foreach ($registro in $Data.Inventory) {
        "[$($registro.LogName)] $(Format-SystemValue $registro.StartTime) a $(Format-SystemValue $registro.EndTime)"
        if ($registro.QuerySucceeded) {
            "  Eventos coletados: $($registro.EventCount) | Limite atingido: $(Format-SystemValue $registro.LimitReached)"
            if ($registro.LimitReached) { "[Aviso] A coleta pode estar incompleta." }
        }
        else {
            "[Indeterminado] Falha na consulta do registro. Código: $(Format-SystemValue $registro.ErrorId)"
        }
    }
    if ($Compact) {
        $grupos = @($Data.Groups | Where-Object { $null -ne $_ })
        $recorrentes = @($grupos | Where-Object { $_.Recurring })
        "Grupos identificados: $($grupos.Count) | Recorrentes: $($recorrentes.Count)"
        "[Nota] Consulte a interpretação abaixo. Eventos históricos não confirmam falhas atualmente ativas."
        return
    }
    foreach ($grupo in $Data.Groups) {
        ""
        "[$($grupo.LogName)] $($grupo.ProviderName) | ID $($grupo.EventId)"
        "  Nível: $($grupo.Level) | Ocorrências coletadas: $($grupo.Count) | Recorrente: $(Format-SystemValue $grupo.Recurring)"
        "  Primeira: $(Format-SystemValue $grupo.FirstOccurrence) | Última: $(Format-SystemValue $grupo.LastOccurrence)"
        "  Mensagem da ocorrência mais recente:"
        foreach ($linhaMensagem in ((Format-SystemValue $grupo.Message) -split '\r?\n')) {
            "    $linhaMensagem"
        }
    }
    if (@($Data.Groups | Where-Object { $null -ne $_ }).Count -eq 0) {
        "Nenhum grupo disponível. Consulte o resultado das consultas acima."
    }
    "[Nota] Os eventos são registros históricos; não confirmam falhas atualmente ativas."
}

# Apresenta o resumo das avaliações, independentemente do nível de detalhe.
function Format-SystemSummary {
    param([object]$Summary)

    Format-SystemSection "RESUMO DO DIAGNÓSTICO"
    "Status geral: $(Format-SystemStatus $Summary.OverallStatus)"
    "OK: $(Format-SystemValue $Summary.OK) | Aviso: $(Format-SystemValue $Summary.Warning) | Problema: $(Format-SystemValue $Summary.Problem) | Indeterminado: $(Format-SystemValue $Summary.Unknown)"
    "Total de avaliações: $(Format-SystemValue $Summary.Total)"
    "[Nota] O status representa somente as verificações realizadas, não a saúde completa do computador."
}

# Traduz os resultados consolidados em uma conclusão acessível.
# Não realiza novas consultas nem altera a classificação dos diagnósticos.
function Format-SystemConclusion {
    param([object]$Data)

    Format-SystemSection "CONCLUSÃO"

    $avaliacoes = @($Data.Assessment | Where-Object { $null -ne $_ })
    $resumo = $Data.Summary

    switch ($resumo.OverallStatus) {
        "Problem" { "[Problema] Há sinais de problema que merecem investigação prioritária." }
        "Warning" { "[Aviso] Existem condições que merecem atenção. Isso não confirma uma falha ativa." }
        "OK"      { "[OK] Nenhuma anormalidade identificada nas verificações realizadas." }
        default   { "[Indeterminado] Não há informações suficientes para uma conclusão geral." }
    }

    # As mensagens de desempenho já consideram os limites e a validade das amostras.
    foreach ($avaliacao in ($avaliacoes | Where-Object { $_.Category -eq "Performance" })) {
        $nome = Format-SystemCheck $avaliacao
        "[$(Format-SystemStatus $avaliacao.Status)] [$nome] $($avaliacao.Message)"
    }

    $servicos = @($avaliacoes | Where-Object { $_.Category -eq "Services" })
    $servicosOk = @($servicos | Where-Object { $_.Status -eq "OK" }).Count
    $servicosAtencao = @($servicos | Where-Object { $_.Status -in @("Warning", "Problem") }).Count
    $servicosUnknown = @($servicos | Where-Object { $_.Status -notin @("OK", "Warning", "Problem") }).Count
    if ($servicos.Count -eq 0) {
        "[Indeterminado] [Serviços] Nenhuma avaliação disponível."
    }
    elseif ($servicosOk -eq $servicos.Count) {
        "[OK] [Serviços] Nenhuma anormalidade identificada nos serviços verificados."
    }
    else {
        "[Serviços] $servicosAtencao avaliação(ões) requerem atenção; $servicosUnknown indeterminada(s)."
    }

    $eventos = @($avaliacoes | Where-Object { $_.Category -eq "Events" })
    $eventosAtencao = @($eventos | Where-Object { $_.Status -in @("Warning", "Problem") }).Count
    if ($eventosAtencao -gt 0) {
        "[Eventos] $eventosAtencao avaliação(ões) de eventos merecem atenção. São registros históricos ou limitações de coleta, não necessariamente falhas atuais."
    }
    elseif ($eventos.Count -gt 0 -and @($eventos | Where-Object { $_.Status -ne "OK" }).Count -eq 0) {
        "[OK] [Eventos] Nenhum evento relevante identificado no período consultado."
    }
    else {
        "[Indeterminado] [Eventos] Não foi possível concluir todas as verificações."
    }

    # Usa as recomendações existentes, priorizando problemas sobre avisos.
    $prioridades = @($avaliacoes | Where-Object { $_.Status -eq "Problem" })
    if ($prioridades.Count -eq 0) {
        $prioridades = @($avaliacoes | Where-Object { $_.Status -eq "Warning" -and $_.Category -ne "Events" })
    }
    if ($prioridades.Count -gt 0) {
        foreach ($avaliacao in ($prioridades | Select-Object -First 2)) {
            "[Recomendação] $(Format-SystemCheck $avaliacao): $($avaliacao.Recommendation)"
        }
        if ($prioridades.Count -gt 2) {
            "[Nota] Consulte as demais recomendações na interpretação dos resultados."
        }
    }
    elseif ($eventosAtencao -gt 0) {
        "[Recomendação] Consulte a análise de eventos e investigue as ocorrências relacionadas aos sintomas do computador."
    }
    elseif ($resumo.OverallStatus -eq "OK") {
        "[Recomendação] Nenhuma ação imediata indicada pelas verificações realizadas."
    }

    if ($resumo.Unknown -gt 0 -or $resumo.OverallStatus -eq "Unknown") {
        "[Nota] Há informações indisponíveis. Verifique os resultados indeterminados e repita a coleta."
    }
    if ($null -eq $Data.Processes.ValidCpuCount -or
        $null -eq $Data.Processes.ProcessCount -or
        $Data.Processes.ValidCpuCount -lt $Data.Processes.ProcessCount) {
        "[Nota] A cobertura da análise de CPU por processo é limitada ou indisponível."
    }
    "[Nota] O diagnóstico não mede diretamente a saúde física do disco."
}

# Constrói a apresentação textual a partir da mesma execução, sem novas consultas.
function New-SystemReport {
    param(
        [object]$Run,
        [switch]$Compact
    )

    Format-SystemSection "DIAGNÓSTICO DE SISTEMA"
    "Modo: $($Run.Mode)"
    "Início: $(Format-SystemValue $Run.StartedAt)"
    "Conclusão: $(Format-SystemValue $Run.FinishedAt)"
    "Privilégios administrativos: $(Format-SystemValue $Run.IsAdministrator)"
    "Tempo de execução: $(Format-SystemValue $Run.DurationSeconds ' segundos')"
    "Modo somente leitura; nenhuma correção automática."

    $dados = $Run.Data
    $avaliacoes = @()
    $correlacoes = @()
    $resumo = $null

    switch ($Run.Mode) {
        "Completo" {
            $avaliacoes = @($dados.Assessment)
            $correlacoes = @($dados.Correlations)
            $resumo = $dados.Summary

            Format-SystemSummary -Summary $resumo
            Format-SystemConclusion -Data $dados

            Format-SystemInventory -Data $dados.Inventory
            Format-SystemPerformance -Data $dados.Performance
            Format-SystemProcesses -Data $dados.Processes
            Format-SystemServices -Data $dados.Services -Compact:$Compact
            Format-SystemEvents -Data $dados.Events -Compact:$Compact
        }
        "Inventário" { Format-SystemInventory -Data $dados }
        "Desempenho" {
            Format-SystemPerformance -Data $dados
            $avaliacoes = @($dados.Assessment)
        }
        "Processos" { Format-SystemProcesses -Data $dados }
        "Serviços" {
            Format-SystemServices -Data $dados
            $avaliacoes = @($dados.Assessment)
        }
        "Eventos" {
            Format-SystemEvents -Data $dados
            $avaliacoes = @($dados.Assessment)
        }
    }

    if ($Run.Mode -in @("Completo", "Desempenho", "Serviços", "Eventos")) {
        Format-SystemSection "INTERPRETAÇÃO DOS RESULTADOS"
        $avaliacoes = @($avaliacoes | Where-Object { $null -ne $_ })
        $exibidas = $avaliacoes
        if ($Compact -and $Run.Mode -eq "Completo") {
            $exibidas = @($avaliacoes | Where-Object { $_.Status -ne "OK" })
            if ($avaliacoes.Count -gt $exibidas.Count) {
                "[OK] $($avaliacoes.Count - $exibidas.Count) avaliações sem anormalidades identificadas."
            }
        }
        if ($avaliacoes.Count -eq 0) {
            "[Indeterminado] Nenhuma avaliação disponível."
        }
        foreach ($avaliacao in $exibidas) {
            "[$(Format-SystemStatus $avaliacao.Status)] [$(Format-SystemCheck $avaliacao)] $($avaliacao.Message)"
            if ($avaliacao.Status -ne "OK" -and $avaliacao.Recommendation) {
                "[Recomendação] $($avaliacao.Recommendation)"
            }
        }

        if ($Run.Mode -eq "Completo") {
            Format-SystemSection "CORRELAÇÕES"
            if ($correlacoes.Count -eq 0) {
                "Nenhuma correlação prevista foi identificada nesta coleta."
            }
            foreach ($correlacao in $correlacoes) {
                "[$($correlacao.Check)] $($correlacao.Message)"
                "[Recomendação] $($correlacao.Recommendation)"
            }
        }
        else {
            $resumo = Get-SystemDiagnosticSummary -Assessment $avaliacoes
        }

        if ($Compact -and $Run.Mode -eq "Completo") {
            "[Nota] O relatório TXT e as opções individuais apresentam os detalhes técnicos."
        }
        elseif ($Run.Mode -ne "Completo") {
            Format-SystemSummary -Summary $resumo
        }
    }
    else {
        Format-SystemSection "CONCLUSÃO"
        "Consulta informativa; não produz classificação geral de saúde."
    }
}

# Exibe o texto do relatório com as cores do módulo Network.
function Show-SystemReport {
    param([string[]]$Lines)

    $titulos = @("DIAGNÓSTICO DE SISTEMA", "INVENTÁRIO DO SISTEMA", "DIAGNÓSTICO DE DESEMPENHO", "DIAGNÓSTICO DE PROCESSOS", "DIAGNÓSTICO DE SERVIÇOS", "ANÁLISE DE EVENTOS", "INTERPRETAÇÃO DOS RESULTADOS", "CORRELAÇÕES", "RESUMO DO DIAGNÓSTICO", "CONCLUSÃO", "ERROS E LIMITAÇÕES")

    foreach ($linha in $Lines) {
        if ($linha -eq ("-" * 56) -or $linha -in $titulos) {
            Write-Host $linha -ForegroundColor Cyan
        }
        elseif ($linha -match '^\[Problema\]|^Status geral: Problema$') {
            Write-Host $linha -ForegroundColor Red
        }
        elseif ($linha -match '^\[(Aviso|Indeterminado)\]|^Status geral: (Aviso|Indeterminado)$') {
            Write-Host $linha -ForegroundColor Yellow
        }
        elseif ($linha -match '^\[OK\]|^Status geral: OK$') {
            Write-Host $linha -ForegroundColor Green
        }
        elseif ($linha -match '^\[(Recomendação|Nota)\]') {
            Write-Host $linha -ForegroundColor Gray
        }
        else { Write-Host $linha }
    }
}

# Salva o relatório detalhado da mesma coleta, sem sobrescrever arquivos anteriores.
# A autorização é solicitada pelo fluxo interativo antes de chamar esta função.
function Export-SystemReport {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string[]]$Lines,
        [string]$Directory = (Join-Path $PSScriptRoot "reports")
    )

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        New-Item -Path $Directory -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }

    $nome = "system-diagnostics_{0}.txt" -f (Get-Date -Format "yyyyMMdd_HHmmss_fff")
    $caminho = Join-Path $Directory $nome
    $Lines | Out-File -LiteralPath $caminho -Encoding UTF8 -NoClobber -ErrorAction Stop
    return $caminho
}

# Executa somente o modo escolhido, preservando dados para a apresentação.
function Get-SystemDiagnosticRun {
    param(
        [ValidateSet("Completo", "Inventário", "Desempenho", "Processos", "Serviços", "Eventos")]
        [string]$Mode = "Completo"
    )

    $administrador = $null
    try { $administrador = Test-Administrator }
    catch { Write-Warning "Não foi possível consultar os privilégios da sessão." }

    $inicio = Get-Date
    $cronometro = [System.Diagnostics.Stopwatch]::StartNew()
    switch ($Mode) {
        "Completo"   { $dados = Get-SystemDiagnostics }
        "Inventário" { $dados = Get-SystemInventory }
        "Desempenho" { $dados = Get-SystemPerformance }
        "Processos"  { $dados = Get-ProcessPerformance }
        "Serviços"   { $dados = Get-SystemServices }
        "Eventos"    { $dados = Get-SystemEvents }
    }
    $cronometro.Stop()
    if ($null -eq $dados) { throw "Nenhum resultado retornado pelo módulo selecionado." }

    [PSCustomObject]@{
        Mode            = $Mode
        IsAdministrator = $administrador
        StartedAt       = $inicio
        FinishedAt      = Get-Date
        DurationSeconds = $cronometro.Elapsed.TotalSeconds
        Data            = $dados
    }
}

# Coordena coleta, apresentação e exportação autorizada.
function Invoke-SystemDiagnostics {
    param([string]$Mode = "Completo")

    Write-Host "`nExecutando diagnóstico..." -ForegroundColor Cyan
    $progressoAnterior = $ProgressPreference
    try {
        $ProgressPreference = "SilentlyContinue"
        # Preserva também os avisos emitidos durante a coleta no relatório.
        $saida = @(Get-SystemDiagnosticRun -Mode $Mode 3>&1)
        $execucao = $null
        $avisos = @(foreach ($item in $saida) {
            if ($item -is [System.Management.Automation.WarningRecord]) {
                "[Aviso] $($item.Message)"
            }
            else { $execucao = $item }
        })
        if ($null -eq $execucao) { throw "Nenhum resultado retornado pela coleta." }

        $linhasAvisos = @()
        if ($avisos.Count -gt 0) {
            $linhasAvisos = @(Format-SystemSection "ERROS E LIMITAÇÕES") + $avisos
        }

        $linhas = @(New-SystemReport -Run $execucao -Compact:($Mode -eq "Completo"))
        $linhas += $linhasAvisos
        Show-SystemReport -Lines $linhas
    }
    catch {
        Write-Host "[Diagnóstico] Falha durante a execução ($($_.Exception.GetType().Name))." -ForegroundColor Red
        return
    }
    finally {
        $ProgressPreference = $progressoAnterior
    }

    $resposta = Read-Host "`nDeseja salvar o relatório? (S/N)"
    if ("$resposta".Trim() -in @("S", "Sim")) {
        try {
            # Reutiliza os objetos coletados para gerar o relatório completo.
            $linhasDetalhadas = @(New-SystemReport -Run $execucao) + $linhasAvisos
            $caminho = Export-SystemReport -Lines $linhasDetalhadas
            Write-Host "[Relatório] Salvo com sucesso." -ForegroundColor Green
            Write-Host "Arquivo: $caminho"
        }
        catch {
            Write-Host "[Relatório] Falha ao gerar o relatório." -ForegroundColor Red
            Write-Host "[Operação] $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    else { Write-Host "[Relatório] Exportação cancelada." -ForegroundColor Gray }
}

# -------------------- Menu principal --------------------

function Show-SystemMenu {
    do {
        Clear-Host
        Write-Host ("=" * 56) -ForegroundColor Cyan
        Write-Host "DIAGNÓSTICO DE SISTEMA" -ForegroundColor Cyan
        Write-Host ("=" * 56) -ForegroundColor Cyan
        Write-Host ""
        Write-Host "[1] Executar diagnóstico completo"
        Write-Host "[2] Inventário do sistema"
        Write-Host "[3] Diagnóstico de desempenho"
        Write-Host "[4] Diagnóstico de processos"
        Write-Host "[5] Diagnóstico de serviços"
        Write-Host "[6] Análise de eventos"
        Write-Host "[0] Sair"

        $opcao = Read-Host "`nEscolha uma opção"
        switch ($opcao) {
            "1" { Invoke-SystemDiagnostics -Mode "Completo" }
            "2" { Invoke-SystemDiagnostics -Mode "Inventário" }
            "3" { Invoke-SystemDiagnostics -Mode "Desempenho" }
            "4" { Invoke-SystemDiagnostics -Mode "Processos" }
            "5" { Invoke-SystemDiagnostics -Mode "Serviços" }
            "6" { Invoke-SystemDiagnostics -Mode "Eventos" }
            "0" { Write-Host "Encerrando a ferramenta..." }
            default { Write-Host "Opção inválida." -ForegroundColor Red }
        }
        if ($opcao -ne "0") {
            Write-Host "`nPressione Enter para retornar ao menu... " -NoNewline
            Read-Host | Out-Null
        }
    } while ($opcao -ne "0")
}

# Dot-sourcing disponibiliza as funções sem abrir o menu.
if ($MyInvocation.InvocationName -ne '.') {
    Show-SystemMenu
}
