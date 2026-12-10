# System Health Monitor 2.2 - Windows
# Read-only terminal dashboard. Press Q to quit.

$ErrorActionPreference = 'SilentlyContinue'
$RefreshSeconds = 2

function Get-FirstNumber([string]$Text, [string]$Pattern) {
    $match = [regex]::Match($Text, $Pattern)
    if ($match.Success) { return $match.Groups[1].Value }
    return $null
}

function Get-WifiInfo {
    $text = (netsh wlan show interfaces 2>$null | Out-String)
    $ssid = Get-FirstNumber $text '(?m)^\s*SSID\s*:\s*(.+)$'
    if ($ssid) { $ssid = $ssid.Trim() }
    $signal = Get-FirstNumber $text '(?m)^\s*Signal\s*:\s*(\d+)%'
    $channel = Get-FirstNumber $text '(?m)^\s*Channel\s*:\s*(\d+)'
    $band = 'N/A'
    if ($channel) {
        $ch = [int]$channel
        if ($ch -ge 1 -and $ch -le 14) { $band = '2.4GHz' }
        elseif ($ch -ge 32 -and $ch -le 177) { $band = '5GHz' }
        elseif ($ch -ge 1) { $band = '6GHz / unknown' }
    }
    if (-not $ssid -or $ssid -eq '<not connected>') { return 'Disconnected' }
    $signalText = if ($signal) { "$signal%" } else { 'signal N/A' }
    $bandText = if ($band -ne 'N/A') { $band } else { 'band N/A' }
    return "$ssid ($bandText, $signalText)"
}

function Get-NetworkLatency {
    $pingOutput = ping.exe -n 3 -w 700 8.8.8.8 2>$null | Out-String
    $times = [regex]::Matches($pingOutput, 'time[=<](\d+)\s*ms') | ForEach-Object { [int]$_.Groups[1].Value }
    $received = $times.Count
    $loss = [math]::Round((3 - $received) / 3 * 100)
    if ($received -gt 0) {
        $avg = [math]::Round(($times | Measure-Object -Average).Average)
        return "$avg ms ($loss% loss)"
    }
    return "Unavailable (100% loss)"
}

function Get-BatteryInfo {
    $battery = Get-CimInstance -ClassName Win32_Battery
    if (-not $battery) { return 'Not detected' }
    $status = if ($battery.BatteryStatus -eq 2) { 'AC power' } elseif ($battery.BatteryStatus -eq 1) { 'Discharging' } else { 'Power status N/A' }
    $percent = if ($null -ne $battery.EstimatedChargeRemaining) { "$($battery.EstimatedChargeRemaining)%" } else { 'N/A' }
    $health = 'N/A'
    try {
        $full = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity | Measure-Object -Property FullChargedCapacity -Sum).Sum
        $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData | Measure-Object -Property DesignedCapacity -Sum).Sum
        if ($full -gt 0 -and $design -gt 0) { $health = "$( [math]::Round(($full / $design) * 100) )% capacity" }
    } catch {}
    return "$percent ($status) | Health: $health"
}

function Get-TemperatureInfo {
    # Windows does not expose CPU/GPU temperatures consistently. If LibreHardwareMonitor
    # is running with its WMI/LibreHardwareMonitor namespace enabled, use its sensor data.
    $cpu = $null; $gpu = $null
    try {
        $sensors = Get-CimInstance -Namespace root\LibreHardwareMonitor -ClassName Sensor
        foreach ($sensor in $sensors) {
            if ($sensor.SensorType -eq 'Temperature') {
                if (-not $cpu -and $sensor.Name -match 'CPU Package|CPU Core Max|Core Average') { $cpu = [math]::Round($sensor.Value) }
                if (-not $gpu -and $sensor.Name -match 'GPU Core|GPU Temperature') { $gpu = [math]::Round($sensor.Value) }
            }
        }
    } catch {}
    if ($null -eq $cpu -and $null -eq $gpu) { return 'N/A (hardware sensor support unavailable)' }
    $cpuText = if ($null -ne $cpu) { "$cpu°C" } else { 'N/A' }
    $gpuText = if ($null -ne $gpu) { "$gpu°C" } else { 'N/A' }
    return "CPU $cpuText / GPU $gpuText"
}

function Get-ProcessCpuSnapshot {
    $snapshot = @{}
    foreach ($p in (Get-Process)) {
        try { $snapshot[$p.Id] = [double]$p.CPU } catch {}
    }
    return $snapshot
}

function Get-TopCpuProcesses($Before, $After, [double]$Elapsed) {
    $items = foreach ($p in (Get-Process)) {
        try {
            if ($Before.ContainsKey($p.Id) -and $null -ne $p.CPU) {
                $delta = [double]$p.CPU - [double]$Before[$p.Id]
                if ($delta -ge 0) {
                    [pscustomobject]@{ Name=$p.ProcessName; CPU=[math]::Round(($delta / $Elapsed) * 100, 1) }
                }
            }
        } catch {}
    }
    $top = @($items | Sort-Object CPU -Descending | Select-Object -First 5)
    if ($top.Count -eq 0) { return 'Collecting process data...' }
    return (($top | ForEach-Object { "$($_.Name) $($_.CPU)%" }) -join ' | ')
}

function Get-HealthStatus([double]$Cpu, [double]$Ram, [double]$Disk) {
    if ($Cpu -ge 90 -or $Ram -ge 95 -or $Disk -ge 95) { return 'CRITICAL' }
    if ($Cpu -ge 75 -or $Ram -ge 85 -or $Disk -ge 85) { return 'WARNING' }
    return 'HEALTHY'
}

$previousCpu = Get-ProcessCpuSnapshot
$lastSample = Get-Date
$script:UserRequestedExit = $false

try {
    while ($true) {
        $now = Get-Date
        $elapsed = [math]::Max([double]1.0, [double](($now - $lastSample).TotalSeconds))
        $cpu = 0.0
        try { $cpu = [math]::Round((Get-Counter '\Processor(_Total)\% Processor Time').CounterSamples[0].CookedValue, 1) } catch {}

        $os = Get-CimInstance Win32_OperatingSystem
        $computer = Get-CimInstance Win32_ComputerSystem
        $ramTotal = [double]$computer.TotalPhysicalMemory
        $ramFree = [double]$os.FreePhysicalMemory * 1KB
        $ramUsed = [math]::Max([double]0.0, [double]($ramTotal - $ramFree))
        $ramPct = if ($ramTotal -gt 0) { [math]::Round(($ramUsed / $ramTotal) * 100, 1) } else { 0 }
        $ramUsedGB = [math]::Round($ramUsed / 1GB, 1)
        $ramTotalGB = [math]::Round($ramTotal / 1GB, 1)
        $ramAvailGB = [math]::Round($ramFree / 1GB, 1)

        $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
        $diskUsedGB = [math]::Round(($disk.Size - $disk.FreeSpace) / 1GB, 1)
        $diskTotalGB = [math]::Round($disk.Size / 1GB, 1)
        $diskFreeGB = [math]::Round($disk.FreeSpace / 1GB, 1)
        $diskPct = if ($disk.Size -gt 0) { [math]::Round((($disk.Size - $disk.FreeSpace) / $disk.Size) * 100, 1) } else { 0 }

        $page = Get-CimInstance Win32_PageFileUsage | Measure-Object -Property CurrentUsage -Sum
        $pageUsed = if ($page.Sum) { [math]::Round($page.Sum, 0) } else { 0 }
        $pageTotal = Get-CimInstance Win32_PageFileSetting | Measure-Object -Property MaximumSize -Sum
        $pageTotalMB = if ($pageTotal.Sum) { [math]::Round($pageTotal.Sum, 0) } else { 'N/A' }

        $wifi = Get-WifiInfo
        $latency = Get-NetworkLatency
        $battery = Get-BatteryInfo
        $temperature = Get-TemperatureInfo
        $processes = @(Get-Process)
        $topRam = @($processes | Sort-Object WorkingSet64 -Descending | Select-Object -First 5 | ForEach-Object { "$($_.ProcessName) $([math]::Round($_.WorkingSet64 / 1MB)) MB" }) -join ' | '
        $afterCpu = Get-ProcessCpuSnapshot
        $topCpu = Get-TopCpuProcesses $previousCpu $afterCpu $elapsed
        $abnormal = @($processes | Where-Object { $_.Responding -eq $false }).Count
        $uptime = (New-TimeSpan -Start $os.LastBootUpTime -End $now)
        $uptimeText = '{0}d {1}h {2}m' -f [math]::Floor($uptime.TotalDays), $uptime.Hours, $uptime.Minutes
        $health = Get-HealthStatus $cpu $ramPct $diskPct

        Clear-Host
        Write-Host '===============================================================' -ForegroundColor DarkGray
        Write-Host '                 SYSTEM HEALTH MONITOR 2.2' -ForegroundColor Cyan
        Write-Host '===============================================================' -ForegroundColor DarkGray
        Write-Host (" Host       : {0}" -f $env:COMPUTERNAME)
        Write-Host (" System     : {0} (Build {1})" -f $os.Caption, $os.BuildNumber)
        Write-Host (" Date/Time  : {0}" -f $now.ToString('yyyy-MM-dd HH:mm:ss'))
        Write-Host (" Uptime     : {0}" -f $uptimeText)
        $healthColor = if ($health -eq 'HEALTHY') { 'Green' } elseif ($health -eq 'WARNING') { 'Yellow' } else { 'Red' }
        Write-Host (" Overall    : {0}" -f $health) -ForegroundColor $healthColor
        Write-Host ''
        Write-Host ' SYSTEM PERFORMANCE' -ForegroundColor Cyan
        Write-Host '---------------------------------------------------------------' -ForegroundColor DarkGray
        $cpuColor = if ($cpu -ge 90) {'Red'} elseif ($cpu -ge 75) {'Yellow'} else {'Green'}
        $ramColor = if ($ramPct -ge 95) {'Red'} elseif ($ramPct -ge 85) {'Yellow'} else {'Green'}
        $diskColor = if ($diskPct -ge 95) {'Red'} elseif ($diskPct -ge 85) {'Yellow'} else {'Green'}
        Write-Host (" CPU Usage  : {0}%" -f $cpu) -ForegroundColor $cpuColor
        Write-Host (" RAM        : {0} / {1} GB used ({2}%), {3} GB available" -f $ramUsedGB,$ramTotalGB,$ramPct,$ramAvailGB) -ForegroundColor $ramColor
        Write-Host (" Page file  : {0} MB used / {1} MB configured" -f $pageUsed,$pageTotalMB)
        Write-Host (" Disk (C:)  : {0} / {1} GB used ({2}%), {3} GB available" -f $diskUsedGB,$diskTotalGB,$diskPct,$diskFreeGB) -ForegroundColor $diskColor
        Write-Host (" System Temp: {0}" -f $temperature)
        Write-Host (" Battery    : {0}" -f $battery)
        Write-Host ''
        Write-Host ' NETWORK' -ForegroundColor Cyan
        Write-Host '---------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host (" Wi-Fi      : {0}" -f $wifi)
        Write-Host (" Latency    : {0}" -f $latency)
        Write-Host ''
        Write-Host ' PROCESSES' -ForegroundColor Cyan
        Write-Host '---------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host (" Running    : {0}" -f $processes.Count)
        Write-Host (" Unresponsive: {0}" -f $abnormal)
        Write-Host (" Top RAM    : {0}" -f $topRam)
        Write-Host (" Top CPU    : {0}" -f $topCpu)
        Write-Host ''
        Write-Host '---------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host ' Live monitoring active | Refresh: 2 seconds | Press Q to quit' -ForegroundColor Yellow

        $previousCpu = $afterCpu
        $lastSample = $now
        for ($i = 0; $i -lt ($RefreshSeconds * 10); $i++) {
            # Use the PowerShell host keyboard interface. It is more reliable when
            # the script is launched from CMD with powershell.exe -File.
            try {
                if ($Host.UI.RawUI.KeyAvailable) {
                    $key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
                    if ($key.Character -match '[qQ]' -or $key.VirtualKeyCode -eq 81) {
                        $script:UserRequestedExit = $true
                        break
                    }
                }
            } catch {
                # If the host cannot poll keys, keep monitoring rather than exit.
            }
            Start-Sleep -Milliseconds 100
        }
        if ($script:UserRequestedExit) { break }
    }
}
catch {
    Clear-Host
    Write-Host 'SYSTEM HEALTH MONITOR ERROR' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    Write-Host ''
    Write-Host 'The dashboard stopped because of the error shown above.'
    [void](Read-Host 'Press ENTER to close')
}
finally {
    if ($script:UserRequestedExit) {
        Clear-Host
        Write-Host 'System Health Monitor stopped.' -ForegroundColor Cyan
    }
}
