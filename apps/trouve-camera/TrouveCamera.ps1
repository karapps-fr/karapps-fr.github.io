<#
  Trouve Caméra : retrouve l'adresse IP des caméras branchées sur le réseau,
  même quand elles sont réglées sur une autre plage d'adresses que le PC.
  Lancer « Trouve Camera.bat » (il demande les droits administrateur pour le pare-feu).
#>
param([switch]$Ecoute, [int]$Duree = 6, [int]$DureeEcoute = 180, [switch]$SansOuvrir,
      [string]$Journal, [string]$Json, [string]$FichierArret)   # ces 3 derniers servent à la fenêtre

$ErrorActionPreference = 'SilentlyContinue'
if ($Journal) {
  # Lancé par la fenêtre : les messages vont dans un fichier lu par la fenêtre
  function Write-Host { param([Parameter(Position = 0)]$Object = '', $ForegroundColor, [switch]$NoNewline)
    [IO.File]::AppendAllText($Journal, ([string]$Object) + "`r`n", (New-Object Text.UTF8Encoding $false)) }
}
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { $Host.UI.RawUI.WindowTitle = 'Trouve Caméra' } catch {}

# ---------------- Marques d'après le début de l'adresse MAC ----------------
$Oui = @{}
foreach ($p in '44-19-B6','4C-BD-8F','BC-AD-28','C0-56-E3','28-57-BE','54-C4-15','18-68-CB','C4-2F-90','A4-14-37','E0-BA-AD','80-BE-AF','98-DF-82','24-48-45','64-DB-8B','8C-E7-48','BC-9B-5E','24-32-AE','08-A1-89','10-12-FB','58-03-FB','68-6D-BC','94-E1-AC','44-47-CC','E8-A0-ED','4C-F5-DC','B4-A3-82','2C-A5-9C','AC-CB-51','AC-B9-2F','F8-4D-FC','D4-E8-53') { $Oui[$p] = 'Hikvision' }
foreach ($p in '3C-EF-8C','90-02-A9','E0-50-8B','4C-11-BF','14-A7-8B','38-AF-29','BC-32-5F','A0-BD-1D','6C-1C-71','9C-14-63','08-ED-ED','C0-39-5A','24-52-6A','F4-B1-C2') { $Oui[$p] = 'Dahua' }
foreach ($p in '00-40-8C','AC-CC-8E','B8-A4-4F','E8-27-25') { $Oui[$p] = 'Axis' }
foreach ($p in '00-07-5F','00-04-63') { $Oui[$p] = 'Bosch' }
foreach ($p in '48-EA-63','24-28-FD') { $Oui[$p] = 'Uniview' }
$Oui['00-09-18'] = 'Hanwha (Samsung)'
$Oui['00-02-D1'] = 'Vivotek'
$Oui['00-03-C5'] = 'Mobotix'
$Oui['00-18-85'] = 'Avigilon'
# Antennes radio
foreach ($p in '00-27-22','04-18-D6','24-A4-3C','44-D9-E7','68-72-51','78-8A-20','80-2A-A8','B4-FB-E4','DC-9F-DB','F0-9F-C2','FC-EC-DA','18-E8-29','74-83-C2','E0-63-DA','24-5A-4C','70-A7-41','78-45-58','AC-8B-A9','D8-B3-70','60-22-32','E4-38-83') { $Oui[$p] = 'Ubiquiti' }
foreach ($p in '00-0C-42','4C-5E-0C','64-D1-54','6C-3B-6B','B8-69-F4','CC-2D-E0','D4-CA-6D','E4-8D-8C','2C-C8-1B','48-8F-5A','74-4D-28','08-55-31','DC-2C-6E','C4-AD-34','18-FD-74') { $Oui[$p] = 'MikroTik' }
foreach ($p in '00-04-56','58-C1-7A') { $Oui[$p] = 'Cambium' }
$MarquesRadio = @('Ubiquiti', 'MikroTik', 'Cambium')

function Format-Mac([string]$mac) {
  if (-not $mac) { return '' }
  $h = ($mac -replace '[^0-9A-Fa-f]', '').ToUpper()
  if ($h.Length -ne 12) { return $mac }
  return (($h -split '(..)' | Where-Object { $_ }) -join '-')
}
function Get-MarqueMac([string]$mac) {
  if ($mac.Length -lt 8) { return '' }
  $p = $mac.Substring(0, 8)
  if ($Oui.ContainsKey($p)) { return $Oui[$p] }
  return ''
}

# ---------------- Calculs d'adresses ----------------
function ConvertTo-Num([string]$ip) {
  $b = ([Net.IPAddress]::Parse($ip)).GetAddressBytes()
  return ([int64]$b[0] -shl 24) + ([int64]$b[1] -shl 16) + ([int64]$b[2] -shl 8) + [int64]$b[3]
}
function ConvertTo-Ip([int64]$n) {
  return '{0}.{1}.{2}.{3}' -f (($n -shr 24) -band 255), (($n -shr 16) -band 255), (($n -shr 8) -band 255), ($n -band 255)
}
function Get-Masque([int]$p) {
  if ($p -le 0) { return [int64]0 }
  return ([int64]4294967295 -shl (32 - $p)) -band [int64]4294967295
}
function Get-Prefixe([string]$masque) {
  try {
    $n = ConvertTo-Num $masque; $c = 0
    for ($k = 31; $k -ge 0; $k--) { if (($n -shr $k) -band 1) { $c++ } else { break } }
    return $c
  } catch { return 24 }
}

# ---------------- Cartes réseau du PC ----------------
$up = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { $_.ifIndex })
$Interfaces = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and ($up -contains $_.InterfaceIndex) })
$LocalIps = @($Interfaces | ForEach-Object { $_.IPAddress })

function Test-DansReseau([string]$ip) {
  $n = ConvertTo-Num $ip
  foreach ($i in $Interfaces) {
    $m = Get-Masque $i.PrefixLength
    if (($n -band $m) -eq ((ConvertTo-Num $i.IPAddress) -band $m)) { return $true }
  }
  return $false
}

Write-Host ''
Write-Host '  ===============================================' -ForegroundColor Cyan
Write-Host '   TROUVE CAMÉRA : recherche des caméras IP' -ForegroundColor Cyan
Write-Host '  ===============================================' -ForegroundColor Cyan
Write-Host ''
if ($Interfaces.Count -eq 0) {
  Write-Host '  Aucune carte réseau connectée. Branche le câble réseau et relance.' -ForegroundColor Red
  return
}
foreach ($i in $Interfaces) { Write-Host ('  Ton PC : {0}/{1}  ({2})' -f $i.IPAddress, $i.PrefixLength, $i.InterfaceAlias) }
Write-Host ''

# ---------------- Résultats ----------------
$Res = [ordered]@{}
$Annonces = New-Object 'System.Collections.Generic.HashSet[string]'
$SourcesCamera = @('ONVIF', 'SADP', 'Dahua', 'Bonjour')
$SourcesRadio = @('Ubiquiti', 'MikroTik')

function Add-Appareil([string]$Ip, [string]$Source, [hashtable]$Infos = @{}) {
  if (-not $Ip -or $Ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { return }
  if ($LocalIps -contains $Ip -or $Ip -eq '0.0.0.0') { return }
  if (-not $Res.Contains($Ip)) {
    $Res[$Ip] = [pscustomobject]@{
      Ip = $Ip; Mac = ''; Marque = ''; Modele = ''; Nom = ''; Serie = ''; Masque = ''; Passerelle = ''
      Port = ''; Firmware = ''; Upnp = ''; Location = ''; Remarque = ''
      Sources = New-Object System.Collections.ArrayList; Ports = New-Object System.Collections.ArrayList
    }
  }
  $o = $Res[$Ip]
  foreach ($k in @($Infos.Keys)) { if ($Infos[$k] -and -not $o.$k) { $o.$k = [string]$Infos[$k] } }
  if ($o.Mac -and -not $o.Marque) { $o.Marque = Get-MarqueMac $o.Mac }
  if ($Source -and -not $o.Sources.Contains($Source)) { [void]$o.Sources.Add($Source) }
  if (($SourcesCamera + $SourcesRadio) -contains $Source -and $Annonces.Add($Ip)) {
    $mod = @($o.Modele, $o.Nom) | Where-Object { $_ } | Select-Object -First 1
    $type = if ($SourcesRadio -contains $Source) { 'Radio' } else { 'Caméra' }
    Write-Host ('  + {0,-16} {1} {2}' -f $Ip, $o.Marque, $mod) -ForegroundColor Green
    if ($Journal) { Write-Host ('##CAM|{0}|{1}|{2}|{3}' -f $Ip, $o.Marque, $mod, $type) }
  }
}

function Get-Balise([string]$t, [string]$tag) {
  if ($t -match "<$tag>([^<]*)</$tag>") { return $matches[1].Trim() }
  return ''
}
function Get-Json([string]$t, [string]$cle) {
  if ($t -match ('"' + $cle + '"\s*:\s*"([^"]*)"')) { return $matches[1] }
  if ($t -match ('"' + $cle + '"\s*:\s*(\d+)')) { return $matches[1] }
  return ''
}

# ---------------- Bonjour (mDNS) : lecture des réponses DNS ----------------
function Read-DnsNom([byte[]]$B, [ref]$Pos) {
  $parts = @(); $p = $Pos.Value; $saut = $false; $garde = 0
  while ($garde++ -lt 60) {
    $l = [int]$B[$p]
    if ($l -eq 0) { $p++; break }
    if (($l -band 0xC0) -eq 0xC0) {
      $ptr = (($l -band 0x3F) * 256) + [int]$B[$p + 1]
      if (-not $saut) { $Pos.Value = $p + 2 }
      $saut = $true; $p = $ptr; continue
    }
    $parts += [Text.Encoding]::UTF8.GetString($B, $p + 1, $l)
    $p += 1 + $l
  }
  if (-not $saut) { $Pos.Value = $p }
  return ($parts -join '.')
}
function Read-Mdns([byte[]]$B, [int]$N) {
  $qd = [int]$B[4] * 256 + $B[5]
  $total = ([int]$B[6] * 256 + $B[7]) + ([int]$B[8] * 256 + $B[9]) + ([int]$B[10] * 256 + $B[11])
  $pos = 12
  for ($i = 0; $i -lt $qd; $i++) { [void](Read-DnsNom $B ([ref]$pos)); $pos += 4 }
  $rec = @()
  for ($i = 0; $i -lt $total -and $pos -lt $N; $i++) {
    $nom = Read-DnsNom $B ([ref]$pos)
    $type = [int]$B[$pos] * 256 + $B[$pos + 1]
    $len = [int]$B[$pos + 8] * 256 + $B[$pos + 9]
    $d = $pos + 10; $val = ''
    if ($type -eq 1 -and $len -eq 4) { $val = '{0}.{1}.{2}.{3}' -f $B[$d], $B[$d + 1], $B[$d + 2], $B[$d + 3] }
    elseif ($type -eq 12) { $q = $d; $val = Read-DnsNom $B ([ref]$q) }
    $rec += [pscustomobject]@{ Nom = $nom; Type = $type; Val = $val }
    $pos = $d + $len
  }
  return $rec
}
function Get-MdnsQuery {
  $b = New-Object 'System.Collections.Generic.List[byte]'
  $b.AddRange([byte[]](0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0))
  foreach ($lab in '_axis-video', '_tcp', 'local') { $x = [Text.Encoding]::ASCII.GetBytes($lab); $b.Add([byte]$x.Length); $b.AddRange($x) }
  $b.Add(0); $b.AddRange([byte[]](0, 12, 0, 1))
  return $b.ToArray()
}

function Read-Paquet([string]$Proto, [byte[]]$Buf, [int]$N, [string]$From) {
  $t = [Text.Encoding]::UTF8.GetString($Buf, 0, $N)
  switch ($Proto) {
    'ONVIF' {
      if ($t -notmatch 'ProbeMatch|Hello' -or $t -notmatch 'onvif') { return }   # écarte PC et NAS (partage Windows)
      $ip = $From
      $x = if ($t -match '<[^>]*XAddrs>\s*([^<]+)') { $matches[1] } else { '' }
      foreach ($u in ($x -split '\s+')) { if ($u -match '^https?://(\d{1,3}(?:\.\d{1,3}){3})') { $ip = $matches[1]; break } }
      $sc = if ($t -match '<[^>]*Scopes[^>]*>\s*([^<]+)') { $matches[1] } else { '' }
      $nom = ''; $hw = ''; $mfr = ''
      foreach ($s in ($sc -split '\s+')) {
        $d = try { [Uri]::UnescapeDataString($s) } catch { $s }
        if ($d -match 'onvif://www\.onvif\.org/name/(.+)$') { $nom = $matches[1] }
        elseif ($d -match 'onvif://www\.onvif\.org/hardware/(.+)$') { $hw = $matches[1] }
        elseif ($d -match 'onvif://www\.onvif\.org/(?:mfr|manufacturer)/(.+)$') { $mfr = $matches[1] }
      }
      Add-Appareil $ip 'ONVIF' @{ Nom = $nom; Modele = $hw; Marque = $mfr }
    }
    'SADP' {
      if ($t -notmatch '<IPv4Address>') { return }
      $rq = ''
      if ((Get-Balise $t 'Activated') -eq 'false') { $rq = 'Non activée : mot de passe à créer (SADP ou page web)' }
      Add-Appareil (Get-Balise $t 'IPv4Address') 'SADP' @{
        Marque = 'Hikvision'; Modele = (Get-Balise $t 'DeviceDescription'); Serie = (Get-Balise $t 'DeviceSN')
        Mac = (Format-Mac (Get-Balise $t 'MAC')); Masque = (Get-Balise $t 'IPv4SubnetMask'); Passerelle = (Get-Balise $t 'IPv4Gateway')
        Port = (Get-Balise $t 'HttpPort'); Firmware = (Get-Balise $t 'SoftwareVersion'); Remarque = $rq
      }
    }
    'Dahua' {
      if ($t -match 'DHDiscover\.search' -or $t -notmatch '"IPAddress"') { return }
      $v = Get-Json $t 'Vendor'; if (-not $v) { $v = 'Dahua' }
      Add-Appareil (Get-Json $t 'IPAddress') 'Dahua' @{
        Marque = $v; Modele = (Get-Json $t 'DeviceType'); Serie = (Get-Json $t 'SerialNo')
        Mac = (Format-Mac (Get-Json $t 'Mac')); Masque = (Get-Json $t 'SubnetMask'); Passerelle = (Get-Json $t 'DefaultGateway')
        Port = (Get-Json $t 'HttpPort'); Firmware = (Get-Json $t 'Version')
      }
    }
    'UPnP' {
      if ($t -match '^M-SEARCH') { return }
      $srv = if ($t -match '(?im)^SERVER:\s*(.+)$') { $matches[1].Trim() } else { '' }
      $loc = if ($t -match '(?im)^LOCATION:\s*(\S+)') { $matches[1].Trim() } else { '' }
      Add-Appareil $From 'UPnP' @{ Upnp = $srv; Location = $loc }
    }
    'Bonjour' {
      if ($t -notmatch '(?i)axis') { return }   # on ne garde que les Axis
      $rec = try { @(Read-Mdns $Buf $N) } catch { @() }
      $ips = @($rec | Where-Object { $_.Type -eq 1 -and $_.Val } | ForEach-Object { $_.Val } | Select-Object -Unique)
      if ($ips.Count -eq 0) { $ips = @($From) }
      $inst = ($rec | Where-Object { $_.Type -eq 12 -and $_.Val -match '(?i)axis' } | Select-Object -First 1).Val
      $modele = ''; $serie = ''
      if ($inst -match '^(.+?)\s+-\s+([0-9A-Fa-f]{12})\.') { $modele = $matches[1]; $serie = $matches[2].ToUpper() }
      elseif ($inst) { $modele = ($inst -split '\._')[0] }
      # Une Axis a souvent 2 adresses : la vraie et une 169.254.x.x. On garde celle que le PC peut joindre.
      $ip = $ips | Where-Object { Test-DansReseau $_ } | Select-Object -First 1
      if (-not $ip) { $ip = @($ips | Where-Object { $_ -notlike '169.254.*' }) + $ips | Select-Object -First 1 }
      $autres = @($ips | Where-Object { $_ -ne $ip })
      $rq = if ($autres.Count) { 'Autre adresse de la caméra : ' + ($autres -join ', ') } else { '' }
      Add-Appareil $ip 'Bonjour' @{ Marque = 'Axis'; Modele = $modele; Serie = $serie; Mac = (Format-Mac $serie); Remarque = $rq }
    }
    'Ubiquiti' {
      if ($N -le 4 -or $Buf[0] -ne 1 -or $Buf[1] -ne 0) { return }
      $p = 4; $ips = @(); $mac = ''; $fw = ''; $nom = ''; $mod = ''; $modc = ''
      while ($p + 3 -le $N) {
        $ty = [int]$Buf[$p]; $ln = [int]$Buf[$p + 1] * 256 + $Buf[$p + 2]; $v = $p + 3
        if ($v + $ln -gt $N) { break }
        $s = [Text.Encoding]::UTF8.GetString($Buf, $v, $ln)
        if ($ty -eq 1 -and $ln -eq 6) { $mac = (($Buf[$v..($v + 5)] | ForEach-Object { $_.ToString('X2') }) -join '-') }
        elseif ($ty -eq 2 -and $ln -eq 10) {
          if (-not $mac) { $mac = (($Buf[$v..($v + 5)] | ForEach-Object { $_.ToString('X2') }) -join '-') }
          $ips += ('{0}.{1}.{2}.{3}' -f $Buf[$v + 6], $Buf[$v + 7], $Buf[$v + 8], $Buf[$v + 9])
        }
        elseif ($ty -eq 3) { $fw = $s }
        elseif ($ty -eq 11) { $nom = $s }
        elseif ($ty -eq 12) { $modc = $s }
        elseif ($ty -eq 20) { $mod = $s }
        $p = $v + $ln
      }
      $ips = @($ips | Select-Object -Unique)
      if ($ips.Count -eq 0) { $ips = @($From) }
      $ip = $ips | Where-Object { Test-DansReseau $_ } | Select-Object -First 1
      if (-not $ip) { $ip = @($ips | Where-Object { $_ -notlike '169.254.*' }) + $ips | Select-Object -First 1 }
      $autres = @($ips | Where-Object { $_ -ne $ip })
      $rq = if ($autres.Count) { 'Autre adresse : ' + ($autres -join ', ') } else { '' }
      $m = if ($mod) { $mod } else { $modc }
      Add-Appareil $ip 'Ubiquiti' @{ Marque = 'Ubiquiti'; Modele = $m; Nom = $nom; Mac = $mac; Firmware = $fw; Remarque = $rq }
    }
    'MikroTik' {
      if ($N -le 4) { return }
      $p = 4; $ip = ''; $mac = ''; $fw = ''; $nom = ''; $board = ''
      while ($p + 4 -le $N) {
        $ty = [int]$Buf[$p] * 256 + $Buf[$p + 1]; $ln = [int]$Buf[$p + 2] * 256 + $Buf[$p + 3]; $v = $p + 4
        if ($v + $ln -gt $N) { break }
        $s = [Text.Encoding]::UTF8.GetString($Buf, $v, $ln)
        if ($ty -eq 1 -and $ln -eq 6) { $mac = (($Buf[$v..($v + 5)] | ForEach-Object { $_.ToString('X2') }) -join '-') }
        elseif ($ty -eq 5) { $nom = $s }
        elseif ($ty -eq 7) { $fw = $s }
        elseif ($ty -eq 12) { $board = $s }
        elseif ($ty -eq 17 -and $ln -eq 4) { $ip = '{0}.{1}.{2}.{3}' -f $Buf[$v], $Buf[$v + 1], $Buf[$v + 2], $Buf[$v + 3] }
        $p = $v + $ln
      }
      if (-not $ip) { $ip = $From }
      Add-Appareil $ip 'MikroTik' @{ Marque = 'MikroTik'; Modele = $board; Nom = $nom; Mac = $mac; Firmware = $fw }
    }
  }
}

# ---------------- Sockets ----------------
function New-Socket([int]$Port, [string[]]$Groupes) {
  $s = New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork, [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
  $s.SetSocketOption([Net.Sockets.SocketOptionLevel]::Socket, [Net.Sockets.SocketOptionName]::ReuseAddress, $true)
  $s.EnableBroadcast = $true
  try { $s.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Any, $Port))) }
  catch { $s.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0))) }
  foreach ($g in $Groupes) {
    foreach ($i in $Interfaces) {
      try {
        $opt = New-Object Net.Sockets.MulticastOption([Net.IPAddress]::Parse($g), [Net.IPAddress]::Parse($i.IPAddress))
        $s.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP, [Net.Sockets.SocketOptionName]::AddMembership, $opt)
      } catch {}
    }
  }
  try { $s.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP, [Net.Sockets.SocketOptionName]::MulticastTimeToLive, 4) } catch {}
  try { $s.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP, [Net.Sockets.SocketOptionName]::MulticastLoopback, $false) } catch {}
  return $s
}

function Send-Partout($S, [byte[]]$Data, [string]$Dest, [int]$Port) {
  $ep = New-Object Net.IPEndPoint([Net.IPAddress]::Parse($Dest), $Port)
  if ($Dest -eq '255.255.255.255') { try { [void]$S.SendTo($Data, $ep) } catch {}; return }
  foreach ($i in $Interfaces) {
    try {
      $S.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP, [Net.Sockets.SocketOptionName]::MulticastInterface, ([Net.IPAddress]::Parse($i.IPAddress)).GetAddressBytes())
      [void]$S.SendTo($Data, $ep)
    } catch {}
  }
}

$Utf8 = [Text.Encoding]::UTF8
function Get-OnvifProbe([string]$Type) {
  $id = [guid]::NewGuid()
  return $Utf8.GetBytes('<?xml version="1.0" encoding="UTF-8"?><e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope" xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing" xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:dn="http://www.onvif.org/ver10/network/wsdl" xmlns:tds="http://www.onvif.org/ver10/device/wsdl"><e:Header><w:MessageID>uuid:' + $id + '</w:MessageID><w:To e:mustUnderstand="true">urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To><w:Action e:mustUnderstand="true">http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action></e:Header><e:Body><d:Probe><d:Types>' + $Type + '</d:Types></d:Probe></e:Body></e:Envelope>')
}
function Get-DahuaProbe {
  $j = $Utf8.GetBytes('{"method":"DHDiscover.search","params":{"mac":"","uni":1}}')
  $h = New-Object byte[] 32
  $h[0] = 0x20; $h[4] = 0x44; $h[5] = 0x48; $h[6] = 0x49; $h[7] = 0x50
  $l = [BitConverter]::GetBytes([uint32]$j.Length)
  [Array]::Copy($l, 0, $h, 16, 4); [Array]::Copy($l, 0, $h, 24, 4)
  return [byte[]]($h + $j)
}

# ---------------- Pare-feu (temporaire) ----------------
$Admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$Regle = 'Trouve Camera (temporaire)'
if ($Admin) {
  Remove-NetFirewallRule -DisplayName $Regle -ErrorAction SilentlyContinue
  try { New-NetFirewallRule -DisplayName $Regle -Direction Inbound -Protocol UDP -Program (Get-Process -Id $PID).Path -Action Allow -Profile Any -ErrorAction Stop | Out-Null } catch {}
} else {
  Write-Host '  (Lancé sans droits administrateur : le pare-feu peut bloquer certaines réponses.)' -ForegroundColor DarkYellow
}

$Sockets = @()
$script:Arret = $false
try {
  $Sockets = @(
    @{ Proto = 'ONVIF'; S = (New-Socket 0 @()) },                          # envoi ONVIF, réponses directes
    @{ Proto = 'ONVIF'; S = (New-Socket 3702 @('239.255.255.250')) },      # écoute des « Hello » au démarrage
    @{ Proto = 'SADP';  S = (New-Socket 37020 @('239.255.255.250')) },     # Hikvision
    @{ Proto = 'Dahua'; S = (New-Socket 37810 @('239.255.255.251')) },     # Dahua
    @{ Proto = 'UPnP';  S = (New-Socket 0 @()) },                          # envoi UPnP
    @{ Proto = 'UPnP';  S = (New-Socket 1900 @('239.255.255.250')) },      # annonces UPnP
    @{ Proto = 'Bonjour'; S = (New-Socket 5353 @('224.0.0.251')) },        # Axis (Bonjour / mDNS)
    @{ Proto = 'Ubiquiti'; S = (New-Socket 0 @()) },                       # antennes Ubiquiti
    @{ Proto = 'MikroTik'; S = (New-Socket 5678 @()) }                     # antennes MikroTik (annonces)
  )

  function Send-Recherches {
    Send-Partout $Sockets[0].S (Get-OnvifProbe 'dn:NetworkVideoTransmitter') '239.255.255.250' 3702
    Send-Partout $Sockets[0].S (Get-OnvifProbe 'tds:Device') '239.255.255.250' 3702
    $sadp = $Utf8.GetBytes('<?xml version="1.0" encoding="utf-8"?><Probe><Uuid>' + ([guid]::NewGuid().ToString().ToUpper()) + '</Uuid><Types>inquiry</Types></Probe>')
    Send-Partout $Sockets[2].S $sadp '239.255.255.250' 37020
    $dh = Get-DahuaProbe
    Send-Partout $Sockets[3].S $dh '255.255.255.255' 37810
    Send-Partout $Sockets[3].S $dh '239.255.255.251' 37810
    $ssdp = $Utf8.GetBytes("M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 2`r`nST: ssdp:all`r`n`r`n")
    Send-Partout $Sockets[4].S $ssdp '239.255.255.250' 1900
    Send-Partout $Sockets[6].S (Get-MdnsQuery) '224.0.0.251' 5353
    Send-Partout $Sockets[7].S ([byte[]](1, 0, 0, 0)) '255.255.255.255' 10001
    Send-Partout $Sockets[7].S ([byte[]](1, 0, 0, 0)) '233.89.188.1' 10001
    Send-Partout $Sockets[8].S ([byte[]](0, 0, 0, 0)) '255.255.255.255' 5678
  }

  function Read-Sockets([int]$Ms, [switch]$Touche) {
    $fin = (Get-Date).AddMilliseconds($Ms)
    $buf = New-Object byte[] 65535
    while ((Get-Date) -lt $fin -and -not $script:Arret) {
      $rien = $true
      foreach ($e in $Sockets) {
        $s = $e.S
        while ($s.Available -gt 0) {
          $rien = $false
          [Net.EndPoint]$ep = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
          try { $n = $s.ReceiveFrom($buf, [ref]$ep); Read-Paquet $e.Proto $buf $n $ep.Address.ToString() } catch { break }
        }
      }
      if ($FichierArret -and (Test-Path -LiteralPath $FichierArret)) { $script:Arret = $true }
      if ($Touche) { try { if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); $script:Arret = $true } } catch {} }
      if ($rien) { Start-Sleep -Milliseconds 50 }
    }
  }

  # 1) Recherche par les protocoles des caméras (trouve aussi les caméras d'une autre plage)
  Write-Host '  Recherche des caméras et antennes (ONVIF, Hikvision, Dahua, Axis, Ubiquiti, MikroTik, UPnP)...' -ForegroundColor Cyan
  Send-Recherches; Read-Sockets 2000
  Send-Recherches; Read-Sockets ($Duree * 1000)

  # 2) Balayage de la plage du PC
  Write-Host '  Balayage du réseau du PC...' -ForegroundColor Cyan
  $cibles = New-Object System.Collections.ArrayList
  foreach ($i in $Interfaces) {
    if ($i.IPAddress -like '169.254.*') { continue }
    $p = [int]$i.PrefixLength; if ($p -lt 22) { $p = 24 }
    $m = Get-Masque $p
    $net = (ConvertTo-Num $i.IPAddress) -band $m
    $nb = [int64][math]::Pow(2, 32 - $p)
    for ($k = 1; $k -lt $nb - 1; $k++) { [void]$cibles.Add((ConvertTo-Ip ($net + $k))) }
  }
  $taches = New-Object System.Collections.ArrayList
  foreach ($c in $cibles) {
    if ($LocalIps -contains $c) { continue }
    $pg = New-Object Net.NetworkInformation.Ping
    [void]$taches.Add([pscustomobject]@{ Ip = $c; T = $pg.SendPingAsync($c, 500) })
  }
  if ($taches.Count) { try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($taches | ForEach-Object { $_.T }), 6000) } catch {} }
  foreach ($t in $taches) {
    if ($t.T.Status -eq 'RanToCompletion' -and $t.T.Result.Status -eq 'Success') { Add-Appareil $t.Ip 'Réseau' }
  }
  Read-Sockets 500

  Get-NetNeighbor -AddressFamily IPv4 | Where-Object {
    $_.State -notin 'Unreachable', 'Incomplete', 'Permanent' -and $_.LinkLayerAddress -and
    $_.LinkLayerAddress -ne '00-00-00-00-00-00' -and $_.LinkLayerAddress -ne 'FF-FF-FF-FF-FF-FF' -and
    $_.IPAddress -notmatch '^(22[4-9]|23\d)\.' -and -not $_.IPAddress.EndsWith('.255') -and ($up -contains $_.InterfaceIndex)
  } | ForEach-Object { Add-Appareil $_.IPAddress 'Réseau' @{ Mac = (Format-Mac $_.LinkLayerAddress) } }

  # 3) Ports des caméras sur les appareils joignables
  Write-Host '  Test des ports (web, vidéo RTSP, Hikvision, Dahua)...' -ForegroundColor Cyan
  $essais = New-Object System.Collections.ArrayList
  foreach ($o in @($Res.Values)) {
    if (-not (Test-DansReseau $o.Ip)) { continue }
    foreach ($pt in 80, 443, 554, 8000, 37777) {
      $tc = New-Object Net.Sockets.TcpClient
      [void]$essais.Add([pscustomobject]@{ O = $o; P = $pt; C = $tc; T = $tc.ConnectAsync($o.Ip, $pt) })
    }
  }
  if ($essais.Count) { try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($essais | ForEach-Object { $_.T }), 2000) } catch {} }
  foreach ($e in $essais) {
    if ($e.T.Status -eq 'RanToCompletion') { [void]$e.O.Ports.Add($e.P) }
    try { $e.C.Close() } catch {}
  }

  # 3 bis) Fiches UPnP : fabricant, modèle exact, n° de série (Axis, enregistreurs, etc.)
  $avecFiche = @($Res.Values | Where-Object { $_.Location -match '^http://' })
  if ($avecFiche.Count) {
    Write-Host '  Lecture des fiches des appareils (UPnP)...' -ForegroundColor Cyan
    try {
      Add-Type -AssemblyName System.Net.Http
      $hc = New-Object Net.Http.HttpClient
      $hc.Timeout = [TimeSpan]::FromSeconds(3)
      $lect = @($avecFiche | ForEach-Object { [pscustomobject]@{ O = $_; T = $hc.GetStringAsync($_.Location) } })
      try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($lect | ForEach-Object { $_.T }), 3500) } catch {}
      $connues = [ordered]@{ 'axis' = 'Axis'; 'hikvision' = 'Hikvision'; 'dahua' = 'Dahua'; 'hanwha|samsung techwin|wisenet' = 'Hanwha'; 'bosch' = 'Bosch'
                             'vivotek' = 'Vivotek'; 'uniview' = 'Uniview'; 'mobotix' = 'Mobotix'; 'avigilon' = 'Avigilon'
                             'ubiquiti|ubnt' = 'Ubiquiti'; 'mikrotik' = 'MikroTik'; 'cambium' = 'Cambium' }
      foreach ($l in $lect) {
        if ($l.T.Status -ne 'RanToCompletion') { continue }
        $x = $l.T.Result; $o = $l.O
        $fab = Get-Balise $x 'manufacturer'; $mod = Get-Balise $x 'modelName'; $nom = Get-Balise $x 'friendlyName'; $sn = Get-Balise $x 'serialNumber'
        $o.Upnp = (@($fab, $mod, $nom) | Where-Object { $_ } | Select-Object -Unique) -join ' · '
        foreach ($k in $connues.Keys) {
          if ($fab -match "(?i)$k") {
            if (-not $o.Marque) { $o.Marque = $connues[$k] }
            if (-not $o.Modele) { $o.Modele = $mod }
            if (-not $o.Nom -and $nom -ne $mod) { $o.Nom = $nom }
            if (-not $o.Serie) { $o.Serie = $sn }
            break
          }
        }
      }
    } catch {}
  }

  # 4) Mode écoute : on redémarre la caméra, elle s'annonce en démarrant
  if ($Ecoute) {
    Write-Host ''
    Write-Host '  MODE ÉCOUTE : débranche la caméra 10 secondes, puis rebranche-la.' -ForegroundColor Yellow
    $fin = if ($Journal) { 'Clique sur « Arrêter » pour finir avant.' } else { 'Appuie sur une touche pour arrêter.' }
    Write-Host ("  J'écoute pendant {0} minutes. {1}" -f [math]::Round($DureeEcoute / 60), $fin) -ForegroundColor Yellow
    $finEcoute = (Get-Date).AddSeconds($DureeEcoute)
    while ((Get-Date) -lt $finEcoute -and -not $script:Arret) {
      Send-Recherches
      Read-Sockets 10000 -Touche
      Write-Host '  ...' -ForegroundColor DarkGray
    }
  }
}
finally {
  foreach ($e in $Sockets) { try { $e.S.Close() } catch {} }
  if ($Admin) { Remove-NetFirewallRule -DisplayName $Regle -ErrorAction SilentlyContinue }
}

# ---------------- Tri : caméras / autres appareils ----------------
function Test-Radio($o) {
  foreach ($s in $SourcesRadio) { if ($o.Sources -contains $s) { return $true } }
  if ($MarquesRadio -contains $o.Marque) { return $true }
  if ($o.Mac -and ($MarquesRadio -contains (Get-MarqueMac $o.Mac))) { return $true }
  return $false
}
function Test-Camera($o) {
  if (Test-Radio $o) { return $false }
  foreach ($s in $SourcesCamera) { if ($o.Sources -contains $s) { return $true } }
  if ($o.Mac -and (Get-MarqueMac $o.Mac)) { return $true }
  if ($o.Ports -contains 554 -or $o.Ports -contains 37777) { return $true }
  if ($o.Upnp -match 'camera|ipcam|hikvision|dahua|axis|hanwha|wisenet|vivotek|uniview|bosch|onvif|nvr|dvr') { return $true }
  return $false
}
function Get-Lien($o) {
  if ($o.Port -and $o.Port -ne '80' -and $o.Port -ne '0') { return "http://$($o.Ip):$($o.Port)" }
  if ($o.Ports -contains 443 -and -not ($o.Ports -contains 80)) { return "https://$($o.Ip)" }
  return "http://$($o.Ip)"
}
function Get-IpSuggeree($o) {
  $p = 24
  if ($o.Masque -match '^\d+\.\d+\.\d+\.\d+$') { $p = Get-Prefixe $o.Masque; if ($p -lt 8 -or $p -gt 30) { $p = 24 } }
  $cam = ConvertTo-Num $o.Ip
  if ($p -le 24) {
    $base = $cam -band [int64]4294967040
    $cands = @(($base + 200), ($base + 201), ($base + 199))
  } else {
    $m = Get-Masque $p; $net = $cam -band $m; $taille = [int64][math]::Pow(2, 32 - $p)
    $cands = @(($net + $taille - 2), ($net + 1), ($net + 2))
  }
  foreach ($c in $cands) {
    $ip = ConvertTo-Ip $c
    if ($ip -ne $o.Ip -and $ip -ne $o.Passerelle) { return @($ip, (ConvertTo-Ip (Get-Masque $p))) }
  }
  return @((ConvertTo-Ip $cands[0]), (ConvertTo-Ip (Get-Masque $p)))
}

# Axis : le n° de série est l'adresse MAC
foreach ($o in @($Res.Values)) { if ($o.Marque -match '(?i)axis' -and -not $o.Serie -and $o.Mac) { $o.Serie = $o.Mac -replace '-', '' } }

$Tous = @($Res.Values | Sort-Object { [version]$_.Ip })
$Cams = @($Tous | Where-Object { Test-Camera $_ })
$Radios = @($Tous | Where-Object { Test-Radio $_ })
$Autres = @($Tous | Where-Object { -not (Test-Camera $_) -and -not (Test-Radio $_) })
$Carte = (Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.3' } | Select-Object -First 1).Name
if (-not $Carte) { $Carte = $Interfaces[0].InterfaceAlias }

# ---------------- Résumé à l'écran ----------------
Write-Host ''
Write-Host '  ===============================================' -ForegroundColor Cyan
if ($Cams.Count -eq 0) {
  Write-Host '  Aucune caméra trouvée.' -ForegroundColor Red
  $m = if ($Journal) { 'le « Mode écoute »' } else { 'le mode écoute (choix 2)' }
  Write-Host "  Essaie : PC branché directement sur la caméra, puis $m."
} else {
  Write-Host ('  {0} caméra(s) trouvée(s) :' -f $Cams.Count) -ForegroundColor Green
  foreach ($o in $Cams) {
    $mod = @($o.Modele, $o.Nom) | Where-Object { $_ } | Select-Object -First 1
    Write-Host ('   {0,-16} {1,-12} {2}' -f $o.Ip, $o.Marque, $mod)
    if (-not (Test-DansReseau $o.Ip)) {
      $sg = Get-IpSuggeree $o
      Write-Host ('      -> hors de ton réseau : mets ton PC en {0} masque {1}' -f $sg[0], $sg[1]) -ForegroundColor Yellow
    }
    if ($o.Remarque) { Write-Host ('      -> {0}' -f $o.Remarque) -ForegroundColor Yellow }
  }
}
if ($Radios.Count) {
  Write-Host ('  {0} antenne(s) radio trouvée(s) :' -f $Radios.Count) -ForegroundColor Green
  foreach ($o in $Radios) {
    $mod = @($o.Modele, $o.Nom) | Where-Object { $_ } | Select-Object -First 1
    Write-Host ('   {0,-16} {1,-12} {2}' -f $o.Ip, $o.Marque, $mod)
    if (-not (Test-DansReseau $o.Ip)) {
      $sg = Get-IpSuggeree $o
      Write-Host ('      -> hors de ton réseau : mets ton PC en {0} masque {1}' -f $sg[0], $sg[1]) -ForegroundColor Yellow
    }
  }
}
Write-Host ('  {0} autre(s) appareil(s) sur le réseau (détail dans le rapport).' -f $Autres.Count)

# ---------------- Rapport HTML ----------------
function E($s) { return [Net.WebUtility]::HtmlEncode([string]$s) }
$h = New-Object System.Text.StringBuilder
[void]$h.Append(@"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Trouve Caméra - $(Get-Date -Format 'dd/MM/yyyy HH:mm')</title>
<style>
body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#1d2433;background:#f6f7f9}
h1{font-size:22px;margin:0 0 4px} h2{font-size:17px;margin:28px 0 8px}
.sous{color:#667;margin-bottom:16px}
table{border-collapse:collapse;width:100%;background:#fff;box-shadow:0 1px 3px #0001}
th,td{padding:7px 10px;border-bottom:1px solid #e4e7ec;text-align:left;font-size:14px;vertical-align:top}
th{background:#eef1f5;font-weight:600}
a{color:#0b63c9;font-weight:600}
.hors td{background:#fff8e6}
.note{font-size:13px;color:#8a5a00}
code{background:#eef1f5;padding:2px 5px;border-radius:4px;font-size:13px}
.astuces{background:#fff;padding:12px 18px;box-shadow:0 1px 3px #0001;font-size:14px;line-height:1.6}
details summary{cursor:pointer;font-weight:600;margin:24px 0 8px}
.vide{padding:14px;background:#fff;color:#a33}
</style></head><body>
<h1>Trouve Caméra</h1>
<div class="sous">Recherche du $(Get-Date -Format 'dd/MM/yyyy à HH:mm') &middot; PC : $(E (($Interfaces | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength) ($($_.InterfaceAlias))" }) -join ', '))</div>
"@)

function Add-TableauHtml($Liste, [string]$Titre, [string]$Vide) {
  [void]$h.Append("<h2>$Titre ($($Liste.Count))</h2>")
  if ($Liste.Count -eq 0) { [void]$h.Append("<div class='vide'>$Vide</div>"); return }
  [void]$h.Append('<table><tr><th>Adresse IP</th><th>Marque</th><th>Modèle / nom</th><th>N° de série</th><th>MAC</th><th>Masque / passerelle</th><th>Ports ouverts</th><th>Trouvé par</th></tr>')
  foreach ($o in $Liste) {
    $hors = -not (Test-DansReseau $o.Ip)
    $mod = (@($o.Modele, $o.Nom) | Where-Object { $_ } | Select-Object -Unique) -join ' · '
    $note = ''
    if ($hors) {
      $sg = Get-IpSuggeree $o
      $note += "<div class='note'>Hors du réseau du PC. Pour l'ouvrir, mets ton PC en <b>$($sg[0])</b> masque <b>$($sg[1])</b> :<br><code>netsh interface ip set address `"$(E $Carte)`" static $($sg[0]) $($sg[1])</code><br>Pour revenir en automatique : <code>netsh interface ip set address `"$(E $Carte)`" dhcp</code></div>"
    }
    if ($o.Remarque) { $note += "<div class='note'>$(E $o.Remarque)</div>" }
    if ($o.Firmware) { $note += "<div style='font-size:12px;color:#667'>Firmware : $(E $o.Firmware)</div>" }
    $cls = if ($hors) { " class='hors'" } else { '' }
    $mp = (@($o.Masque, $o.Passerelle) | Where-Object { $_ }) -join ' / '
    [void]$h.Append("<tr$cls><td><a href='$(E (Get-Lien $o))' target='_blank'>$(E $o.Ip)</a>$note</td><td>$(E $o.Marque)</td><td>$(E $mod)</td><td>$(E $o.Serie)</td><td>$(E $o.Mac)</td><td>$(E $mp)</td><td>$(E (($o.Ports | Sort-Object) -join ', '))</td><td>$(E ($o.Sources -join ', '))</td></tr>")
  }
  [void]$h.Append('</table>')
}
Add-TableauHtml $Cams 'Caméras trouvées' 'Aucune caméra trouvée. Voir les astuces en bas de page.'
Add-TableauHtml $Radios 'Antennes radio' 'Aucune antenne Ubiquiti, MikroTik ou Cambium trouvée.'

[void]$h.Append("<details><summary>Autres appareils du réseau ($($Autres.Count))</summary>")
if ($Autres.Count) {
  [void]$h.Append('<table><tr><th>Adresse IP</th><th>MAC</th><th>Ports ouverts</th><th>Description UPnP</th><th>Trouvé par</th></tr>')
  foreach ($o in $Autres) {
    [void]$h.Append("<tr><td><a href='$(E (Get-Lien $o))' target='_blank'>$(E $o.Ip)</a></td><td>$(E $o.Mac)</td><td>$(E (($o.Ports | Sort-Object) -join ', '))</td><td>$(E $o.Upnp)</td><td>$(E ($o.Sources -join ', '))</td></tr>")
  }
  [void]$h.Append('</table>')
}
[void]$h.Append(@'
</details>
<h2>Astuces si la caméra n'apparaît pas</h2>
<div class="astuces">
<b>1.</b> Branche le PC directement sur la caméra (injecteur PoE ou switch seul), puis relance avec le <b>choix 2 (mode écoute)</b> et débranche/rebranche la caméra : en démarrant, beaucoup de caméras s'annoncent sur le réseau.<br>
<b>2.</b> Adresses par défaut (après une remise à zéro) : Hikvision <code>192.168.1.64</code> (anciennes : <code>192.0.0.64</code>) &middot; Dahua <code>192.168.1.108</code> &middot; Axis : DHCP, sinon <code>192.168.0.90</code> (n° de série = adresse MAC ; avec la fenêtre, bouton « Axis : donner une IP ») &middot; Uniview <code>192.168.1.13</code> &middot; Bosch <code>192.168.0.1</code> &middot; Hanwha/Wisenet : DHCP, sinon <code>192.168.1.100</code>.<br>
<b>3.</b> Logiciels des fabricants : SADP (Hikvision), ConfigTool (Dahua), AXIS IP Utility, Wisenet Device Manager (Hanwha), EZTools (Uniview), ONVIF Device Manager (toutes marques ONVIF).<br>
<b>4.</b> Si la caméra a ONVIF désactivé et n'est pas Hikvision/Dahua, elle n'apparaît que si elle est dans la plage du PC : essaie de mettre le PC dans la plage par défaut de la marque (astuce 2).
</div>
</body></html>
'@)

$dossier = Join-Path $PSScriptRoot 'Resultats'
New-Item -ItemType Directory -Force -Path $dossier | Out-Null
$fichier = Join-Path $dossier ('Recherche_{0}.html' -f (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'))
$h.ToString() | Out-File -FilePath $fichier -Encoding utf8
Write-Host ''
Write-Host "  Rapport : $fichier" -ForegroundColor Cyan

if ($Json) {
  $liste = foreach ($o in $Tous) {
    $hors = -not (Test-DansReseau $o.Ip)
    $sg = if ($hors) { Get-IpSuggeree $o } else { @('', '') }
    [pscustomobject]@{
      Ip = $o.Ip; Marque = $o.Marque; Modele = ((@($o.Modele, $o.Nom) | Where-Object { $_ } | Select-Object -Unique) -join ' · ')
      Serie = $o.Serie; Mac = $o.Mac; Masque = $o.Masque; Passerelle = $o.Passerelle
      Ports = (($o.Ports | Sort-Object) -join ', '); Sources = ($o.Sources -join ', ')
      Remarque = $o.Remarque; Firmware = $o.Firmware; Upnp = $o.Upnp; Lien = (Get-Lien $o)
      Camera = [bool](Test-Camera $o); Radio = [bool](Test-Radio $o); Hors = $hors; IpPc = $sg[0]; MasquePc = $sg[1]
    }
  }
  $sortie = [pscustomobject]@{ Rapport = $fichier; Carte = $Carte; Appareils = @($liste) }
  [IO.File]::WriteAllText($Json, ($sortie | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
}
if (-not $SansOuvrir) { Start-Process $fichier }
