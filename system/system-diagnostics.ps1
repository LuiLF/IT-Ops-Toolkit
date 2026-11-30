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