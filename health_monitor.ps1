# System Health Monitor 1.0 - Windows
# Read-only terminal dashboard. Press Q to quit.

$ErrorActionPreference = 'SilentlyContinue'
$RefreshMilliseconds = 2000  # 2 seconds
$HighProcessRamPercent = 5.0 

# --- Color Codes (ANSI) ---
$e = [char]27
$C_Reset  = "$e[0m"
$C_Cyan   = "$e[96m"
$C_Gray   = "$e[90m"
$C_Green  = "$e[92m"
$C_Red    = "$e[91m"
$C_Yellow = "$e[93m"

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

function Get-BatteryInfo {
    $battery = Get-CimInstance -ClassName Win32_Battery
    if (-not $battery) { return 'Not detected' }
    $status = if ($battery.BatteryStatus -eq 2) { 'AC power' } elseif ($battery.BatteryStatus -eq 1) { 'Discharging' } else { 'Power status N/A' }
    $percent = if ($null -ne $battery.EstimatedChargeRemaining) { "$($battery.EstimatedChargeRemaining)%" } else { 'N/A' }
    return "$percent ($status)"
}

function Get-ProcessCpuSnapshot {
    $snapshot = @{}
    foreach ($p in (Get-Process)) {
        try { $snapshot[$p.Id] = [double]$p.CPU } catch {}
    }
    return $snapshot
}

function Get-PrivateWorkingSetByPid {
    $memory = @{}
    try {
        $rows = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfProc_Process -ErrorAction Stop
        foreach ($row in $rows) {
            $id = [int]$row.IDProcess
            if ($id -gt 0 -and $null -ne $row.WorkingSetPrivate) {
                $memory[$id] = [double]$row.WorkingSetPrivate
            }
        }
    } catch {
        foreach ($p in (Get-Process)) {
            try { $memory[$p.Id] = [double]$p.WorkingSet64 } catch {}
        }
        return $memory
    }
    return $memory
}

function Get-HealthStatus([double]$Cpu, [double]$Ram, [double]$Disk) {
    if ($Cpu -ge 90 -or $Ram -ge 95 -or $Disk -ge 95) { return 'CRITICAL' }
    if ($Cpu -ge 75 -or $Ram -ge 85 -or $Disk -ge 85) { return 'WARNING' }
    return 'HEALTHY'
}

$previousCpu = Get-ProcessCpuSnapshot
$lastSample = Get-Date
$logicalCpuCount = [math]::Max(1, [double](Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors)
$script:UserRequestedExit = $false
$script:RefreshCount = 0
$script:PreviousFrameHeight = 0

# Use Alternate Screen Buffer (like vim/htop) to prevent scrolling and blinking
$UseAltScreen = -not [Console]::IsOutputRedirected
if ($UseAltScreen) {
    [Console]::Write("$e[?1049h") # Enter Alternate Screen
    [Console]::Write("$e[?25l")   # Hide Cursor
    [Console]::Clear()
}

try {
    while ($true) {
        $script:RefreshCount++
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

        $fixedDisks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Where-Object { $_.Size -gt 0 })
        $systemDisk = $fixedDisks | Where-Object { $_.DeviceID -eq $env:SystemDrive } | Select-Object -First 1
        if (-not $systemDisk -and $fixedDisks.Count -gt 0) { $systemDisk = $fixedDisks[0] }
        $diskPct = if ($systemDisk -and [double]$systemDisk.Size -gt 0) { [math]::Round((([double]$systemDisk.Size - [double]$systemDisk.FreeSpace) / [double]$systemDisk.Size) * 100, 1) } else { 0 }
        $storageRows = @($fixedDisks | ForEach-Object {
            $used = [math]::Round(([double]$_.Size - [double]$_.FreeSpace) / 1GB, 1)
            $total = [math]::Round([double]$_.Size / 1GB, 1)
            $free = [math]::Round([double]$_.FreeSpace / 1GB, 1)
            $pct = if ([double]$_.Size -gt 0) { [math]::Round((([double]$_.Size - [double]$_.FreeSpace) / [double]$_.Size) * 100, 1) } else { 0 }
            [pscustomobject]@{ Drive=$_.DeviceID; Used=$used; Free=$free; Total=$total; Percent=$pct }
        })

        $page = Get-CimInstance Win32_PageFileUsage | Measure-Object -Property CurrentUsage -Sum
        $pageUsed = if ($page.Sum) { [math]::Round($page.Sum, 0) } else { 0 }
        $pageTotal = Get-CimInstance Win32_PageFileSetting | Measure-Object -Property MaximumSize -Sum
        $pageTotalMB = if ($pageTotal.Sum) { [math]::Round($pageTotal.Sum, 0) } else { 'N/A' }

        $wifi = Get-WifiInfo
        $battery = Get-BatteryInfo
        $processes = @(Get-Process)
        $privateWorkingSet = Get-PrivateWorkingSetByPid
        $afterCpu = Get-ProcessCpuSnapshot
        
        $unresponsiveApps = @($processes | Where-Object {
            try { $_.MainWindowHandle -ne 0 -and $_.Responding -eq $false } catch { $false }
        })
        $abnormal = $unresponsiveApps.Count
        $uptime = (New-TimeSpan -Start $os.LastBootUpTime -End $now)
        $uptimeText = '{0}d {1}h {2}m' -f [math]::Floor($uptime.TotalDays), $uptime.Hours, $uptime.Minutes
        
        $groupedProcesses = @(
            $processes | Group-Object ProcessName | ForEach-Object {
                $group = $_
                $ramBytes = 0.0
                foreach ($item in $group.Group) {
                    if ($privateWorkingSet.ContainsKey($item.Id)) { $ramBytes += [double]$privateWorkingSet[$item.Id] }
                }
                $ramPercent = if ($ramTotal -gt 0) { [math]::Round(($ramBytes / $ramTotal) * 100, 2) } else { 0 }
                [pscustomobject]@{
                    Name = $group.Name
                    Instances = $group.Count
                    RAM = [math]::Round($ramBytes / 1MB, 1)
                    RAMPercent = $ramPercent
                }
            } | Where-Object { $_.RAMPercent -ge $HighProcessRamPercent } | Sort-Object RAM -Descending | Select-Object -First 5
        )
        $health = Get-HealthStatus $cpu $ramPct $diskPct

        $frame = New-Object 'System.Collections.Generic.List[string]'
        $frame.Add('================================================================')
        $frame.Add(' SYSTEM OVERVIEW')
        $frame.Add('================================================================')
        $frame.Add((' Host      : {0}' -f $env:COMPUTERNAME))
        $frame.Add((' OS        : {0} (Build {1})' -f $os.Caption, $os.BuildNumber))
        $frame.Add((' Time      : {0}  |  Uptime: {1}' -f $now.ToString('yyyy-MM-dd HH:mm:ss'), $uptimeText))
        $frame.Add((' Refresh   : #{0} | Updated every {1}s' -f $script:RefreshCount, ($RefreshMilliseconds / 1000)))
        $frame.Add((' Status    : {0}' -f $health))
        $frame.Add('')
        $frame.Add('----------------------------------------------------------------')
        $frame.Add(' VITALS')
        $frame.Add('----------------------------------------------------------------')
        $frame.Add((' CPU Usage : {0}%' -f $cpu))
        $frame.Add((' RAM       : {0} / {1} GB used ({2}%) | {3} GB free' -f $ramUsedGB, $ramTotalGB, $ramPct, $ramAvailGB))
        $frame.Add((' Page File : {0} MB used / {1} MB configured' -f $pageUsed, $pageTotalMB))
        $frame.Add((' Battery   : {0}' -f $battery))
        $frame.Add('')
        $frame.Add('----------------------------------------------------------------')
        $frame.Add(' STORAGE & NETWORK')
        $frame.Add('----------------------------------------------------------------')
        if ($storageRows.Count -gt 0) {
            $frame.Add((' {0,-8} {1,11} {2,11} {3,11} {4,8}' -f 'DRIVE','USED (GB)','FREE (GB)','TOTAL (GB)','USED %'))
            foreach ($drive in $storageRows) {
                $frame.Add((' {0,-8} {1,11:N1} {2,11:N1} {3,11:N1} {4,7:N1}%' -f $drive.Drive,$drive.Used,$drive.Free,$drive.Total,$drive.Percent))
            }
        } else { $frame.Add(' No fixed storage drives detected.') }
        $frame.Add((' Wi-Fi     : {0}' -f $wifi))
        $frame.Add('')
        $frame.Add('================================================================')
        $frame.Add(' HIGH MEMORY PROCESSES')
        $frame.Add('================================================================')
        $frame.Add((' Processes : {0} running | Unresponsive apps: {1}' -f $processes.Count, $abnormal))
        # Updated Headers Here
        $frame.Add((' {0,-22} {1,9} {2,14} {3,9}' -f 'PROCESS','INSTANCES','RAM','PERCENT'))
        $frame.Add(' ' + ('-' * 62))
        if ($groupedProcesses.Count -eq 0) {
            $frame.Add((' No process groups meet the {0:N1}% RAM threshold.' -f $HighProcessRamPercent))
        } else {
            foreach ($process in $groupedProcesses) {
                $procName = if ($process.Name.Length -gt 24) { $process.Name.Substring(0,21) + '...' } else { $process.Name }
                $frame.Add((' {0,-22} {1,9} {2,14:N1} {3,8:N2}%' -f $procName,$process.Instances,$process.RAM,$process.RAMPercent))
            }
        }
        $frame.Add('================================================================')
        $frame.Add((' LIVE | Refresh: {0}s | Press Q to quit' -f ($RefreshMilliseconds / 1000)))

        try {
            $raw = $Host.UI.RawUI
            $width = [Math]::Max(40, [int]$raw.WindowSize.Width)
            $height = [int]$raw.WindowSize.Height
            
            $linesToDraw = [Math]::Min($frame.Count, $height - 1)
            $maxLines = [Math]::Max($script:PreviousFrameHeight, $linesToDraw)
            $sb = New-Object System.Text.StringBuilder
            
            [Console]::SetCursorPosition(0, 0)
            
            for ($row = 0; $row -lt $maxLines; $row++) {
                $line = if ($row -lt $linesToDraw) { [string]$frame[$row] } else { '' }
                if ($line.Length -ge $width) { $line = $line.Substring(0, $width - 1) }
                
                $padded = $line.PadRight($width - 1)
                
                # --- Apply Colors Based on Content ---
                if ($padded -match '^=+$') {
                    [void]$sb.Append("$C_Cyan$padded$C_Reset")
                }
                elseif ($padded -match '^-+$') {
                    [void]$sb.Append("$C_Gray$padded$C_Reset")
                }
                elseif ($padded -match ' (SYSTEM OVERVIEW|VITALS|STORAGE & NETWORK|HIGH MEMORY PROCESSES)$') {
                    [void]$sb.Append("$C_Cyan$padded$C_Reset")
                }
                elseif ($padded -match 'DRIVE\s+USED \(GB\)|PROCESS\s+INSTANCES') {
                    [void]$sb.Append("$C_Yellow$padded$C_Reset")
                }
                elseif ($padded -match 'Status\s+:\s+HEALTHY') {
                    [void]$sb.Append("$C_Green$padded$C_Reset")
                }
                elseif ($padded -match 'Status\s+:\s+(WARNING|CRITICAL)') {
                    [void]$sb.Append("$C_Red$padded$C_Reset")
                }
                else {
                    [void]$sb.Append($padded)
                }
                
                if ($row -lt ($maxLines - 1) -and $row -lt ($height - 1)) {
                    [void]$sb.Append("`n")
                }
            }
            
            # Single fast write
            [Console]::Write($sb.ToString())
            $script:PreviousFrameHeight = $linesToDraw
            
        } catch {
            Write-Host ($frame -join [Environment]::NewLine)
        }

        $previousCpu = $afterCpu
        $lastSample = Get-Date
        $waitUntil = (Get-Date).AddMilliseconds($RefreshMilliseconds)
        while ((Get-Date) -lt $waitUntil) {
            try {
                if ([Console]::KeyAvailable) {
                    $pressed = [Console]::ReadKey($true)
                    if ($pressed.Key -eq [ConsoleKey]::Q) {
                        $script:UserRequestedExit = $true
                        break
                    }
                }
            } catch {}
            Start-Sleep -Milliseconds 100
        }
        if ($script:UserRequestedExit) { break }
    }
}
catch {
    Write-Host ''
    Write-Host 'SYSTEM HEALTH MONITOR ERROR' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    Write-Host ''
    Write-Host 'The dashboard stopped because of the error shown above.'
    [void](Read-Host 'Press ENTER to close')
}
finally {
    if ($UseAltScreen) {
        [Console]::Write("$e[?25h")   # Show Cursor
        [Console]::Write("$e[?1049l") # Exit Alternate Screen
    }
    
    if ($script:UserRequestedExit) {
        Write-Host ''
        Write-Host 'System Health Monitor stopped.' -ForegroundColor Cyan
    }
}
