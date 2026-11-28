param(
  [string]$Subnet = "169.254.10",
  [int]$Port = 50052
)
# Finds the worker PC by scanning for the RPC port.
# Try the USB4/Thunderbolt subnet first, then Wi-Fi/LAN.
Write-Host "Scanning $Subnet.1-254 for RPC port $Port ..."
$found = @()
foreach ($i in 1..254) {
  $ip = "$Subnet.$i"
  $c = New-Object Net.Sockets.TcpClient
  try {
    $r = $c.BeginConnect($ip, $Port, $null, $null)
    if ($r.AsyncWaitHandle.WaitOne(120) -and $c.Connected) { $found += $ip; Write-Host "FOUND worker at $ip" -ForegroundColor Green }
  } catch {} finally { $c.Close() }
}
if (-not $found) {
  Write-Host "No worker found on $Subnet.0/24." -ForegroundColor Yellow
  Write-Host "Check: cable is USB4/Thunderbolt, start-worker.cmd is running, firewall allows $Port."
  Write-Host "Your local IPv4 addresses:"
  Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' } |
    Select-Object IPAddress, InterfaceAlias | Format-Table -AutoSize
} else {
  Write-Host "Use: scripts\start-main.cmd $($found[0])"
}
