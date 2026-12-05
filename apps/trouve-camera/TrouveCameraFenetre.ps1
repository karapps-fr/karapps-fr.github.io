<#
  Trouve Caméra : version en fenêtre.
  Lancer « Trouve Camera - Fenetre.bat ». Le moteur de recherche est TrouveCamera.ps1 (le même que la version texte).
#>
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$Dossier = $PSScriptRoot
$Moteur = Join-Path $Dossier 'TrouveCamera.ps1'
$Temp = Join-Path $env:TEMP 'TrouveCamera'
New-Item -ItemType Directory -Force -Path $Temp | Out-Null
$DossierSauvegarde = Join-Path $env:LOCALAPPDATA 'TrouveCamera'
New-Item -ItemType Directory -Force -Path $DossierSauvegarde | Out-Null
$FichierSauvegarde = Join-Path $DossierSauvegarde 'reseau_avant.json'
$Utf8 = New-Object Text.UTF8Encoding $false
$Admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$script:Proc = $null
$script:Data = $null
$script:Pos = 0
$script:Reste = ''
$script:Vus = New-Object 'System.Collections.Generic.HashSet[string]'

$Bleu = [Drawing.Color]::FromArgb(11, 99, 201)
$Jaune = [Drawing.Color]::FromArgb(255, 244, 214)
$Police = New-Object Drawing.Font('Segoe UI', 10)
$PoliceGras = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)

# ---------------- Fenêtre ----------------
$f = New-Object Windows.Forms.Form
$f.Text = 'Trouve Caméra'
$f.Size = New-Object Drawing.Size(1380, 780)
$f.MinimumSize = New-Object Drawing.Size(950, 560)
$f.StartPosition = 'CenterScreen'
$f.Font = $Police
$f.BackColor = [Drawing.Color]::FromArgb(246, 247, 249)

# Onglets (zone centrale)
$tabs = New-Object Windows.Forms.TabControl
$tabs.Dock = 'Fill'
$tabs.Padding = New-Object Drawing.Point(14, 5)
$tabCam = New-Object Windows.Forms.TabPage 'Caméras'
$tabRadio = New-Object Windows.Forms.TabPage 'Antennes radio'
$tabAutres = New-Object Windows.Forms.TabPage 'Autres appareils'
$tabJournal = New-Object Windows.Forms.TabPage 'Journal'
$tabAide = New-Object Windows.Forms.TabPage 'Explications'
$tabs.TabPages.AddRange(@($tabCam, $tabRadio, $tabAutres, $tabJournal, $tabAide))

function New-Grille([string[]]$Colonnes, [int[]]$Poids) {
  $g = New-Object Windows.Forms.DataGridView
  $g.Dock = 'Fill'
  $g.ReadOnly = $true
  $g.AllowUserToAddRows = $false
  $g.AllowUserToDeleteRows = $false
  $g.AllowUserToResizeRows = $false
  $g.RowHeadersVisible = $false
  $g.SelectionMode = 'FullRowSelect'
  $g.MultiSelect = $false
  $g.BackgroundColor = [Drawing.Color]::White
  $g.BorderStyle = 'None'
  $g.AutoSizeColumnsMode = 'Fill'
  $g.AutoSizeRowsMode = 'AllCells'
  $g.DefaultCellStyle.WrapMode = 'True'
  $g.DefaultCellStyle.Padding = New-Object Windows.Forms.Padding(3)
  $g.ColumnHeadersDefaultCellStyle.Font = $PoliceGras
  $g.EnableHeadersVisualStyles = $true
  $g.ColumnHeadersHeightSizeMode = 'AutoSize'
  for ($i = 0; $i -lt $Colonnes.Count; $i++) {
    $c = $g.Columns.Add("c$i", $Colonnes[$i])
    $g.Columns[$c].FillWeight = $Poids[$i]
  }
  return $g
}

$gCam = New-Grille @('Adresse IP', 'Marque', 'Modèle / nom', 'N° de série', 'Adresse MAC', 'Masque', 'Passerelle', 'Ports ouverts', 'Trouvée par', 'À savoir') @(95, 80, 130, 110, 120, 95, 95, 85, 95, 230)
$gRadio = New-Grille @('Adresse IP', 'Marque', 'Modèle / nom', 'N° de série', 'Adresse MAC', 'Masque', 'Passerelle', 'Ports ouverts', 'Trouvée par', 'À savoir') @(95, 80, 130, 110, 120, 95, 95, 85, 95, 230)
foreach ($g in $gCam, $gRadio) {
  $g.Columns[0].DefaultCellStyle.Font = $PoliceGras
  $g.Columns[0].DefaultCellStyle.ForeColor = $Bleu
}
$tabRadio.Controls.Add($gRadio)
$gAutres = New-Grille @('Adresse IP', 'Adresse MAC', 'Ports ouverts', 'Description (UPnP)', 'Trouvé par') @(90, 110, 90, 300, 100)

$lblVide = New-Object Windows.Forms.Label
$lblVide.Dock = 'Top'
$lblVide.Height = 0
$lblVide.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50)
$lblVide.Padding = New-Object Windows.Forms.Padding(8, 8, 8, 0)
$tabCam.Controls.Add($gCam)
$tabCam.Controls.Add($lblVide)
$tabAutres.Controls.Add($gAutres)

$txtJournal = New-Object Windows.Forms.TextBox
$txtJournal.Multiline = $true
$txtJournal.ReadOnly = $true
$txtJournal.ScrollBars = 'Vertical'
$txtJournal.Dock = 'Fill'
$txtJournal.Font = New-Object Drawing.Font('Consolas', 10)
$txtJournal.BackColor = [Drawing.Color]::White
$tabJournal.Controls.Add($txtJournal)

$web = New-Object Windows.Forms.WebBrowser
$web.Dock = 'Fill'
$web.ScriptErrorsSuppressed = $true
$tabAide.Controls.Add($web)
$aide = Join-Path $Dossier 'Explications.html'
if (Test-Path -LiteralPath $aide) { $web.Navigate($aide) }

# Barre du bas
$barre = New-Object Windows.Forms.StatusStrip
$lblEtat = New-Object Windows.Forms.ToolStripStatusLabel
$lblEtat.Spring = $true
$lblEtat.TextAlign = 'MiddleLeft'
$lblEtat.Text = 'Prêt. Branche le PC sur le réseau des caméras, puis clique sur « Recherche rapide ».'
$prog = New-Object Windows.Forms.ToolStripProgressBar
$prog.Style = 'Marquee'
$prog.Visible = $false
$prog.Size = New-Object Drawing.Size(160, 16)
[void]$barre.Items.Add($lblEtat)
[void]$barre.Items.Add($prog)

# Boutons
$boutons = New-Object Windows.Forms.FlowLayoutPanel
$boutons.Dock = 'Top'
$boutons.AutoSize = $true
$boutons.Padding = New-Object Windows.Forms.Padding(10, 4, 10, 8)
function New-Bouton([string]$Texte, [int]$Largeur, [bool]$Principal = $false) {
  $b = New-Object Windows.Forms.Button
  $b.Text = $Texte
  $b.Size = New-Object Drawing.Size($Largeur, 38)
  $b.Margin = New-Object Windows.Forms.Padding(0, 0, 8, 0)
  $b.FlatStyle = 'Flat'
  if ($Principal) {
    $b.BackColor = $Bleu; $b.ForeColor = [Drawing.Color]::White; $b.Font = $PoliceGras
    $b.FlatAppearance.BorderSize = 0
  } else {
    $b.BackColor = [Drawing.Color]::White
    $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(200, 205, 212)
  }
  $boutons.Controls.Add($b)
  return $b
}
$bRapide = New-Bouton 'Recherche rapide' 160 $true
$bEcoute = New-Bouton 'Mode écoute (3 min)' 170 $true
$bStop = New-Bouton 'Arrêter' 90
$bRapport = New-Bouton 'Rapport' 100
$bDossier = New-Bouton 'Historique' 110
$bPlage = New-Bouton 'Mettre mon PC dans sa plage' 230
$bRestaure = New-Bouton 'Remettre mon PC comme avant' 225
$bAxis = New-Bouton 'Axis : donner une IP' 170
$bStop.Enabled = $false
$bRapport.Enabled = $false

# En-tête
$entete = New-Object Windows.Forms.Panel
$entete.Dock = 'Top'
$entete.Height = 78
$titre = New-Object Windows.Forms.Label
$titre.Text = 'Trouve Caméra'
$titre.Font = New-Object Drawing.Font('Segoe UI', 17, [Drawing.FontStyle]::Bold)
$titre.AutoSize = $true
$titre.Location = New-Object Drawing.Point(10, 6)
$lblPc = New-Object Windows.Forms.Label
$lblPc.AutoSize = $true
$lblPc.Location = New-Object Drawing.Point(13, 46)
$lblPc.ForeColor = [Drawing.Color]::FromArgb(90, 100, 115)
$entete.Controls.Add($titre)
$entete.Controls.Add($lblPc)

$avert = New-Object Windows.Forms.Label
$avert.Dock = 'Top'
$avert.AutoSize = $false
$avert.Height = 0
$avert.BackColor = $Jaune
$avert.ForeColor = [Drawing.Color]::FromArgb(120, 80, 0)
$avert.Padding = New-Object Windows.Forms.Padding(12, 6, 12, 6)

$f.Controls.Add($tabs)
$f.Controls.Add($barre)
$f.Controls.Add($avert)
$f.Controls.Add($boutons)
$f.Controls.Add($entete)
$tabs.BringToFront()

# Menu clic droit sur une caméra
$menu = New-Object Windows.Forms.ContextMenuStrip
$mOuvrir = $menu.Items.Add('Ouvrir la page web de la caméra')
$mCopier = $menu.Items.Add("Copier l'adresse IP")
$mPlage = $menu.Items.Add('Mettre mon PC dans sa plage')
$mAxis = $menu.Items.Add('Axis : lui donner une nouvelle adresse IP')
$gCam.ContextMenuStrip = $menu
$gRadio.ContextMenuStrip = $menu
$menuAutres = New-Object Windows.Forms.ContextMenuStrip
$mOuvrir2 = $menuAutres.Items.Add('Ouvrir la page web')
$mCopier2 = $menuAutres.Items.Add("Copier l'adresse IP")
$gAutres.ContextMenuStrip = $menuAutres

# ---------------- Fonctions ----------------
function Update-InfosPc {
  $up = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { $_.ifIndex })
  $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and ($up -contains $_.InterfaceIndex) })
  if ($ips.Count -eq 0) { $t = 'Ton PC : aucune carte réseau connectée' }
  else { $t = 'Ton PC : ' + (($ips | ForEach-Object { '{0} / {1}  ({2})' -f $_.IPAddress, $_.PrefixLength, $_.InterfaceAlias }) -join '     ') }
  if (-not $Admin) { $t += '     ·  Sans droits administrateur' }
  $lblPc.Text = $t
}

function Update-Avertissement {
  $msgs = @()
  if (-not $Admin) { $msgs += "Sans droits administrateur : certaines caméras peuvent rester cachées et le PC ne peut pas changer de plage. Relance « Trouve Camera - Fenetre.bat » et accepte la demande de Windows." }
  if (Test-Path -LiteralPath $FichierSauvegarde) {
    $s = Get-Content -LiteralPath $FichierSauvegarde -Raw -Encoding UTF8 | ConvertFrom-Json
    $msgs += "Ta carte « $($s.Carte) » est encore en adresse fixe pour une caméra. Pense à cliquer sur « Remettre mon PC comme avant » à la fin de l'intervention."
  }
  $avert.Text = $msgs -join "`r`n"
  $avert.Height = if ($msgs.Count) { 12 + 42 * $msgs.Count } else { 0 }
  $bRestaure.Enabled = Test-Path -LiteralPath $FichierSauvegarde
}

function Get-Selection($Grille) {
  if ($Grille.SelectedRows.Count -eq 0) { return $null }
  return $Grille.SelectedRows[0].Tag
}

function Get-SelectionActive {
  if ($tabs.SelectedTab -eq $tabRadio) { return Get-Selection $gRadio }
  return Get-Selection $gCam
}

function Add-Ligne($o) {
  if ($o.Camera -or $o.Radio) {
    $g = if ($o.Radio) { $gRadio } else { $gCam }
    $info = @()
    if ($o.Hors) { $info += "Hors de la plage du PC : mets ton PC en $($o.IpPc) / $($o.MasquePc) (bouton ou clic droit)" }
    if ($o.Remarque) { $info += $o.Remarque }
    if ($o.Firmware) { $info += "Firmware $($o.Firmware)" }
    $i = $g.Rows.Add($o.Ip, $o.Marque, $o.Modele, $o.Serie, $o.Mac, $o.Masque, $o.Passerelle, $o.Ports, $o.Sources, ($info -join "`r`n"))
    $g.Rows[$i].Tag = $o
    if ($o.Hors -or ($o.Remarque -and $o.Remarque -notlike 'Autre adresse*')) { $g.Rows[$i].DefaultCellStyle.BackColor = $Jaune }
  } else {
    $i = $gAutres.Rows.Add($o.Ip, $o.Mac, $o.Ports, $o.Upnp, $o.Sources)
    $gAutres.Rows[$i].Tag = $o
  }
}

function Update-Onglets {
  $tabCam.Text = "Caméras ($($gCam.Rows.Count))"
  $tabRadio.Text = "Antennes radio ($($gRadio.Rows.Count))"
  $tabAutres.Text = "Autres appareils ($($gAutres.Rows.Count))"
}

function Set-EnCours([bool]$enCours) {
  $bRapide.Enabled = -not $enCours
  $bEcoute.Enabled = -not $enCours
  $bPlage.Enabled = -not $enCours
  $bStop.Enabled = $enCours
  $prog.Visible = $enCours
  if ($enCours) { $bRapport.Enabled = $false }
}

function Start-Recherche([bool]$ecoute) {
  if (-not (Test-Path -LiteralPath $Moteur)) {
    [void][Windows.Forms.MessageBox]::Show("Fichier introuvable : $Moteur`r`nGarde TrouveCamera.ps1 dans le même dossier que la fenêtre.", 'Trouve Caméra', 'OK', 'Error')
    return
  }
  $id = Get-Date -Format 'yyyyMMdd_HHmmss'
  $script:FJournal = Join-Path $Temp "journal_$id.txt"
  $script:FJson = Join-Path $Temp "resultat_$id.json"
  $script:FArret = Join-Path $Temp "arret_$id"
  $script:Pos = 0; $script:Reste = ''; $script:Data = $null
  $script:Vus.Clear()
  $gCam.Rows.Clear(); $gRadio.Rows.Clear(); $gAutres.Rows.Clear(); $txtJournal.Clear()
  $lblVide.Height = 0
  Update-Onglets
  Update-InfosPc
  $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Moteur`" -SansOuvrir -Journal `"$($script:FJournal)`" -Json `"$($script:FJson)`" -FichierArret `"$($script:FArret)`""
  if ($ecoute) { $arg += ' -Ecoute' }
  $psi = New-Object Diagnostics.ProcessStartInfo('powershell.exe', $arg)
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $script:Proc = [Diagnostics.Process]::Start($psi)
  $tabs.SelectedTab = $tabCam
  if ($ecoute) {
    $lblEtat.Text = "Mode écoute : débranche la caméra 10 secondes puis rebranche-la. Les caméras s'affichent dès qu'elles s'annoncent. « Arrêter » pour finir."
    [void][Windows.Forms.MessageBox]::Show("Mode écoute lancé pour 3 minutes.`r`n`r`n1. Débranche la caméra (ou son injecteur PoE) 10 secondes.`r`n2. Rebranche-la.`r`n3. Attends 1 à 2 minutes : en démarrant, elle s'annonce sur le réseau.`r`n`r`nClique sur « Arrêter » quand elle apparaît.", 'Mode écoute', 'OK', 'Information')
  } else {
    $lblEtat.Text = 'Recherche en cours (environ 20 secondes)...'
  }
  Set-EnCours $true
  $timer.Start()
}

function Read-Journal {
  if (-not (Test-Path -LiteralPath $script:FJournal)) { return }
  try {
    $fs = [IO.File]::Open($script:FJournal, 'Open', 'Read', 'ReadWrite')
    [void]$fs.Seek($script:Pos, 'Begin')
    $ms = New-Object IO.MemoryStream
    $fs.CopyTo($ms)
    $script:Pos = $fs.Position
    $fs.Close()
  } catch { return }
  $txt = $script:Reste + $Utf8.GetString($ms.ToArray())
  $lignes = $txt -split "`r?`n"
  $script:Reste = $lignes[-1]
  foreach ($l in $lignes[0..($lignes.Count - 2)]) {
    if ($l.StartsWith('##CAM|')) {
      $p = $l.Split('|')
      if ($script:Vus.Add($p[1])) {
        $estRadio = ($p.Count -gt 4 -and $p[4] -eq 'Radio')
        Add-Ligne ([pscustomobject]@{ Ip = $p[1]; Marque = $p[2]; Modele = $p[3]; Camera = (-not $estRadio); Radio = $estRadio; Hors = $false; Lien = "http://$($p[1])"; Sources = 'en cours...' })
        Update-Onglets
      }
      continue
    }
    if ($l -match '^\s*=+\s*$') { continue }
    $txtJournal.AppendText($l + "`r`n")
    if ($l.Trim() -and -not $l.StartsWith('  + ')) { $lblEtat.Text = $l.Trim() }
  }
}

function Complete-Recherche {
  $timer.Stop()
  Read-Journal
  Set-EnCours $false
  $gCam.Rows.Clear(); $gRadio.Rows.Clear(); $gAutres.Rows.Clear()
  if (-not (Test-Path -LiteralPath $script:FJson)) {
    $lblEtat.Text = "La recherche n'a pas abouti : regarde l'onglet Journal."
    $tabs.SelectedTab = $tabJournal
    return
  }
  $script:Data = Get-Content -LiteralPath $script:FJson -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($o in @($script:Data.Appareils)) { if ($o) { Add-Ligne $o } }
  Update-Onglets
  $bRapport.Enabled = [bool]$script:Data.Rapport
  $n = $gCam.Rows.Count
  if ($n -eq 0) {
    $lblVide.Text = "Aucune caméra trouvée. Branche le PC directement sur la caméra et essaie le « Mode écoute ». D'autres astuces dans l'onglet Explications."
    $lblVide.Height = 34
    $lblEtat.Text = 'Terminé : aucune caméra trouvée.'
  } else {
    $hors = @($script:Data.Appareils | Where-Object { $_.Camera -and $_.Hors }).Count
    $t = "Terminé : $n caméra(s) trouvée(s). Double-clic sur une ligne pour ouvrir sa page web."
    if ($hors) { $t += " $hors hors de la plage du PC (en jaune)." }
    $lblEtat.Text = $t
  }
  if ($gRadio.Rows.Count) {
    $lblEtat.Text += "  ·  $($gRadio.Rows.Count) antenne(s) radio (onglet Antennes radio)."
    if ($n -eq 0) { $tabs.SelectedTab = $tabRadio }
  }
}

# ---------------- Changer l'adresse du PC ----------------
function Invoke-Netsh([string[]]$Arguments) {
  $out = & netsh.exe @Arguments 2>&1
  return @{ Ok = ($LASTEXITCODE -eq 0); Texte = ($out -join ' ') }
}

function ConvertTo-Masque([int]$p) {
  $n = ([int64]4294967295 -shl (32 - $p)) -band [int64]4294967295
  return '{0}.{1}.{2}.{3}' -f (($n -shr 24) -band 255), (($n -shr 16) -band 255), (($n -shr 8) -band 255), ($n -band 255)
}
function ConvertTo-Num([string]$ip) {
  $b = ([Net.IPAddress]::Parse($ip)).GetAddressBytes()
  return ([int64]$b[0] -shl 24) + ([int64]$b[1] -shl 16) + ([int64]$b[2] -shl 8) + [int64]$b[3]
}
function ConvertTo-Ip([int64]$n) { return '{0}.{1}.{2}.{3}' -f (($n -shr 24) -band 255), (($n -shr 16) -band 255), (($n -shr 8) -band 255), ($n -band 255) }

function Get-CarteFilaire {
  $c = (Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.3' } | Select-Object -First 1).Name
  if (-not $c -and $script:Data) { $c = $script:Data.Carte }
  return $c
}

# Change l'adresse du PC en gardant l'ancien réglage (une seule sauvegarde : la toute première)
function Set-AdressePc([string]$carte, [string]$ip, [string]$masque) {
  if (-not (Test-Path -LiteralPath $FichierSauvegarde)) {
    $ifc = Get-NetIPInterface -InterfaceAlias $carte -AddressFamily IPv4 -ErrorAction SilentlyContinue
    $ipa = Get-NetIPAddress -InterfaceAlias $carte -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1
    $gw = (Get-NetRoute -InterfaceAlias $carte -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Select-Object -First 1).NextHop
    $m = if ($ipa) { ConvertTo-Masque $ipa.PrefixLength } else { '' }
    $sauve = [pscustomobject]@{ Carte = $carte; Dhcp = ($ifc.Dhcp -eq 'Enabled'); Ip = $ipa.IPAddress; Masque = $m; Passerelle = $gw; Date = (Get-Date -Format 'dd/MM/yyyy HH:mm') }
    [IO.File]::WriteAllText($FichierSauvegarde, ($sauve | ConvertTo-Json), $Utf8)
  }
  $r = Invoke-Netsh @('interface', 'ip', 'set', 'address', $carte, 'static', $ip, $masque)
  Update-Avertissement
  return $r
}

# ---------------- Axis : donner une adresse IP (méthode ARP/Ping) ----------------
function Show-AxisArp($sel) {
  if (-not $Admin) {
    [void][Windows.Forms.MessageBox]::Show("Il faut les droits administrateur.`r`nFerme la fenêtre et relance « Trouve Camera - Fenetre.bat » en acceptant la demande de Windows.", 'Trouve Caméra', 'OK', 'Warning')
    return
  }
  $carte = Get-CarteFilaire
  if (-not $carte) { [void][Windows.Forms.MessageBox]::Show('Aucune carte réseau filaire connectée : branche le câble sur la caméra (ou son switch).', 'Trouve Caméra', 'OK', 'Warning'); return }
  $ipa = Get-NetIPAddress -InterfaceAlias $carte -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1
  if (-not $ipa) {
    $q = "Ton PC n'a pas d'adresse sur la carte « $carte » (pas de box ni de serveur DHCP sur ce câble).`r`n`r`nJe le mets en 192.168.0.200 / 255.255.255.0 pour pouvoir donner une adresse à la caméra ?`r`n(« Remettre mon PC comme avant » à la fin.)"
    if ([Windows.Forms.MessageBox]::Show($q, 'Axis : donner une IP', 'YesNo', 'Question') -ne 'Yes') { return }
    $r = Set-AdressePc $carte '192.168.0.200' '255.255.255.0'
    if (-not $r.Ok) { [void][Windows.Forms.MessageBox]::Show("Windows a refusé le changement :`r`n$($r.Texte)", 'Trouve Caméra', 'OK', 'Error'); return }
    Start-Sleep -Seconds 3
    Update-InfosPc
    $ipa = Get-NetIPAddress -InterfaceAlias $carte -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1
    if (-not $ipa) { return }
  }
  $script:ArpPc = $ipa.IPAddress
  $script:ArpPrefixe = [int]$ipa.PrefixLength
  $masqueN = ConvertTo-Num (ConvertTo-Masque $script:ArpPrefixe)
  $pcN = ConvertTo-Num $script:ArpPc

  # Adresse proposée : .90 de la plage du PC (comme l'adresse par défaut Axis), ou la suivante libre
  $base = if ($script:ArpPrefixe -le 24) { $pcN -band [int64]4294967040 } else { $pcN -band $masqueN }
  $propose = ''
  $pg = New-Object Net.NetworkInformation.Ping
  foreach ($k in 90..99) {
    $c = ConvertTo-Ip ($base + $k)
    if ($c -eq $script:ArpPc -or (($base + $k) -band $masqueN) -ne ($pcN -band $masqueN)) { continue }
    try { if ($pg.Send($c, 300).Status -ne 'Success') { $propose = $c; break } } catch { $propose = $c; break }
  }

  $macInit = ''
  if ($sel -and $sel.Mac -and $sel.Marque -match '(?i)axis') { $macInit = $sel.Mac -replace '-', '' }

  $d = New-Object Windows.Forms.Form
  $d.Text = 'Axis : donner une adresse IP (méthode ARP/Ping)'
  $d.Size = New-Object Drawing.Size(660, 520)
  $d.FormBorderStyle = 'FixedDialog'
  $d.MaximizeBox = $false; $d.MinimizeBox = $false
  $d.StartPosition = 'CenterParent'
  $d.Font = $Police
  $d.BackColor = [Drawing.Color]::White

  $exp = New-Object Windows.Forms.Label
  $exp.Location = New-Object Drawing.Point(18, 14)
  $exp.Size = New-Object Drawing.Size(610, 125)
  $exp.Text = "Méthode Axis pour donner une adresse à une caméra dont on ne connaît pas l'adresse actuelle.`r`n`r`n1. Tape le n° de série de la caméra (S/N sur son étiquette : c'est aussi son adresse MAC, 12 caractères, ex. ACCC8E123456).`r`n2. Clique sur « Lancer », puis débranche et rebranche la caméra.`r`n3. Dans les 2 minutes après son démarrage, la caméra prend l'adresse choisie."
  $d.Controls.Add($exp)

  $l1 = New-Object Windows.Forms.Label; $l1.Text = 'N° de série / MAC :'; $l1.Location = New-Object Drawing.Point(18, 152); $l1.AutoSize = $true
  $tbMac = New-Object Windows.Forms.TextBox; $tbMac.Location = New-Object Drawing.Point(210, 149); $tbMac.Width = 220; $tbMac.Text = $macInit; $tbMac.CharacterCasing = 'Upper'
  $l2 = New-Object Windows.Forms.Label; $l2.Text = 'Adresse à lui donner :'; $l2.Location = New-Object Drawing.Point(18, 190); $l2.AutoSize = $true
  $tbIp = New-Object Windows.Forms.TextBox; $tbIp.Location = New-Object Drawing.Point(210, 187); $tbIp.Width = 220; $tbIp.Text = $propose
  $l3 = New-Object Windows.Forms.Label; $l3.Location = New-Object Drawing.Point(18, 226); $l3.AutoSize = $true
  $l3.ForeColor = [Drawing.Color]::FromArgb(90, 100, 115)
  $l3.Text = "Carte du PC : $carte  ($($script:ArpPc) / $(ConvertTo-Masque $script:ArpPrefixe)). L'adresse doit être dans cette plage."
  $etat = New-Object Windows.Forms.Label
  $etat.Location = New-Object Drawing.Point(18, 262)
  $etat.Size = New-Object Drawing.Size(610, 150)
  $etat.Font = $PoliceGras
  $d.Controls.AddRange(@($l1, $tbMac, $l2, $tbIp, $l3, $etat))

  $go = New-Object Windows.Forms.Button; $go.Text = 'Lancer'; $go.Size = New-Object Drawing.Size(130, 38); $go.Location = New-Object Drawing.Point(18, 425)
  $go.FlatStyle = 'Flat'; $go.BackColor = $Bleu; $go.ForeColor = [Drawing.Color]::White; $go.Font = $PoliceGras; $go.FlatAppearance.BorderSize = 0
  $ouvrir = New-Object Windows.Forms.Button; $ouvrir.Text = 'Ouvrir sa page'; $ouvrir.Size = New-Object Drawing.Size(150, 38); $ouvrir.Location = New-Object Drawing.Point(158, 425); $ouvrir.Visible = $false
  $fermer = New-Object Windows.Forms.Button; $fermer.Text = 'Fermer'; $fermer.Size = New-Object Drawing.Size(110, 38); $fermer.Location = New-Object Drawing.Point(518, 425)
  $d.Controls.AddRange(@($go, $ouvrir, $fermer))

  $script:ArpIp = ''; $script:ArpCarte = $carte; $script:ArpTache = $null
  $tArp = New-Object Windows.Forms.Timer
  $tArp.Interval = 1000

  $finArp = {
    $tArp.Stop()
    if ($script:ArpIp) { [void](Invoke-Netsh @('interface', 'ipv4', 'delete', 'neighbors', $script:ArpCarte, $script:ArpIp)) }
    $go.Enabled = $true; $tbMac.Enabled = $true; $tbIp.Enabled = $true
  }

  $go.Add_Click({
    $mac = ($tbMac.Text -replace '[^0-9A-Fa-f]', '').ToUpper()
    if ($mac.Length -ne 12) { $etat.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50); $etat.Text = 'Le n° de série doit faire 12 caractères (chiffres et lettres A à F).'; return }
    $ip = $tbIp.Text.Trim()
    $ok = $ip -match '^\d{1,3}(\.\d{1,3}){3}$'
    if ($ok) { try { $ipN = ConvertTo-Num $ip; $ok = (($ipN -band $masqueN) -eq ($pcN -band $masqueN)) -and $ip -ne $script:ArpPc } catch { $ok = $false } }
    if (-not $ok) { $etat.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50); $etat.Text = "Cette adresse n'est pas valable : elle doit être dans la plage du PC ($($script:ArpPc) / $(ConvertTo-Masque $script:ArpPrefixe)) et différente de l'adresse du PC."; return }
    $etat.ForeColor = [Drawing.Color]::FromArgb(29, 36, 51)
    $etat.Text = "Vérification que l'adresse $ip est libre..."
    $d.Refresh()
    $pg2 = New-Object Net.NetworkInformation.Ping
    $libre = $true
    try { if ($pg2.Send($ip, 600).Status -eq 'Success') { $libre = $false } } catch {}
    if (-not $libre) { $etat.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50); $etat.Text = "L'adresse $ip répond déjà : un autre appareil l'utilise. Choisis-en une autre."; return }
    $macT = (($mac -split '(..)' | Where-Object { $_ }) -join '-')
    [void](Invoke-Netsh @('interface', 'ipv4', 'delete', 'neighbors', $script:ArpCarte, $ip))
    $r = Invoke-Netsh @('interface', 'ipv4', 'add', 'neighbors', $script:ArpCarte, $ip, $macT)
    if (-not $r.Ok) { $etat.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50); $etat.Text = "Windows a refusé : $($r.Texte)"; return }
    $script:ArpIp = $ip; $script:ArpMac = $macT; $script:ArpDebut = Get-Date; $script:ArpTache = $null
    $go.Enabled = $false; $tbMac.Enabled = $false; $tbIp.Enabled = $false; $ouvrir.Visible = $false
    $etat.Text = "MAINTENANT : débranche la caméra (ou son injecteur PoE), attends 5 secondes, rebranche-la.`r`n`r`nJ'attends sa réponse..."
    $tArp.Start()
  })

  $tArp.Add_Tick({
    $ec = [int]((Get-Date) - $script:ArpDebut).TotalSeconds
    if ($script:ArpTache -and $script:ArpTache.IsCompleted) {
      if ($script:ArpTache.Status -eq 'RanToCompletion' -and $script:ArpTache.Result.Status -eq 'Success') {
        & $finArp
        $etat.ForeColor = [Drawing.Color]::FromArgb(20, 120, 50)
        $etat.Text = "Réussi ! La caméra Axis répond maintenant en $($script:ArpIp).`r`n`r`nElle garde cette adresse : si elle doit retourner sur le réseau du client, remets-lui l'adresse prévue depuis sa page web (Paramètres > Système > Réseau)."
        $script:ArpLien = "http://$($script:ArpIp)"
        $script:ArpIp = ''
        $ouvrir.Visible = $true
        return
      }
      $script:ArpTache = $null
    }
    if ($ec -ge 180) {
      & $finArp
      $script:ArpIp = ''
      $etat.ForeColor = [Drawing.Color]::FromArgb(170, 50, 50)
      $etat.Text = "Pas de réponse après 3 minutes. Vérifie :`r`n- le n° de série (étiquette S/N de la caméra) ;`r`n- que la caméra a bien été redémarrée pendant l'attente ;`r`n- que le PC et la caméra sont sur le même switch, sans routeur entre les deux.`r`nLa fonction ARP/Ping a pu être désactivée dans la caméra : il faut alors la remettre à zéro."
      return
    }
    if (-not $script:ArpTache) {
      $p3 = New-Object Net.NetworkInformation.Ping
      $script:ArpTache = $p3.SendPingAsync($script:ArpIp, 900, (New-Object byte[] 408))
    }
    $etat.Text = "MAINTENANT : débranche la caméra (ou son injecteur PoE), attends 5 secondes, rebranche-la.`r`n`r`nJ'attends sa réponse : $ec s sur 180 s (une caméra met 1 à 2 minutes à démarrer)."
  })

  $ouvrir.Add_Click({ if ($script:ArpLien) { Start-Process $script:ArpLien } })
  $fermer.Add_Click({ $d.Close() })
  $d.Add_FormClosing({ if ($tArp.Enabled -or $script:ArpIp) { & $finArp; $script:ArpIp = '' } })
  [void]$d.ShowDialog($f)
}

function Set-PlageCamera($o) {
  if (-not $o) { [void][Windows.Forms.MessageBox]::Show('Clique d''abord sur une caméra dans la liste.', 'Trouve Caméra'); return }
  if (-not $o.Hors) {
    [void][Windows.Forms.MessageBox]::Show("La caméra $($o.Ip) est déjà dans la plage de ton PC : double-clique dessus pour ouvrir sa page.", 'Trouve Caméra')
    return
  }
  if (-not $o.IpPc) { [void][Windows.Forms.MessageBox]::Show('Relance une recherche complète avant (la ligne est encore provisoire).', 'Trouve Caméra'); return }
  if (-not $Admin) {
    [void][Windows.Forms.MessageBox]::Show("Il faut les droits administrateur pour changer l'adresse du PC.`r`nFerme la fenêtre et relance « Trouve Camera - Fenetre.bat » en acceptant la demande de Windows.", 'Trouve Caméra', 'OK', 'Warning')
    return
  }
  $carte = $script:Data.Carte
  $q = "La carte réseau « $carte » de ton PC va passer en adresse fixe :`r`n`r`n    $($o.IpPc)   masque $($o.MasquePc)`r`n`r`npour pouvoir ouvrir la caméra $($o.Ip).`r`n`r`nPendant ce temps, cette carte n'aura plus Internet. À la fin, clique sur « Remettre mon PC comme avant ».`r`n`r`nOn y va ?"
  if ([Windows.Forms.MessageBox]::Show($q, 'Changer l''adresse du PC', 'YesNo', 'Question') -ne 'Yes') { return }

  $r = Set-AdressePc $carte $o.IpPc $o.MasquePc
  if (-not $r.Ok) {
    [void][Windows.Forms.MessageBox]::Show("Windows a refusé le changement :`r`n$($r.Texte)", 'Trouve Caméra', 'OK', 'Error')
    return
  }
  $lblEtat.Text = "Ton PC est en $($o.IpPc). Ouverture de la caméra $($o.Ip)..."
  Start-Sleep -Seconds 3
  Update-InfosPc
  Start-Process $o.Lien
}

function Restore-Reseau {
  if (-not (Test-Path -LiteralPath $FichierSauvegarde)) { return }
  if (-not $Admin) { [void][Windows.Forms.MessageBox]::Show('Il faut les droits administrateur : relance « Trouve Camera - Fenetre.bat ».', 'Trouve Caméra', 'OK', 'Warning'); return }
  $s = Get-Content -LiteralPath $FichierSauvegarde -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($s.Dhcp -or -not $s.Ip) {
    $r = Invoke-Netsh @('interface', 'ip', 'set', 'address', $s.Carte, 'dhcp')
    $quoi = 'en automatique (DHCP)'
  } else {
    $a = @('interface', 'ip', 'set', 'address', $s.Carte, 'static', $s.Ip, $s.Masque)
    if ($s.Passerelle) { $a += $s.Passerelle }
    $r = Invoke-Netsh $a
    $quoi = "en $($s.Ip)"
  }
  if ($r.Ok -or $r.Texte -match 'DHCP est d') {
    Remove-Item -LiteralPath $FichierSauvegarde -Force
    $lblEtat.Text = "Ta carte « $($s.Carte) » est remise $quoi, comme avant."
  } else {
    [void][Windows.Forms.MessageBox]::Show("Windows a refusé le changement :`r`n$($r.Texte)", 'Trouve Caméra', 'OK', 'Error')
  }
  Start-Sleep -Seconds 2
  Update-InfosPc
  Update-Avertissement
}

# ---------------- Événements ----------------
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 400
$timer.Add_Tick({
  Read-Journal
  if ($script:Proc -and $script:Proc.HasExited) { Complete-Recherche }
})

$bRapide.Add_Click({ Start-Recherche $false })
$bEcoute.Add_Click({ Start-Recherche $true })
$bStop.Add_Click({
  if ($script:FArret) { [IO.File]::WriteAllText($script:FArret, 'stop') }
  $lblEtat.Text = 'Arrêt demandé, fin de la recherche en cours...'
  $bStop.Enabled = $false
})
$bRapport.Add_Click({ if ($script:Data.Rapport) { Start-Process $script:Data.Rapport } })
$bDossier.Add_Click({
  $d = Join-Path $Dossier 'Resultats'
  New-Item -ItemType Directory -Force -Path $d | Out-Null
  Start-Process explorer.exe $d
})
$bPlage.Add_Click({ Set-PlageCamera (Get-SelectionActive) })
$bRestaure.Add_Click({ Restore-Reseau })
$bAxis.Add_Click({ Show-AxisArp (Get-Selection $gCam) })

$ouvrirLigne = { param($s, $e) if ($e.RowIndex -ge 0) { Start-Process $s.Rows[$e.RowIndex].Tag.Lien } }
$gCam.Add_CellDoubleClick($ouvrirLigne)
$gRadio.Add_CellDoubleClick($ouvrirLigne)
$gAutres.Add_CellDoubleClick($ouvrirLigne)
$selClicDroit = {
  param($s, $e)
  if ($e.Button -eq 'Right' -and $e.RowIndex -ge 0) { $s.ClearSelection(); $s.Rows[$e.RowIndex].Selected = $true }
}
$gCam.Add_CellMouseDown($selClicDroit)
$gRadio.Add_CellMouseDown($selClicDroit)
$gAutres.Add_CellMouseDown($selClicDroit)
$menu.Add_Opening({ $mAxis.Visible = ($menu.SourceControl -eq $gCam) })
$mOuvrir.Add_Click({ $o = Get-Selection $menu.SourceControl; if ($o) { Start-Process $o.Lien } })
$mCopier.Add_Click({ $o = Get-Selection $menu.SourceControl; if ($o) { [Windows.Forms.Clipboard]::SetText($o.Ip); $lblEtat.Text = "Adresse $($o.Ip) copiée." } })
$mPlage.Add_Click({ Set-PlageCamera (Get-Selection $menu.SourceControl) })
$mAxis.Add_Click({ Show-AxisArp (Get-Selection $gCam) })
$mOuvrir2.Add_Click({ $o = Get-Selection $gAutres; if ($o) { Start-Process $o.Lien } })
$mCopier2.Add_Click({ $o = Get-Selection $gAutres; if ($o) { [Windows.Forms.Clipboard]::SetText($o.Ip); $lblEtat.Text = "Adresse $($o.Ip) copiée." } })

$f.Add_FormClosing({
  if ($script:Proc -and -not $script:Proc.HasExited) { try { $script:Proc.Kill() } catch {} }
  if (Test-Path -LiteralPath $FichierSauvegarde) {
    $r = [Windows.Forms.MessageBox]::Show("Ton PC est encore en adresse fixe pour une caméra.`r`n`r`nLe remettre comme avant maintenant ?", 'Trouve Caméra', 'YesNo', 'Question')
    if ($r -eq 'Yes') { Restore-Reseau }
  }
})

Update-InfosPc
Update-Avertissement
Update-Onglets
[void]$f.ShowDialog()
