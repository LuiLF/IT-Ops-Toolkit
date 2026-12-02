# Testes automatizados do System Diagnostics (Pester 5).
# Executar no Windows PowerShell 5.1. Não abre o menu nem modifica serviços.
BeforeAll {
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'system-diagnostics.ps1')
}

Describe 'Inventário e consultas CIM' {
    It 'Não retorna dados quando a consulta CIM falha' {
        Mock Get-CimInstance { throw 'Falha simulada' }
        @(Get-InventoryCimData -ClassName Win32_OperatingSystem).Count | Should -Be 0
    }
    It 'Não confunde capacidade ausente com zero' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ Capacity = $null } }
        $resultado = Get-MemoryInventory -SistemaOperacional $null
        ($null -eq $resultado.InstalledGiB) | Should -BeTrue
    }
    It 'Calcula memória instalada, utilizável e reservada' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ Capacity = 8GB }; [PSCustomObject]@{ Capacity = 8GB } }
        $resultado = Get-MemoryInventory -SistemaOperacional ([PSCustomObject]@{ TotalVisibleMemorySize = 14MB })
        $resultado.InstalledGiB | Should -Be 16
        $resultado.UsableGiB | Should -Be 14
        $resultado.ReservedGiB | Should -Be 2
    }
    It 'Não calcula uptime para uma inicialização futura' {
        $resultado = Get-UptimeInventory -SistemaOperacional ([PSCustomObject]@{ LastBootUpTime = (Get-Date).AddDays(1) })
        ($null -eq $resultado.UptimeHours) | Should -BeTrue
    }
}

Describe 'Coleta de desempenho' {
    It 'Preserva amostra válida de CPU igual a zero' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ PercentProcessorTime = 0 } }
        Mock Start-Sleep {}
        $resultado = Get-CpuPerformance -SampleCount 3
        $resultado.SampleCount | Should -Be 3
        $resultado.AveragePercent | Should -Be 0
        Should -Invoke Start-Sleep -Times 2 -Exactly -Scope It
    }
    It 'Descarta amostras inválidas de CPU' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ PercentProcessorTime = 101 } }
        $resultado = Get-CpuPerformance -SampleCount 1
        $resultado.SampleCount | Should -Be 0
        ($null -eq $resultado.AveragePercent) | Should -BeTrue
    }
    It 'Não calcula ocupação com espaço livre maior que a capacidade' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ DeviceID = 'C:'; Size = 100GB; FreeSpace = 110GB } }
        $resultado = Get-StoragePerformance
        ($null -eq $resultado.UsedPercent) | Should -BeTrue
    }
    It 'Não calcula uso de RAM com memória livre inválida' {
        Mock Get-InventoryCimData { [PSCustomObject]@{ TotalVisibleMemorySize = 100; FreePhysicalMemory = 101 } }
        ($null -eq (Get-MemoryPerformance).UsedPercent) | Should -BeTrue
    }
}

Describe 'Regras de desempenho' {
    It 'CPU média <media> e máxima <maxima> com <amostras> amostras retorna <esperado>' -TestCases @(
        @{ media=0; maxima=0; amostras=5; esperado='OK' }
        @{ media=79.999; maxima=90; amostras=5; esperado='OK' }
        @{ media=80; maxima=90; amostras=5; esperado='Warning' }
        @{ media=95; maxima=99; amostras=5; esperado='Problem' }
        @{ media=30; maxima=99; amostras=5; esperado='OK' }
        @{ media=95; maxima=99; amostras=4; esperado='Unknown' }
        @{ media=101; maxima=101; amostras=5; esperado='Unknown' }
        @{ media=40; maxima=30; amostras=5; esperado='Unknown' }
    ) {
        param($media, $maxima, $amostras, $esperado)
        $cpu = [PSCustomObject]@{ AveragePercent=$media; MaximumPercent=$maxima; SampleCount=$amostras; RequestedSamples=5 }
        $resultado = Get-PerformanceAssessment -Cpu $cpu | Where-Object Check -eq 'CPU'
        $resultado.Status | Should -Be $esperado
    }
    It 'Pico isolado mantém uma recomendação contextual' {
        $cpu = [PSCustomObject]@{ AveragePercent=30; MaximumPercent=98; SampleCount=5; RequestedSamples=5 }
        $resultado = Get-PerformanceAssessment -Cpu $cpu | Where-Object Check -eq 'CPU'
        $resultado.Status | Should -Be 'OK'
        $resultado.Recommendation | Should -Match 'lentidão'
    }
    It 'RAM <uso>% com <livre> GiB disponíveis retorna <esperado>' -TestCases @(
        @{ uso=79.999; livre=2; esperado='OK' }
        @{ uso=80; livre=2; esperado='Warning' }
        @{ uso=89.997; livre=3; esperado='Warning' }
        @{ uso=90; livre=2; esperado='Problem' }
        @{ uso=50; livre=0.9; esperado='Warning' }
        @{ uso=50; livre=0.4; esperado='Problem' }
        @{ uso=50; livre=$null; esperado='Unknown' }
    ) {
        param($uso, $livre, $esperado)
        $memoria = [PSCustomObject]@{ UsedPercent=$uso; AvailableGiB=$livre }
        (Get-PerformanceAssessment -Memory $memoria | Where-Object Check -eq 'Memory').Status | Should -Be $esperado
    }
    It 'Disco <uso>% com <livre> GiB livres retorna <esperado>' -TestCases @(
        @{ uso=84.999; livre=20; esperado='OK' }
        @{ uso=85; livre=20; esperado='Warning' }
        @{ uso=94.998; livre=20; esperado='Warning' }
        @{ uso=95; livre=20; esperado='Problem' }
        @{ uso=50; livre=9; esperado='Warning' }
        @{ uso=50; livre=4; esperado='Problem' }
        @{ uso=-1; livre=20; esperado='Unknown' }
    ) {
        param($uso, $livre, $esperado)
        $disco = [PSCustomObject]@{ Drive='C:'; UsedPercent=$uso; FreeGiB=$livre }
        (Get-PerformanceAssessment -Storage @($disco) | Where-Object Check -eq 'Storage C:').Status | Should -Be $esperado
    }
}

Describe 'Diagnóstico de processos' {
    BeforeEach {
        $script:segundaAmostra = $false
        Mock Start-Sleep { $script:segundaAmostra = $true }
    }
    It 'Calcula CPU normalizada e mantém zero como medição válida' {
        Mock Get-ProcessSnapshot {
            $tempo = 0; $cpu = 10
            if ($script:segundaAmostra) { $tempo = 2; $cpu = 11 }
            [PSCustomObject]@{ Name='A'; PID=10; StartTime=[datetime]'2026-01-01'; CpuSeconds=$cpu; SampleTimeSeconds=$tempo; WorkingSetBytes=10MB; PrivateMemoryBytes=5MB }
            [PSCustomObject]@{ Name='B'; PID=11; StartTime=[datetime]'2026-01-01'; CpuSeconds=5; SampleTimeSeconds=$tempo; WorkingSetBytes=20MB; PrivateMemoryBytes=5MB }
        }
        $r = Get-ProcessPerformance
        $r.ValidCpuCount | Should -Be 2
        $r.TopCpu[0].PID | Should -Be 10
        $r.TopCpu[0].CpuPercent | Should -Be (100 / (2 * [Environment]::ProcessorCount))
        $r.TopCpu[1].CpuPercent | Should -Be 0
        $r.TopMemory[0].PID | Should -Be 11
    }
    It 'Descarta PID reutilizado sem perder a memória disponível' {
        Mock Get-ProcessSnapshot {
            $inicio = [datetime]'2026-01-01'; $tempo=0
            if ($script:segundaAmostra) { $inicio = $inicio.AddDays(1); $tempo=2 }
            [PSCustomObject]@{ Name='A'; PID=10; StartTime=$inicio; CpuSeconds=5; SampleTimeSeconds=$tempo; WorkingSetBytes=10MB; PrivateMemoryBytes=5MB }
        }
        $r = Get-ProcessPerformance
        $r.ValidCpuCount | Should -Be 0
        $r.ValidMemoryCount | Should -Be 1
        ($null -eq $r.TopMemory[0].CpuPercent) | Should -BeTrue
    }
    It 'Não compara processos novos ou encerrados' {
        Mock Get-ProcessSnapshot {
            $identificador=10; $tempo=0
            if ($script:segundaAmostra) { $identificador=11; $tempo=2 }
            [PSCustomObject]@{ Name='A'; PID=$identificador; StartTime=[datetime]'2026-01-01'; CpuSeconds=5; SampleTimeSeconds=$tempo; WorkingSetBytes=10MB; PrivateMemoryBytes=5MB }
        }
        $r = Get-ProcessPerformance
        $r.ValidCpuCount | Should -Be 0
        $r.TopMemory[0].PID | Should -Be 11
    }
    It 'Não transforma CPU ou horário de início indisponíveis em zero' {
        Mock Get-ProcessSnapshot {
            $tempo=0
            if ($script:segundaAmostra) { $tempo=2 }
            [PSCustomObject]@{ Name='A'; PID=10; StartTime=$null; CpuSeconds=$null; SampleTimeSeconds=$tempo; WorkingSetBytes=10MB; PrivateMemoryBytes=$null }
        }
        $r = Get-ProcessPerformance
        $r.ValidCpuCount | Should -Be 0
        $r.ValidMemoryCount | Should -Be 1
        ($null -eq $r.TopMemory[0].PrivateMemoryMiB) | Should -BeTrue
    }
    It 'Descarta delta de CPU negativo' {
        Mock Get-ProcessSnapshot {
            $tempo=0; $cpu=10
            if ($script:segundaAmostra) { $tempo=2; $cpu=9 }
            [PSCustomObject]@{ Name='A'; PID=10; StartTime=[datetime]'2026-01-01'; CpuSeconds=$cpu; SampleTimeSeconds=$tempo; WorkingSetBytes=10MB; PrivateMemoryBytes=5MB }
        }
        (Get-ProcessPerformance).ValidCpuCount | Should -Be 0
    }
}

Describe 'Diagnóstico de serviços' {
    It '<nome> em estado <estado> e modo <modo> retorna <esperado>' -TestCases @(
        @{ nome='RpcSs'; criticidade='Essential'; encontrado=$true; estado='Running'; modo='Auto'; esperado='OK' }
        @{ nome='RpcSs'; criticidade='Essential'; encontrado=$true; estado='Stopped'; modo='Auto'; esperado='Problem' }
        @{ nome='BFE'; criticidade='Essential'; encontrado=$true; estado='Running'; modo='Disabled'; esperado='Problem' }
        @{ nome='Spooler'; criticidade='Contextual'; encontrado=$true; estado='Stopped'; modo='Manual'; esperado='Warning' }
        @{ nome='Audiosrv'; criticidade='Contextual'; encontrado=$true; estado='Paused'; modo='Auto'; esperado='Warning' }
        @{ nome='BITS'; criticidade='OnDemand'; encontrado=$true; estado='Stopped'; modo='Manual'; esperado='OK' }
        @{ nome='BITS'; criticidade='OnDemand'; encontrado=$true; estado='Stopped'; modo='Auto'; esperado='Warning' }
        @{ nome='BITS'; criticidade='OnDemand'; encontrado=$true; estado='Stopped'; modo='Disabled'; esperado='Warning' }
        @{ nome='Dhcp'; criticidade='Contextual'; encontrado=$true; estado='Start Pending'; modo='Auto'; esperado='Unknown' }
        @{ nome='Winmgmt'; criticidade='Essential'; encontrado=$false; estado=$null; modo=$null; esperado='Unknown' }
        @{ nome='Dhcp'; criticidade='Contextual'; encontrado=$true; estado='Running'; modo='Unexpected'; esperado='Unknown' }
    ) {
        param($nome, $criticidade, $encontrado, $estado, $modo, $esperado)
        $servico = [PSCustomObject]@{ Name=$nome; Criticality=$criticidade; Found=$encontrado; State=$estado; StartMode=$modo }
        (Get-ServiceAssessment -Services @($servico)).Status | Should -Be $esperado
    }
    It 'Preserva os 12 serviços mesmo quando a consulta falha' {
        Mock Get-InventoryCimData {}
        $r = @(Get-ServiceInventory)
        $r.Count | Should -Be 12
        @($r | Where-Object Found).Count | Should -Be 0
    }
}

Describe 'Coleta e interpretação de eventos' {
    It 'Consulta os dois logs e informa que o limite foi atingido' {
        Mock Get-WinEvent { [PSCustomObject]@{ Id=7; ProviderName='disk'; Level=2 } }
        $r = @(Get-EventInventory -Hours 24 -MaxEvents 1)
        $r.Count | Should -Be 2
        @($r | Where-Object LimitReached).Count | Should -Be 2
        Should -Invoke Get-WinEvent -Times 2 -Exactly -Scope It -ParameterFilter { $MaxEvents -eq 1 -and $FilterHashtable.Level.Count -eq 3 }
    }
    It 'Não confunde acesso negado com ausência de eventos' {
        Mock Get-WinEvent { throw [System.UnauthorizedAccessException]::new('Acesso negado simulado') }
        $r = @(Get-EventInventory)
        @($r | Where-Object QuerySucceeded).Count | Should -Be 0
        @($r | Where-Object { $_.ErrorId }).Count | Should -Be 2
    }
    It 'Reconhece ausência de correspondências em registro legível' {
        Mock Get-WinEvent { [PSCustomObject]@{ RecordCount=1 } } -ParameterFilter { $ListLog }
        Mock Get-WinEvent { [PSCustomObject]@{ Id=100 } } -ParameterFilter { $LogName }
        Mock Get-WinEvent {
            throw [System.Management.Automation.ErrorRecord]::new([System.Exception]::new('Nenhum evento'), 'NoMatchingEventsFound', [System.Management.Automation.ErrorCategory]::ObjectNotFound, $null)
        } -ParameterFilter { $FilterHashtable }
        $r = @(Get-EventInventory)
        @($r | Where-Object QuerySucceeded).Count | Should -Be 2
        @($r | Where-Object { $_.EventCount -eq 0 }).Count | Should -Be 2
    }
    It 'Agrupa por provedor e ID, preservando severidade e horário' {
        $eventos = @(foreach ($i in 1..3) {
            [PSCustomObject]@{ ProviderName='disk'; Id=7; Level=2; TimeCreated=([datetime]'2026-01-01').AddMinutes($i); Message="Evento $i" }
        })
        $eventos += [PSCustomObject]@{ ProviderName='Outro'; Id=7; Level=3; TimeCreated=[datetime]'2026-01-01'; Message='Outro evento' }
        $r = @(Get-EventGroups -Inventory @([PSCustomObject]@{ LogName='System'; QuerySucceeded=$true; Events=$eventos }))
        $r.Count | Should -Be 2
        $r[0].Count | Should -Be 3
        $r[0].Recurring | Should -BeTrue
        $r[0].Message | Should -Be 'Evento 3'
        $r[0].FirstOccurrence | Should -Be ([datetime]'2026-01-01T00:01:00')
        $r[1].Recurring | Should -BeFalse
    }
    It 'Provedor <provedor> e ID <id> retornam <esperado>' -TestCases @(
        @{ provedor='disk'; id=7; esperado='Problem' }
        @{ provedor='Microsoft-Windows-Ntfs'; id=55; esperado='Problem' }
        @{ provedor='Outro'; id=7; esperado='Warning' }
        @{ provedor='Microsoft-Windows-DistributedCOM'; id=10016; esperado='Warning' }
        @{ provedor='Microsoft-Windows-Time-Service'; id=134; esperado='Warning' }
    ) {
        param($provedor, $id, $esperado)
        $grupo = [PSCustomObject]@{ LogName='System'; ProviderName=$provedor; EventId=$id; Level=2; Count=3; Recurring=$true }
        $r = Get-EventAssessment -Inventory @() -Groups @($grupo)
        $r.Status | Should -Be $esperado
        $r.Message | Should -Match '3 ocorrências'
    }
    It 'Cobertura com sucesso=<sucesso>, limite=<limite> retorna <esperado>' -TestCases @(
        @{ sucesso=$true; limite=$false; quantidade=0; esperado='OK' }
        @{ sucesso=$false; limite=$false; quantidade=0; esperado='Unknown' }
        @{ sucesso=$true; limite=$true; quantidade=500; esperado='Warning' }
    ) {
        param($sucesso, $limite, $quantidade, $esperado)
        $registro = [PSCustomObject]@{ LogName='System'; QuerySucceeded=$sucesso; EventCount=$quantidade; LimitReached=$limite }
        (Get-EventAssessment -Inventory @($registro) -Groups @()).Status | Should -Be $esperado
    }
}

Describe 'Integração e correlações' {
    It 'Prioriza Problem sem perder os demais status' {
        $a = @(foreach ($s in @('OK','Warning','Problem','Unknown')) { [PSCustomObject]@{ Status=$s } })
        $r = Get-SystemDiagnosticSummary -Assessment $a
        $r.OverallStatus | Should -Be 'Problem'
        $r.Total | Should -Be 4
        $r.Unknown | Should -Be 1
    }
    It 'Não classifica ausência de avaliações como OK' {
        (Get-SystemDiagnosticSummary -Assessment @()).OverallStatus | Should -Be 'Unknown'
    }
    It 'Preserva uma classificação inesperada como Unknown no resumo' {
        (Get-SystemDiagnosticSummary -Assessment @([PSCustomObject]@{Status='Outro'})).Unknown | Should -Be 1
    }
    It 'Não cria correlação de CPU sem consumo registrado' {
        $a = [PSCustomObject]@{ Category='Performance'; Check='CPU'; Status='Warning' }
        $p = [PSCustomObject]@{ TopCpu=@([PSCustomObject]@{ CpuPercent=0 }) }
        @(Get-SystemCorrelations -Assessment @($a) -Processes $p).Count | Should -Be 0
    }
    It 'Relaciona falhas de disco e ocupação normal sem afirmar causalidade' {
        $a = @(
            [PSCustomObject]@{ Category='Performance'; Check='Storage C:'; Status='OK' }
            [PSCustomObject]@{ Category='Events'; Status='Problem'; Data=[PSCustomObject]@{ ProviderName='disk'; EventId=7 } }
        )
        $r = Get-SystemCorrelations -Assessment $a
        $r.Check | Should -Be 'Ocupação e integridade do armazenamento'
        $r.Recommendation | Should -Match 'Não foi confirmado'
    }
    It 'Consolida inventário incompleto e status inesperado sem esconder falhas' {
        Mock Get-SystemInventory { [PSCustomObject]@{ OperatingSystem=$null; Processor=@(); Memory=$null; Storage=@(); Uptime=$null } }
        Mock Get-SystemPerformance { [PSCustomObject]@{ Assessment=@([PSCustomObject]@{Category='Performance'; Check='CPU'; Status='Outro'}) } }
        Mock Get-ProcessPerformance { [PSCustomObject]@{ ValidCpuCount=0; ValidMemoryCount=0 } }
        Mock Get-SystemServices { [PSCustomObject]@{ Assessment=@() } }
        Mock Get-SystemEvents { [PSCustomObject]@{ Assessment=@() } }
        $r = Get-SystemDiagnostics
        $r.Summary.OverallStatus | Should -Be 'Unknown'
        $r.Summary.Unknown | Should -Be 3
        @($r.Assessment | Where-Object Check -eq 'Inventory coverage').Count | Should -Be 1
        @($r.Assessment | Where-Object Check -eq 'CPU').Count | Should -Be 1
    }
}

Describe 'Apresentação e relatórios' {
    It 'Exibe valores ausentes como indeterminados e zero como zero' {
        Format-SystemValue -Value $null | Should -Be 'Indeterminado'
        Format-SystemValue -Value 0 | Should -Be '0'
    }
    It 'Prioriza a recomendação de backup na conclusão' {
        $a = [PSCustomObject]@{ Category='Events'; Check='System | disk | 7'; Status='Problem'; Recommendation='Priorize o backup.' }
        $dados = [PSCustomObject]@{ Assessment=@($a); Summary=(Get-SystemDiagnosticSummary -Assessment @($a)); Processes=[PSCustomObject]@{ValidCpuCount=1; ProcessCount=1} }
        (Format-SystemConclusion -Data $dados) -join "`n" | Should -Match 'Priorize o backup'
    }
    It 'Exporta relatório com linhas vazias sem perder conteúdo (regressão)' {
        $pasta = Join-Path $TestDrive 'reports'
        $caminho = Export-SystemReport -Directory $pasta -Lines @('Início', '', 'Fim')
        $caminho | Should -Exist
        $linhas = @(Get-Content -LiteralPath $caminho -Encoding UTF8)
        $linhas.Count | Should -Be 3
        $linhas[1] | Should -Be ''
        $linhas[2] | Should -Be 'Fim'
    }
    It 'Não sobrescreve um relatório existente com o mesmo nome' {
        Mock Get-Date { '20261201_200000_000' } -ParameterFilter { $Format -eq 'yyyyMMdd_HHmmss_fff' }
        $pasta = Join-Path $TestDrive 'colisao'
        $caminho = Export-SystemReport -Directory $pasta -Lines @('Original')
        { Export-SystemReport -Directory $pasta -Lines @('Novo') } | Should -Throw
        (Get-Content -LiteralPath $caminho) | Should -Be 'Original'
    }
    It 'Propaga falha de escrita para o tratamento de erro da interface' {
        Mock Out-File { throw 'Falha de escrita simulada' }
        { Export-SystemReport -Directory $TestDrive -Lines @('Teste') } | Should -Throw
    }
}
