param([string]$Target = "169.254.10.2")
Write-Host "=== 1. Is a USB4/Thunderbolt peer attached? ===" -ForegroundColor Cyan
$usb4 = Get-PnpDevice -PresentOnly | Where-Object { $_.FriendlyName -match 'USB4|Thunderbolt' }
$usb4 | Select-Object Status, FriendlyName | Format-Table -AutoSize
if (-not ($usb4.FriendlyName -match 'Device Router|Peer')) {
  Write-Host "ONLY host router seen -> the other PC is NOT linked. Check cable (must be USB4/Thunderbolt 40Gbps), reseat, approve the device." -ForegroundColor Yellow
}

Write-Host "=== 2. Network adapters (look for USB4/Thunderbolt at 10-40 Gbps) ===" -ForegroundColor Cyan
Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object Name, InterfaceDescription, LinkSpeed | Format-Table -AutoSize

Write-Host "=== 3. Ping $Target (want <1ms, 0% loss) ===" -ForegroundColor Cyan
try { Test-Connection -ComputerName $Target -Count 5 -ErrorAction Stop | Format-Table Address, ResponseTime, StatusCode -AutoSize }
catch { Write-Host "No reply from $Target -> link or IP not set up yet." -ForegroundColor Yellow }

Write-Host "=== 4. Is the worker RPC port open? ===" -ForegroundColor Cyan
Test-NetConnection -ComputerName $Target -Port 50052 -InformationLevel Quiet
