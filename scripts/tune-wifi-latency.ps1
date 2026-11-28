<#
  WI-FI LATENCY TUNE -- run on EACH PC in the cluster.

  Why this exists: llama.cpp RPC pays roughly one network round trip per
  token exchange, so the cluster's speed is set by latency, not bandwidth.
  Measured on this setup: the router answers in 1 ms, the worker PC answered
  in 5 ms. Default Wi-Fi power saving is a good part of that 4 ms gap.

  Run elevated:   scripts\tune-wifi-latency.ps1
  Undo:           scripts\tune-wifi-latency.ps1 -Restore
  Check a peer:   scripts\tune-wifi-latency.ps1 -PeerIp 192.168.5.27

  Changing these properties usually resets the adapter, so expect the
  Wi-Fi connection to drop for a second. It comes back on its own.
#>
param(
    [switch]$Restore,
    [string]$PeerIp,
    [int]$PeerPort = 50052
)

$ErrorActionPreference = 'Continue'

function Get-WifiName {
    Get-NetAdapter | Where-Object { $_.PhysicalMediaType -match '802\.11' } | Select-Object -ExpandProperty Name
}

function Show-Props($names) {
    foreach ($n in $names) {
        Get-NetAdapterAdvancedProperty -Name $n |
            Where-Object { $_.DisplayName -match 'Power Save|Power Saving|Throughput Booster|U-APSD' } |
            Select-Object @{n='adapter';e={$n}}, DisplayName, DisplayValue
    }
}

function Measure-Rtt($ip, $port) {
    $r = @()
    foreach ($i in 1..8) {
        $c = New-Object Net.Sockets.TcpClient
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $null = $c.ConnectAsync($ip, $port).Wait(2000)
        $sw.Stop()
        if ($c.Connected) { $r += $sw.Elapsed.TotalMilliseconds }
        $c.Close()
    }
    if ($r.Count -eq 0) { return $null }
    [pscustomobject]@{
        Min = [math]::Round(($r | Measure-Object -Minimum).Minimum, 1)
        Avg = [math]::Round(($r | Measure-Object -Average).Average, 1)
        Max = [math]::Round(($r | Measure-Object -Maximum).Maximum, 1)
        N   = $r.Count
    }
}

$adapters = Get-WifiName
if (-not $adapters) { Write-Host "[tune] No Wi-Fi adapter found." -ForegroundColor Red; exit 1 }

Write-Host "[tune] Wi-Fi adapter(s): $($adapters -join ', ')"
Write-Host "[tune] current settings:"
Show-Props $adapters | Format-Table -AutoSize

if ($PeerIp) {
    $before = Measure-Rtt $PeerIp $PeerPort
    if ($before) { Write-Host "[tune] round trip to $PeerIp`:$PeerPort BEFORE: min $($before.Min) ms / avg $($before.Avg) ms" }
    else { Write-Host "[tune] could not reach $PeerIp`:$PeerPort before changes" }
}

$mimoTarget  = if ($Restore) { 'Auto SMPS' } else { 'No SMPS' }
$powerTarget = if ($Restore) { 'Enabled' } else { 'Disabled' }
$boostTarget = if ($Restore) { 'Disabled' } else { 'Enabled' }

foreach ($n in $adapters) {
    $props = Get-NetAdapterAdvancedProperty -Name $n

    $mimo = $props | Where-Object { $_.DisplayName -match 'MIMO Power Save' }
    if ($mimo -and ($mimo.ValidDisplayValues -contains $mimoTarget)) {
        Write-Host "[tune] $n : $($mimo.DisplayName) -> $mimoTarget"
        Set-NetAdapterAdvancedProperty -Name $n -DisplayName $mimo.DisplayName -DisplayValue $mimoTarget -ErrorAction SilentlyContinue | Out-Null
    }

    $ps = $props | Where-Object { $_.DisplayName -match 'Power Saving Mode' }
    if ($ps -and ($ps.ValidDisplayValues -contains $powerTarget)) {
        Write-Host "[tune] $n : $($ps.DisplayName) -> $powerTarget"
        Set-NetAdapterAdvancedProperty -Name $n -DisplayName $ps.DisplayName -DisplayValue $powerTarget -ErrorAction SilentlyContinue | Out-Null
    }

    $boost = $props | Where-Object { $_.DisplayName -match 'Throughput Booster' }
    if ($boost -and ($boost.ValidDisplayValues -contains $boostTarget)) {
        Write-Host "[tune] $n : $($boost.DisplayName) -> $boostTarget"
        Set-NetAdapterAdvancedProperty -Name $n -DisplayName $boost.DisplayName -DisplayValue $boostTarget -ErrorAction SilentlyContinue | Out-Null
    }
}

# Windows power plan: "Wireless Adapter Settings > Power Saving Mode".
# 0 = maximum performance, 3 = maximum power saving.
$planValue = if ($Restore) { 3 } else { 0 }
powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a $planValue 2>$null
powercfg /setdcvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a $planValue 2>$null
powercfg /setactive SCHEME_CURRENT 2>$null
Write-Host "[tune] wireless power plan set to $(if ($Restore) { 'power saving' } else { 'maximum performance' })"

Start-Sleep -Seconds 5
Write-Host "[tune] new settings:"
Show-Props $adapters | Format-Table -AutoSize

if ($PeerIp) {
    Start-Sleep -Seconds 2
    $after = Measure-Rtt $PeerIp $PeerPort
    if ($after) {
        Write-Host "[tune] round trip to $PeerIp`:$PeerPort AFTER: min $($after.Min) ms / avg $($after.Avg) ms" -ForegroundColor Green
        if ($before) {
            $drop = [math]::Round($before.Avg - $after.Avg, 1)
            Write-Host "[tune] change: $drop ms per exchange"
            Write-Host "[tune] generation here pays roughly 10 round trips per token, so each 1 ms"
            Write-Host "[tune] removed is worth about 10 ms per token."
        }
    } else {
        Write-Host "[tune] peer did not respond - is the worker running (start-worker.cmd)?" -ForegroundColor Yellow
    }
}

Write-Host ""
Write-Host "[tune] Run this on BOTH PCs, then re-measure the cluster:"
Write-Host "       main\llama-bench.exe -m models\Qwen3-30B-A3B-Instruct-2507-Q4_K_M.gguf --rpc <worker-ip>:50052 -ngl 99 -ts 3,1 -p 128 -n 32 -fa 1"
