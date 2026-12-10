<#
.SYNOPSIS
    System Health Monitor for Windows (PowerShell 5.1 or 7+).

.DESCRIPTION
    Collects system information, CPU/RAM/page-file/disk usage, top processes,
    abnormal processes, drivers, failed services and network status. Compares
    them with the thresholds in config\thresholds.conf, prints a report with an
    overall status and appends a one-line summary to a log file.

    Read-only: nothing on the system is changed. Run as a normal user; a few
    checks (temperature) may show N/A unless PowerShell is run as Administrator.

    Exit codes: 0 = HEALTHY, 1 = WARNING, 2 = CRITICAL, 3 = script/usage error.

.PARAMETER Once
    Run one check and exit.

.PARAMETER Interval
    Repeat the check every N seconds (5 or more). Press Q to stop.

.PARAMETER Count
    Stop after N checks (use together with -Interval).

.PARAMETER LogFile
    Log file path. Default: health_monitor.log next to this script

.PARAMETER ConfigFile
    Optional KEY=VALUE settings file (thresholds are also built into this script)

.PARAMETER Threshold
    Override settings for this run, e.g. -Threshold @{ CPU_WARN = 50; RAM_CRIT = 95 }

.PARAMETER NoColor
    Disable colored output.

.EXAMPLE
    .\health_monitor.ps1 -Once

.EXAMPLE
    .\health_monitor.ps1 -Interval 30 -Count 10 -Threshold @{ CPU_WARN = 60 }

.NOTES
    Single file - nothing else is needed. Thresholds are set in section 1 below;
    the log is health_monitor.log next to this script (change with -LogFile).
    If scripts are blocked:  powershell -ExecutionPolicy Bypass -File .\health_monitor.ps1 -Once
    With no -Once/-Interval in an interactive console, a menu is shown.
#>
[CmdletBinding()]
param(
    [switch]$Once,
    [int]$Interval = 0,
    [int]$Count = 0,
    [string]$LogFile,
    [string]$ConfigFile,
    [hashtable]$Threshold = @{},
    [switch]$NoColor
)

$ErrorActionPreference = 'Stop'
$script:ConfigExplicit = [bool]$ConfigFile
$Version = '2.0'
if (-not $ConfigFile) { $ConfigFile = Join-Path $PSScriptRoot 'thresholds.conf' }
if (-not $LogFile)    { $LogFile    = Join-Path $PSScriptRoot 'health_monitor.log' }
$Inv = [Globalization.CultureInfo]::InvariantCulture

# -----------------------------------------------------------------------------
# 1. CONFIGURATION (defaults - overridden by thresholds.conf, then by -Threshold)
# -----------------------------------------------------------------------------
$Cfg = @{
    CPU_WARN = 70;  CPU_CRIT = 90
    RAM_WARN = 75;  RAM_CRIT = 90
    SWAP_WARN = 25; SWAP_CRIT = 60
    DISK_WARN = 80; DISK_CRIT = 95
    LOAD_WARN = 1.0; LOAD_CRIT = 2.0
    TEMP_WARN = 75; TEMP_CRIT = 90
    CPU_HOG = 80; MEM_HOG = 25; MAX_PROCS = 500; RUNAWAY_MIN_CPU = 20
    PING_TARGET = '8.8.8.8'; DNS_TEST_HOST = 'example.com'
}
$NumericKeys = @('CPU_WARN','CPU_CRIT','RAM_WARN','RAM_CRIT','SWAP_WARN','SWAP_CRIT',
                 'DISK_WARN','DISK_CRIT','LOAD_WARN','LOAD_CRIT','TEMP_WARN','TEMP_CRIT',
                 'CPU_HOG','MEM_HOG','MAX_PROCS','RUNAWAY_MIN_CPU')
$TextKeys    = @('PING_TARGET','DNS_TEST_HOST')

# Global state
$script:Issues     = New-Object System.Collections.ArrayList
$script:Overall    = 0          # 0 HEALTHY, 1 WARNING, 2 CRITICAL
$script:LastStatus = 0
$script:Streak     = @{}        # PID -> consecutive checks with high CPU
$script:UseColor   = -not $NoColor

# -----------------------------------------------------------------------------
# 2. HELPERS
# -----------------------------------------------------------------------------
function Set-Setting {
    param([string]$Key, [string]$Value)
    $Key = $Key.ToUpper()
    if ($NumericKeys -contains $Key) {
        $n = 0.0
        if ([double]::TryParse($Value, [Globalization.NumberStyles]::Float, $Inv, [ref]$n) -and $n -ge 0) {
            $Cfg[$Key] = $n
            return $true
        }
        Write-Warning "$Key must be a non-negative number (got '$Value')"
        return $false
    }
    if ($TextKeys -contains $Key) {
        if ($Value -match '^[A-Za-z0-9.:-]+$') { $Cfg[$Key] = $Value; return $true }
        Write-Warning "$Key has invalid characters: '$Value'"
        return $false
    }
    Write-Warning "Unknown setting: $Key"
    return $false
}

function Import-Config {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        if ($PSBoundParameters.ContainsKey('ConfigFile') -or $script:ConfigExplicit) {
            Write-Host "Note: config file not found ($Path) - using built-in defaults."
        }
        return
    }
    foreach ($line in Get-Content -LiteralPath $Path) {
        $text = ($line -replace '#.*$', '').Trim()
        if (-not $text) { continue }
        $parts = $text -split '=', 2
        if ($parts.Count -ne 2) { Write-Warning "Ignoring malformed line: $line"; continue }
        [void](Set-Setting -Key $parts[0].Trim() -Value $parts[1].Trim())
    }
}

function Test-Thresholds {
    foreach ($m in 'CPU','RAM','SWAP','DISK','LOAD','TEMP') {
        if ($Cfg["${m}_WARN"] -gt $Cfg["${m}_CRIT"]) {
            Write-Error "${m}_WARN ($($Cfg["${m}_WARN"])) must not be higher than ${m}_CRIT ($($Cfg["${m}_CRIT"]))"
        }
    }
}

# Run a script block; return 'N/A' if it fails (missing feature, no permission, ...)
function Invoke-Safe {
    param([scriptblock]$Block, $Default = 'N/A')
    try { $r = & $Block; if ($null -eq $r) { $Default } else { $r } } catch { $Default }
}

function Test-Number { param($Value) return ($Value -is [double] -or $Value -is [int] -or $Value -is [long] -or $Value -is [decimal]) }

function Format-Num {
    param([double]$Value, [int]$Digits = 1)
    return ([math]::Round($Value, $Digits)).ToString("F$Digits", $Inv)
}

function Format-Size {
    param([double]$Bytes)
    if ($Bytes -ge 1TB) { return "$(Format-Num ($Bytes / 1TB)) TB" }
    return "$(Format-Num ($Bytes / 1GB)) GB"
}

function Add-Issue {
    param([int]$Level, [string]$Message)
    $label = if ($Level -ge 2) { 'CRITICAL' } else { 'WARNING' }
    [void]$script:Issues.Add("${label}: $Message")
    if ($Level -gt $script:Overall) { $script:Overall = $Level }
}

# Compare a value with its thresholds. Returns 0 OK, 1 WARN, 2 CRIT, -1 not available.
function Test-Level {
    param([string]$Name, $Value, [double]$Warn, [double]$Crit, [string]$Unit = '')
    if (-not (Test-Number $Value)) { return -1 }
    $v = [double]$Value
    if ($v -ge $Crit) {
        Add-Issue 2 "$Name is $(Format-Num $v)$Unit (critical at $Crit$Unit)"; return 2
    }
    if ($v -ge $Warn) {
        Add-Issue 1 "$Name is $(Format-Num $v)$Unit (warning at $Warn$Unit)"; return 1
    }
    return 0
}

function Write-Row {
    param([string]$Label, [string]$Text, [int]$Level = -2)
    Write-Host ('  {0,-11}: {1}' -f $Label, $Text) -NoNewline
    switch ($Level) {
        0  { Write-Host '  [OK]'   -ForegroundColor Green  }
        1  { Write-Host '  [WARN]' -ForegroundColor Yellow }
        2  { Write-Host '  [CRIT]' -ForegroundColor Red    }
        -1 { Write-Host '  [N/A]' }
        default { Write-Host '' }
    }
}

# Console color wrapper that honours -NoColor
function Write-Line {
    param([string]$Text, [string]$Color = '')
    if ($script:UseColor -and $Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
}

# -----------------------------------------------------------------------------
# 3. DATA COLLECTION
# -----------------------------------------------------------------------------

# One short sampling window gives per-process CPU usage (% of ONE core, like Task Manager's per-core view).
function Get-ProcessSample {
    $before = @{}
    foreach ($p in Get-Process) {
        try { if ($null -ne $p.CPU) { $before[$p.Id] = $p.CPU } } catch { }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Seconds 1
    $procs = @(Get-Process)
    $elapsed = [math]::Max($sw.Elapsed.TotalSeconds, 0.1)
    $totalRam = (Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize * 1KB
    foreach ($p in $procs) {
        try {       # a process can exit while we are reading it - just skip it
            $cpuPct = 0.0
            if ($null -ne $p.CPU -and $before.ContainsKey($p.Id)) {
                $cpuPct = [math]::Max(0, ($p.CPU - $before[$p.Id]) / $elapsed * 100)
            }
            $responding = $true
            try { $responding = $p.Responding } catch { }
            [pscustomobject]@{
                Id = $p.Id; Name = $p.ProcessName; CpuPct = $cpuPct
                MemMB = $p.WorkingSet64 / 1MB; MemPct = $p.WorkingSet64 / $totalRam * 100
                Responding = $responding
            }
        } catch { continue }
    }
}

function Get-DriverInfo {
    $r = [ordered]@{ Ok = @(); Missing = @(); Note = '' }
    $map = @{ DISPLAY = 'GPU'; NET = 'Network'; MEDIA = 'Audio'; SCSIADAPTER = 'Storage'; HDC = 'Storage' }
    try {
        $filter = "DeviceClass='DISPLAY' OR DeviceClass='NET' OR DeviceClass='MEDIA' OR DeviceClass='SCSIADAPTER' OR DeviceClass='HDC'"
        $seen = @{}
        foreach ($d in Get-CimInstance Win32_PnPSignedDriver -Filter $filter) {
            if (-not $d.DeviceName) { continue }
            # skip virtual/software adapters to keep the list short
            if ($d.DeviceName -match 'Virtual|Miniport|WAN|Bluetooth Device|Loopback|Kernel Debug') { continue }
            $key = "$($map[$d.DeviceClass]): $($d.DeviceName)"
            if ($seen[$key]) { continue }
            $seen[$key] = $true
            $r.Ok += "$key (v$($d.DriverVersion))"
        }
    } catch { $r.Note = 'driver list unavailable' }
    try {
        # ConfigManagerErrorCode 22 = device disabled by the user (not an error)
        foreach ($d in Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0 AND ConfigManagerErrorCode <> 22') {
            $r.Missing += "$($d.Name) (error code $($d.ConfigManagerErrorCode))"
        }
    } catch { }
    return $r
}

function Get-Metrics {
    $m = [ordered]@{}
    $os = Get-CimInstance Win32_OperatingSystem
    $cores = [Environment]::ProcessorCount
    $m.Host   = [System.Net.Dns]::GetHostName()
    $m.Now    = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $m.System = "$($os.Caption), build $($os.BuildNumber)"
    $up = (Get-Date) - $os.LastBootUpTime
    $m.Uptime = '{0}d {1}h {2}m' -f $up.Days, $up.Hours, $up.Minutes
    $m.Cores  = $cores

    # CPU: formatted performance counter, falls back to LoadPercentage
    $m.Cpu = Invoke-Safe {
        [double](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
    } -Default (Invoke-Safe { [double](Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average })

    # Windows has no load average: use the processor queue length per core instead
    $m.Load = Invoke-Safe {
        [double](Get-CimInstance Win32_PerfFormattedData_PerfOS_System).ProcessorQueueLength / $cores
    }

    # RAM (values from WMI are in KB)
    $totalMB = [double]$os.TotalVisibleMemorySize / 1KB
    $freeMB  = [double]$os.FreePhysicalMemory / 1KB
    $m.RamTotal = $totalMB; $m.RamFree = $freeMB; $m.RamUsed = $totalMB - $freeMB
    $m.RamPct   = if ($totalMB -gt 0) { ($totalMB - $freeMB) / $totalMB * 100 } else { 'N/A' }

    # Page file (Windows equivalent of swap)
    $pf = Invoke-Safe { @(Get-CimInstance Win32_PageFileUsage) } -Default @()
    $pfTotal = ($pf | Measure-Object AllocatedBaseSize -Sum).Sum
    $pfUsed  = ($pf | Measure-Object CurrentUsage -Sum).Sum
    if ($pfTotal -gt 0) { $m.SwapTotal = $pfTotal; $m.SwapUsed = $pfUsed; $m.SwapPct = $pfUsed / $pfTotal * 100 }
    else { $m.SwapPct = 'N/A' }

    # Disk: system drive
    $drive = $env:SystemDrive
    $m.Drive = $drive
    try {
        $vol = Get-Volume -DriveLetter $drive.Substring(0, 1)
        $size = [double]$vol.Size; $free = [double]$vol.SizeRemaining
    } catch {
        $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$drive'"
        $size = [double]$ld.Size; $free = [double]$ld.FreeSpace
    }
    $m.DiskSize = $size; $m.DiskFree = $free; $m.DiskUsed = $size - $free
    $m.DiskPct  = if ($size -gt 0) { ($size - $free) / $size * 100 } else { 'N/A' }

    # Temperature (ACPI thermal zone, usually needs Administrator) - tenths of Kelvin
    $m.Temp = Invoke-Safe {
        $z = Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature
        [math]::Round((($z | Measure-Object CurrentTemperature -Maximum).Maximum / 10) - 273.15, 0)
    }
    if ($m.Temp -is [double] -and ($m.Temp -lt 1 -or $m.Temp -gt 150)) { $m.Temp = 'N/A' }

    # Battery
    $m.Battery = Invoke-Safe {
        $b = Get-CimInstance Win32_Battery | Select-Object -First 1
        if ($b) { "$($b.EstimatedChargeRemaining)% (" + $(if ($b.BatteryStatus -eq 2) { 'AC power' } else { 'on battery' }) + ')' }
    }

    # Network
    $m.Net = Invoke-Safe {
        if (Test-Connection -ComputerName $Cfg.PING_TARGET -Count 1 -Quiet -ErrorAction SilentlyContinue) { 'ONLINE' } else { 'OFFLINE' }
    }
    $m.Dns = 'N/A'
    if (Get-Command Resolve-DnsName -ErrorAction SilentlyContinue) {
        try { [void](Resolve-DnsName -Name $Cfg.DNS_TEST_HOST -DnsOnly -ErrorAction Stop); $m.Dns = 'OK' }
        catch { $m.Dns = 'FAILED' }
    }

    # Processes
    $sample = @(Get-ProcessSample)
    $m.ProcCount = $sample.Count
    $m.TopRam = ($sample | Sort-Object MemMB -Descending | Select-Object -First 5 |
        ForEach-Object { '{0} {1}% ({2} MB)' -f $_.Name, (Format-Num $_.MemPct), [int]$_.MemMB }) -join ' | '
    $topCpu = @($sample | Where-Object { $_.Id -ne 0 } | Sort-Object CpuPct -Descending | Select-Object -First 5)
    $m.TopCpu = ($topCpu | ForEach-Object { '{0} {1}%' -f $_.Name, (Format-Num $_.CpuPct) }) -join ' | '

    # Abnormal processes
    $abn = New-Object System.Collections.ArrayList
    foreach ($p in $sample) {
        if ($p.Id -eq 0) { continue }
        if ($p.CpuPct -ge $Cfg.CPU_HOG)  { [void]$abn.Add("CPU hog: $($p.Name) (PID $($p.Id)) uses $(Format-Num $p.CpuPct)% of one core") }
        if ($p.MemPct -ge $Cfg.MEM_HOG)  { [void]$abn.Add("memory hog: $($p.Name) (PID $($p.Id)) uses $(Format-Num $p.MemPct)% of RAM") }
        if ($p.Responding -eq $false)    { [void]$abn.Add("not responding: $($p.Name) (PID $($p.Id))") }
    }
    $newStreak = @{}
    foreach ($p in $topCpu) {
        if ($p.CpuPct -ge $Cfg.RUNAWAY_MIN_CPU) {
            $n = 1 + [int]$script:Streak[$p.Id]
            $newStreak[$p.Id] = $n
            if ($n -ge 3) { [void]$abn.Add("possible runaway: $($p.Name) (PID $($p.Id)) high CPU for $n checks in a row") }
        }
    }
    $script:Streak = $newStreak
    if ($sample.Count -gt $Cfg.MAX_PROCS) { [void]$abn.Add("too many processes: $($sample.Count) (limit $($Cfg.MAX_PROCS))") }
    $m.Abnormal = @($abn)

    # Drivers, hardware/kernel errors, failed services
    $m.Drivers = Get-DriverInfo

    # Serious hardware/driver/disk events from the last 24 hours
    $m.HwErrors = Invoke-Safe {
        $since = (Get-Date).AddHours(-24)
        $providers = 'Microsoft-Windows-Kernel-Power','disk','Ntfs','volmgr','Microsoft-Windows-WHEA-Logger','nvlddmkm','storahci','stornvme'
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = $since; ProviderName = $providers } -MaxEvents 50 -ErrorAction SilentlyContinue)
        [pscustomobject]@{ Count = $ev.Count; Last = $(if ($ev.Count) { ($ev[0].Message -split "`r?`n")[0] } else { '' }) }
    }

    # "Failed" = automatic-start service that stopped with an error code
    # (exit code 1077 = never started, 0 = stopped normally)
    try {
        $m.FailedServices = @(Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State='Stopped'" |
            Where-Object { $_.ExitCode -ne 0 -and $_.ExitCode -ne 1077 } | ForEach-Object { $_.Name })
        $m.ServicesOk = $true
    } catch {
        $m.FailedServices = @()
        $m.ServicesOk = $false
    }
    return $m
}

# -----------------------------------------------------------------------------
# 4. EVALUATION, REPORT AND LOG
# -----------------------------------------------------------------------------
function Show-Report {
    param($m, $Lv)
    $bar = '=' * 50
    Write-Host ''
    Write-Host $bar
    Write-Host '  SYSTEM HEALTH REPORT'
    Write-Host $bar
    Write-Row 'Host'      $m.Host
    Write-Row 'System'    $m.System
    Write-Row 'Date/Time' $m.Now
    Write-Row 'Uptime'    $m.Uptime
    Write-Host ''
    Write-Row 'CPU Usage' $(if (Test-Number $m.Cpu) { "$(Format-Num $m.Cpu)%" } else { 'N/A' }) $Lv.Cpu
    Write-Row 'Queue/core' $(if (Test-Number $m.Load) { "$(Format-Num $m.Load 2) per core ($($m.Cores) cores)" } else { 'N/A' }) $Lv.Load
    Write-Row 'RAM' ("{0} / {1} MB used ({2}%), {3} MB available" -f [int]$m.RamUsed, [int]$m.RamTotal, (Format-Num $m.RamPct), [int]$m.RamFree) $Lv.Ram
    if (Test-Number $m.SwapPct) {
        Write-Row 'Page file' ("{0} / {1} MB ({2}%)" -f $m.SwapUsed, $m.SwapTotal, (Format-Num $m.SwapPct)) $Lv.Swap
    } else { Write-Row 'Page file' 'none configured' }
    Write-Row "Disk ($($m.Drive))" ("{0} / {1} used ({2}%), {3} available" -f (Format-Size $m.DiskUsed), (Format-Size $m.DiskSize), (Format-Num $m.DiskPct 0), (Format-Size $m.DiskFree)) $Lv.Disk
    Write-Row 'Temp'      $(if (Test-Number $m.Temp) { "$($m.Temp) C" } else { 'N/A (needs Administrator / sensor)' }) $Lv.Temp
    Write-Row 'Battery'   $m.Battery
    Write-Row 'Internet'  "$($m.Net) (ping $($Cfg.PING_TARGET))" $Lv.Net
    Write-Row 'DNS'       "$($m.Dns) ($($Cfg.DNS_TEST_HOST))"
    Write-Host ''
    Write-Row 'Top RAM'   $m.TopRam
    Write-Row 'Top CPU'   $m.TopCpu
    Write-Row 'Processes' "$($m.ProcCount) running"
    Write-Row 'Abnormal'  $(if ($m.Abnormal.Count -eq 0) { 'none' } else { "$($m.Abnormal.Count) found (see warnings below)" })
    Write-Host ''
    $dr = $m.Drivers
    Write-Row 'Drivers' ("{0} key device(s), {1} with problems{2}" -f $dr.Ok.Count, $dr.Missing.Count, $(if ($dr.Note) { " - $($dr.Note)" } else { '' }))
    foreach ($d in $dr.Ok) { Write-Host ('  {0,-11}  {1}' -f '', $d) }
    if ($m.HwErrors -is [pscustomobject]) {
        Write-Row 'Event log' ("{0} hardware/disk error event(s) in the last 24h{1}" -f $m.HwErrors.Count, $(if ($m.HwErrors.Last) { ", last: $($m.HwErrors.Last)" } else { '' }))
    } else { Write-Row 'Event log' 'N/A' }
    if (-not $m.ServicesOk) { Write-Row 'Services' 'N/A' }
    elseif ($m.FailedServices.Count -eq 0) { Write-Row 'Services' 'no failed services' }
    else { Write-Row 'Services' ("failed: " + ($m.FailedServices -join ', ')) }
    Write-Host ''
    if ($script:Issues.Count -eq 0) { Write-Row 'Warnings' 'none' }
    else {
        Write-Host '  Warnings   :'
        foreach ($i in $script:Issues) {
            Write-Line "    ! $i" $(if ($i -like 'CRITICAL*') { 'Red' } else { 'Yellow' })
        }
    }
    $names  = 'HEALTHY', 'WARNING', 'CRITICAL'
    $colors = 'Green', 'Yellow', 'Red'
    Write-Host '  OVERALL    : ' -NoNewline
    Write-Line $names[$script:Overall] $colors[$script:Overall]
    Write-Host $bar
}

function Write-Log {
    param($m)
    $names = 'HEALTHY', 'WARNING', 'CRITICAL'
    $f = { param($v, $d = 1) if (Test-Number $v) { Format-Num $v $d } else { 'N/A' } }
    $line = '{0} | {1} | OS=Windows | CPU={2}% | LOAD={3} | RAM={4}% | SWAP={5} | DISK={6}% | TEMP={7} | NET={8} | ABNORMAL={9} | STATUS={10}' -f `
        $m.Now, $m.Host, (& $f $m.Cpu), (& $f $m.Load 2), (& $f $m.RamPct), (& $f $m.SwapPct), (& $f $m.DiskPct), `
        $(if (Test-Number $m.Temp) { "$($m.Temp)C" } else { 'N/A' }), $m.Net, $m.Abnormal.Count, $names[$script:Overall]
    $lines = @($line) + @($script:Issues | ForEach-Object { "WARN: [$($m.Now)] $_" })
    try {
        $dir = Split-Path -Parent $LogFile
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        Add-Content -LiteralPath $LogFile -Value $lines -Encoding UTF8
        Write-Host "  Logged to  : $LogFile"
    } catch {
        Write-Warning "cannot write to log file: $LogFile ($($_.Exception.Message))"
    }
}

function Invoke-Check {
    $script:Issues.Clear()
    $script:Overall = 0
    $m = Get-Metrics

    $lv = @{}
    $lv.Cpu  = Test-Level 'CPU usage'     $m.Cpu     $Cfg.CPU_WARN  $Cfg.CPU_CRIT  '%'
    $lv.Load = Test-Level 'Queue per core' $m.Load    $Cfg.LOAD_WARN $Cfg.LOAD_CRIT ''
    $lv.Ram  = Test-Level 'RAM usage'     $m.RamPct  $Cfg.RAM_WARN  $Cfg.RAM_CRIT  '%'
    $lv.Swap = Test-Level 'Page file usage' $m.SwapPct $Cfg.SWAP_WARN $Cfg.SWAP_CRIT '%'
    $lv.Disk = Test-Level "Disk usage ($($m.Drive))" $m.DiskPct $Cfg.DISK_WARN $Cfg.DISK_CRIT '%'
    $lv.Temp = Test-Level 'CPU temperature' $m.Temp  $Cfg.TEMP_WARN $Cfg.TEMP_CRIT 'C'

    switch ($m.Net) {
        'ONLINE'  { $lv.Net = 0 }
        'OFFLINE' { $lv.Net = 1; Add-Issue 1 "no internet connectivity (cannot reach $($Cfg.PING_TARGET))" }
        default   { $lv.Net = -1 }
    }
    if ($m.Dns -eq 'FAILED' -and $m.Net -ne 'OFFLINE') { Add-Issue 1 "DNS lookup failed for $($Cfg.DNS_TEST_HOST)" }

    foreach ($a in $m.Abnormal)         { Add-Issue 1 $a }
    foreach ($d in $m.Drivers.Missing)  { Add-Issue 1 "device with a driver problem - $d" }
    foreach ($s in $m.FailedServices) { Add-Issue 1 "failed service: $s" }
    if ($m.HwErrors -is [pscustomobject] -and $m.HwErrors.Count -gt 0 -and $m.FailedServices.Count -gt 0) {
        Add-Issue 2 "$($m.HwErrors.Count) hardware/disk error event(s) together with failed services"
    }

    Show-Report $m $lv
    Write-Log $m
    $script:LastStatus = $script:Overall
}

# -----------------------------------------------------------------------------
# 5. RUNNING: repeat loop and menu
# -----------------------------------------------------------------------------

# Wait N seconds; returns $false if the user pressed Q or Esc.
function Wait-Interval {
    param([int]$Seconds)
    $end = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $end) {
        try {
            if ([Console]::KeyAvailable) {
                $k = [Console]::ReadKey($true)
                if ($k.Key -in 'Q', 'Escape') { return $false }
            }
        } catch { }     # no console (redirected input): just sleep
        Start-Sleep -Milliseconds 250
    }
    return $true
}

function Start-Loop {
    param([int]$Seconds, [int]$Max = 0)
    $n = 0
    Write-Host "Monitoring every ${Seconds}s$(if ($Max) { " ($Max checks max)" }) - press Q to stop."
    do {
        Invoke-Check
        $n++
        if ($Max -gt 0 -and $n -ge $Max) { break }
    } while (Wait-Interval $Seconds)
    Write-Host "Monitoring stopped after $n check(s)."
}

function Show-Menu {
    while ($true) {
        Write-Host ''
        Write-Host "System Health Monitor $Version (Windows)"
        Write-Host '  1) Run a check now'
        Write-Host '  2) Run continuously'
        Write-Host '  3) View recent log entries'
        Write-Host '  4) Quit'
        $choice = Read-Host 'Choose [1-4]'
        switch ($choice) {
            '1' { Invoke-Check }
            '2' {
                $iv = Read-Host 'Interval in seconds [10]'
                if (-not $iv) { $iv = '10' }
                if ($iv -match '^\d+$' -and [int]$iv -ge 5) { Start-Loop ([int]$iv) 0 }
                else { Write-Host 'Please enter a whole number of 5 or more.' }
            }
            '3' {
                if (Test-Path -LiteralPath $LogFile) { Get-Content -LiteralPath $LogFile -Tail 10 }
                else { Write-Host 'No log entries yet.' }
            }
            { $_ -in '4', 'q', 'Q' } { return }
            default { Write-Host 'Invalid choice - enter 1, 2, 3 or 4.' }
        }
    }
}

# -----------------------------------------------------------------------------
# 6. MAIN
# -----------------------------------------------------------------------------
function Start-Main {
    if (-not $IsWindows -and $PSVersionTable.PSEdition -eq 'Core') {
        Write-Error 'This script supports Windows only (Linux: use health_monitor.sh).'
    }
    if ($PSBoundParameters.ContainsKey('Interval') -and $Interval -lt 5) { Write-Error '-Interval must be a whole number of 5 or more' }
    if ($PSBoundParameters.ContainsKey('Count') -and $Count -lt 1)       { Write-Error '-Count must be a whole number of 1 or more' }
    if ($Count -gt 0 -and $Interval -eq 0) { Write-Error '-Count needs -Interval' }

    Import-Config $ConfigFile
    foreach ($e in $Threshold.GetEnumerator()) {
        if (-not (Set-Setting -Key ([string]$e.Key) -Value ([string]$e.Value))) { Write-Error "invalid -Threshold entry: $($e.Key)" }
    }
    Test-Thresholds

    if ($Interval -gt 0) { Start-Loop $Interval $Count; return }
    if ($Once)           { Invoke-Check; return }

    $interactive = [Environment]::UserInteractive -and -not [Console]::IsInputRedirected
    if ($interactive) { Show-Menu; $script:LastStatus = 0 } else { Invoke-Check }
}

try {
    Start-Main
    exit $script:LastStatus
} catch {
    [Console]::Error.WriteLine("Error: $($_.Exception.Message)")
    exit 3
}
