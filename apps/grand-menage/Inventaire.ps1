# Grand Menage - moteur d'inventaire, de notation du risque et de suppression.
# Aucune interface ici : ce fichier est charge par GrandMenage.ps1 (et par les tests).

$ErrorActionPreference = 'Continue'
$script:SigCache = @{}
$script:LastUse  = @{}
$script:Errors   = New-Object System.Collections.ArrayList

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------------------------------------------------------------- Outils communs

# Trouve le fichier reellement lance par une ligne de commande.
function Resolve-Exe([string]$cmd) {
    if (-not $cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
    $c = $c -replace '^\\\?\?\\', '' -replace '^(?i)\\SystemRoot\\', "$env:windir\" -replace '^(?i)system32\\', "$env:windir\System32\"
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 1) { $c = $c.Substring(1, $end - 1) }
    } else {
        $m = [regex]::Match($c, '^(.+?\.(exe|dll|sys|bat|cmd|ps1|vbs|js|scr|com|msi|pyw?|jar))(?=$|\s|,)', 'IgnoreCase')
        if ($m.Success) { $c = $m.Groups[1].Value } else { $c = ($c -split '\s')[0] }
    }
    if ($c -notmatch '[\\/]') {
        foreach ($d in "$env:windir\System32", $env:windir, "$env:windir\System32\drivers") {
            $p = Join-Path $d $c
            if (Test-Path -LiteralPath $p) { return $p }
            if (Test-Path -LiteralPath "$p.exe") { return "$p.exe" }
        }
    }
    return $c
}

# Si la commande passe par un interpreteur (cmd, rundll32...), renvoie le script ou la DLL vise.
function Resolve-Payload([string]$cmd) {
    $exe = Resolve-Exe $cmd
    if (-not $exe) { return $null }
    $leaf = [IO.Path]::GetFileName($exe).ToLower()
    if ($leaf -match '^(cmd|powershell|pwsh|wscript|cscript|mshta|rundll32|regsvr32|conhost)(\.exe)?$') {
        $full = [Environment]::ExpandEnvironmentVariables($cmd)
        $hits = [regex]::Matches($full, '[A-Za-z]:\\[^"*?<>|,]+?\.(dll|bat|cmd|ps1|vbs|js|hta|exe|scr)', 'IgnoreCase')
        foreach ($h in $hits) { if ([IO.Path]::GetFileName($h.Value).ToLower() -ne $leaf) { return $h.Value } }
    }
    return $exe
}

function Get-Sig([string]$path) {
    if (-not $path) { return @{ Etat = 'Aucun fichier'; Signataire = '' } }
    $key = $path.ToLower()
    if ($script:SigCache.ContainsKey($key)) { return $script:SigCache[$key] }
    $r = @{ Etat = 'Aucun fichier'; Signataire = '' }
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        if ($path -notmatch '\.(exe|dll|sys|scr|com|msi|ps1|cab|ocx)$') {
            $r.Etat = 'Non applicable'
        } else {
            try {
                $s = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
                switch ($s.Status) {
                    'Valid'        { $r.Etat = 'Signé' }
                    'NotSigned'    { $r.Etat = 'Non signé' }
                    'HashMismatch' { $r.Etat = 'Signature cassée' }
                    'NotTrusted'   { $r.Etat = 'Signature non approuvée' }
                    default        { $r.Etat = 'Signature illisible' }
                }
                if ($s.SignerCertificate) {
                    $r.Signataire = $s.SignerCertificate.GetNameInfo('SimpleName', $false)
                }
            } catch { $r.Etat = 'Signature illisible' }
        }
    }
    $script:SigCache[$key] = $r
    return $r
}

function Test-UserWritable([string]$p) {
    if (-not $p) { return $false }
    return $p -match '(?i)\\(AppData|Temp|Downloads|T[ée]l[ée]chargements|Users\\Public)\\|^[A-Z]:\\ProgramData\\|\\\$Recycle'
}

$script:RemoteTools = 'anydesk|teamviewer|rustdesk|ultraviewer|ammyy|supremo|splashtop|logmein|screenconnect|connectwise|vnc|radmin|remote utilities|parsec|chrome remote|remoting_host|atera|ninjarmm|dwagent|iperius|aeroadmin|getscreen|zohoassist|netsupport'

# Note de risque explicable. Ce n'est PAS un antivirus : ce sont des indices.
function Set-Risk($it, [bool]$autoStart = $false) {
    $score = 0
    $why = New-Object System.Collections.ArrayList
    $file = $it.Chemin
    $sig = Get-Sig $file
    $it.Signature = $sig.Etat
    if (-not $it.Editeur -and $sig.Signataire) { $it.Editeur = $sig.Signataire }
    $isMs = ($sig.Etat -eq 'Signé') -and ($sig.Signataire -match '^Microsoft')
    $interp = $it.Commande -match '(?i)(^|\\|")(powershell|pwsh|cmd|wscript|cscript|mshta|rundll32|regsvr32)(\.exe)?("|\s|$)'

    switch ($sig.Etat) {
        'Signature cassée'       { $score += 8; [void]$why.Add('Le fichier a été modifié après sa signature') }
        'Signature non approuvée'{ $score += 3; [void]$why.Add('Signature par un certificat non approuvé') }
        'Non signé'              { $score += 2; [void]$why.Add('Fichier non signé : éditeur non vérifiable') }
    }
    if (-not $isMs -and (Test-UserWritable $file)) {
        if ($sig.Etat -eq 'Signé') { $score += 1 } else { $score += 2 }
        [void]$why.Add('Placé dans un dossier modifiable sans droits administrateur')
    }
    if ($autoStart -and -not $isMs) { $score += 1; [void]$why.Add('Se lance tout seul') }
    if ($it.Commande -match '(?i)\s-(e|en|enc|encodedcommand)\s+[A-Za-z0-9+/=]{20,}|frombase64string|downloadstring|invoke-webrequest|\bIEX\b') {
        $score += 7; [void]$why.Add('Commande masquée ou qui télécharge du code')
    } elseif ($autoStart -and $interp -and (Test-UserWritable $it.Commande)) {
        $score += 3; [void]$why.Add('Script lancé depuis un dossier utilisateur')
    }
    if ($interp -and $it.Commande -match '(?i)mshta.+https?:|regsvr32.+https?:') { $score += 7; [void]$why.Add('Exécute du code venant d''Internet') }
    if ("$($it.Nom) $file $($it.Editeur)" -match "(?i)($script:RemoteTools)") {
        $score += 4; [void]$why.Add('Logiciel de prise en main à distance : à garder seulement si vous l''utilisez')
    }
    if ($it.Chemin -and $sig.Etat -eq 'Aucun fichier' -and $autoStart) { $score += 1; [void]$why.Add('Le fichier lancé est introuvable (reste d''une ancienne installation ?)') }

    $it.Score = $score
    Set-RiskLabel $it
    if ($why.Count) { $it.Raisons = (@($it.Raisons) + $why | Where-Object { $_ }) -join ' ; ' }
    elseif (-not $it.Raisons) { $it.Raisons = if ($isMs) { 'Signé par Microsoft' } elseif ($sig.Etat -eq 'Signé') { 'Éditeur vérifié' } else { 'Aucun indice particulier' } }
}

function Set-RiskLabel($it) {
    $it.Risque = if ($it.Score -ge 7) { '4 - Élevé' } elseif ($it.Score -ge 4) { '3 - À vérifier' } elseif ($it.Score -ge 2) { '2 - Faible' } else { '1 - OK' }
}

function New-Item2 {
    param($Categorie, $Nom, $Editeur = '', $Version = '', $Taille = $null, $Installe = $null, $Chemin = '', $Commande = '', $Etat = '', $Action = 'aucune', $Cle = '', $Raisons = '', $Systeme = $false)
    [pscustomobject]@{
        Coche = $false; Categorie = $Categorie; Nom = [string]$Nom; Editeur = [string]$Editeur; Version = [string]$Version
        Taille = $Taille; Installe = $Installe; Utilise = $null; Chemin = [string]$Chemin; Commande = [string]$Commande
        Etat = [string]$Etat; Action = $Action; Cle = [string]$Cle; Signature = ''; Score = 0; Risque = '1 - OK'
        Raisons = [string]$Raisons; Systeme = [bool]$Systeme; Nouveau = ''
    }
}

# Dates de derniere utilisation (UserAssist + Prefetch si administrateur)
function Initialize-LastUse {
    $script:LastUse = @{}
    $add = {
        param($name, $date)
        $k = $name.ToLower()
        if (-not $script:LastUse.ContainsKey($k) -or $script:LastUse[$k] -lt $date) { $script:LastUse[$k] = $date }
    }
    Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist' -EA SilentlyContinue | ForEach-Object {
        $count = Get-Item -LiteralPath (Join-Path $_.PSPath 'Count') -EA SilentlyContinue
        if (-not $count) { return }
        foreach ($v in $count.GetValueNames()) {
            $data = $count.GetValue($v)
            if ($data -isnot [byte[]] -or $data.Length -lt 68) { continue }
            $ft = [BitConverter]::ToInt64($data, 60)
            if ($ft -le 0) { continue }
            $chars = $v.ToCharArray()
            for ($i = 0; $i -lt $chars.Length; $i++) {
                $c = [int]$chars[$i]
                if (($c -ge 65 -and $c -le 90)) { $chars[$i] = [char](65 + (($c - 65 + 13) % 26)) }
                elseif (($c -ge 97 -and $c -le 122)) { $chars[$i] = [char](97 + (($c - 97 + 13) % 26)) }
            }
            $leaf = (-join $chars) -split '\\' | Select-Object -Last 1
            if ($leaf -match '\.exe$') { & $add $leaf ([DateTime]::FromFileTime($ft)) }
        }
    }
    Get-ChildItem "$env:windir\Prefetch" -Filter *.pf -EA SilentlyContinue | ForEach-Object {
        if ($_.Name -match '^(.+\.EXE)-[0-9A-F]+\.pf$') { & $add $matches[1] $_.LastWriteTime }
    }
}

# ---------------------------------------------------------------- Collecteurs

function Get-Programs {
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
    foreach ($root in $roots) {
        Get-ChildItem $root -EA SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty -LiteralPath $_.PSPath -EA SilentlyContinue
            if (-not $p.DisplayName) { return }
            $exe = $null
            if ($p.DisplayIcon) {
                $ic = ($p.DisplayIcon -replace ',\s*-?\d+$', '').Trim('"')
                if ($ic -match '\.exe$' -and (Test-Path -LiteralPath $ic)) { $exe = $ic }
            }
            $loc = if ($p.InstallLocation) { $p.InstallLocation.Trim('"').TrimEnd('\') } else { '' }
            if (-not $exe -and $loc -and (Test-Path -LiteralPath $loc)) {
                $exe = Get-ChildItem -LiteralPath $loc -Filter *.exe -File -EA SilentlyContinue |
                    Where-Object Name -notmatch '(?i)unins|setup|crash|update' | Sort-Object Length -Descending |
                    Select-Object -First 1 -ExpandProperty FullName
            }
            if (-not $exe) { $u = Resolve-Exe $p.UninstallString; if ($u -and $u -notmatch '(?i)msiexec') { $exe = $u } }
            $date = $null
            if ($p.InstallDate -match '^\d{8}$') { try { $date = [datetime]::ParseExact($p.InstallDate, 'yyyyMMdd', $null) } catch {} }
            $size = if ($p.EstimatedSize) { [math]::Round($p.EstimatedSize / 1024, 1) } else { $null }
            $sys = ($p.SystemComponent -eq 1) -or [bool]$p.ParentKeyName
            $it = New-Item2 -Categorie 'Programmes' -Nom $p.DisplayName -Editeur $p.Publisher -Version $p.DisplayVersion -Taille $size -Installe $date `
                -Chemin $exe -Commande $p.UninstallString -Etat $(if ($sys) { 'Composant caché' } else { 'Installé' }) `
                -Action 'programme' -Cle $_.PSPath -Systeme $sys
            Set-Risk $it
            if ($exe) { $it.Utilise = $script:LastUse[[IO.Path]::GetFileName($exe).ToLower()] }
            $it
        }
    }
}

function Get-StoreApps {
    $all = Get-AppxPackage -EA SilentlyContinue
    foreach ($a in $all) {
        $sys = $a.NonRemovable -or $a.IsFramework -or $a.SignatureKind -eq 'System'
        $name = $a.Name
        try {
            $m = Get-AppxPackageManifest -Package $a.PackageFullName -EA Stop
            $d = $m.Package.Properties.DisplayName
            if ($d -and $d -notmatch '^ms-resource') { $name = "$d ($($a.Name))" }
        } catch {}
        $pub = if ($a.Publisher -match 'CN=([^,]+)') { $matches[1].Trim('"') } else { $a.Publisher }
        if ($pub -match '^[0-9A-F-]{36}$') { $pub = ($a.Name -split '\.')[0] }
        $it = New-Item2 -Categorie 'Applis Microsoft Store' -Nom $name -Editeur $pub -Version $a.Version -Chemin $a.InstallLocation `
            -Etat $(if ($sys) { 'Composant Windows' } else { 'Installé' }) -Action 'store' -Cle $a.PackageFullName -Systeme $sys
        $it.Signature = [string]$a.SignatureKind
        if ($a.SignatureKind -notin 'Store', 'System') {
            $it.Score = if ($a.IsDevelopmentMode) { 4 } else { 2 }
            $it.Raisons = 'Appli installée hors du Microsoft Store'
        } else { $it.Raisons = 'Distribuée par le Store ou Windows' }
        Set-RiskLabel $it
        $it
    }
}

function Get-StartupItems {
    $approvedState = {
        param($hive, $sub, $name)
        $k = "${hive}:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\$sub"
        $v = (Get-ItemProperty -LiteralPath $k -EA SilentlyContinue).$name
        if ($v -is [byte[]] -and ($v[0] % 2) -eq 1) { 'Désactivé' } else { 'Actif' }
    }
    $runs = @(
        @('HKCU', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'Run'),
        @('HKCU', 'SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce', ''),
        @('HKLM', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'Run'),
        @('HKLM', 'SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce', ''),
        @('HKLM', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'Run32'),
        @('HKCU', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run', ''),
        @('HKLM', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run', ''))
    foreach ($r in $runs) {
        $path = "$($r[0]):\$($r[1])"
        $key = Get-Item -LiteralPath $path -EA SilentlyContinue
        if (-not $key) { continue }
        foreach ($n in $key.GetValueNames()) {
            if (-not $n) { continue }
            $cmd = [string]$key.GetValue($n)
            $state = if ($r[2]) { & $approvedState $r[0] $r[2] $n } else { 'Actif' }
            $it = New-Item2 -Categorie 'Démarrage automatique' -Nom $n -Chemin (Resolve-Payload $cmd) -Commande $cmd -Etat $state `
                -Action 'demarrage' -Cle (@($r[0], $r[1], $r[2], $n) -join '|')
            Set-Risk $it $true
            $it
        }
    }
    $wsh = New-Object -ComObject WScript.Shell
    $folders = @(
        @('HKCU', [Environment]::GetFolderPath('Startup')),
        @('HKLM', [Environment]::GetFolderPath('CommonStartup')))
    foreach ($f in $folders) {
        Get-ChildItem -LiteralPath $f[1] -File -Force -EA SilentlyContinue | Where-Object Name -ne 'desktop.ini' | ForEach-Object {
            $target = $_.FullName; $cmd = $_.FullName
            if ($_.Extension -eq '.lnk') {
                $l = $wsh.CreateShortcut($_.FullName)
                if ($l.TargetPath) { $cmd = "`"$($l.TargetPath)`" $($l.Arguments)"; $target = Resolve-Payload $cmd }
            }
            $it = New-Item2 -Categorie 'Démarrage automatique' -Nom $_.Name -Chemin $target -Commande $cmd `
                -Etat (& $approvedState $f[0] 'StartupFolder' $_.Name) -Action 'demarrage-fichier' -Cle (@($f[0], $_.FullName) -join '|')
            Set-Risk $it $true
            $it
        }
    }
}

function Get-Tasks {
    Get-ScheduledTask -EA SilentlyContinue | ForEach-Object {
        $t = $_
        $exec = $t.Actions | Where-Object Execute | Select-Object -First 1
        $cmd = if ($exec) { "$($exec.Execute) $($exec.Arguments)".Trim() } else { '' }
        $sys = $t.TaskPath -like '\Microsoft\*'
        $it = New-Item2 -Categorie 'Tâches planifiées' -Nom $t.TaskName -Editeur $t.Author -Chemin (Resolve-Payload $cmd) -Commande $cmd `
            -Etat $(if ($t.State -eq 'Disabled') { 'Désactivé' } else { 'Actif' }) -Action 'tache' -Cle "$($t.TaskPath)|$($t.TaskName)" -Systeme $sys
        if ($it.Editeur -like '$(*') { $it.Editeur = 'Microsoft' }
        if ($cmd) { Set-Risk $it $true } else { $it.Raisons = 'Composant interne (pas de programme externe)' }
        $it
    }
}

function Get-Services2 {
    Get-CimInstance Win32_Service -EA SilentlyContinue | ForEach-Object {
        $exe = Resolve-Exe $_.PathName
        $it = New-Item2 -Categorie 'Services' -Nom $_.DisplayName -Chemin $exe -Commande $_.PathName `
            -Etat $(if ($_.StartMode -eq 'Disabled') { 'Désactivé' } elseif ($_.State -eq 'Running') { 'En cours' } else { 'Arrêté' }) `
            -Action 'service' -Cle $_.Name
        Set-Risk $it ($_.StartMode -eq 'Auto')
        if ($_.PathName -and $_.PathName -notmatch '^"' -and $exe -match ' ' -and $exe -notmatch "^(?i)$([regex]::Escape($env:windir))") {
            $it.Score += 2; Set-RiskLabel $it; $it.Raisons += ' ; Chemin sans guillemets (faille connue)'
        }
        $sig = Get-Sig $exe
        $it.Systeme = ($exe -like "$env:windir\*") -and ($sig.Signataire -match '^Microsoft')
        $it
    }
}

function Get-Drivers {
    Get-CimInstance Win32_SystemDriver -EA SilentlyContinue | Where-Object PathName | ForEach-Object {
        $exe = Resolve-Exe $_.PathName
        $sig = Get-Sig $exe
        $it = New-Item2 -Categorie 'Pilotes' -Nom $_.DisplayName -Chemin $exe -Commande $_.PathName `
            -Etat $(if ($_.State -eq 'Running') { 'En cours' } else { 'Arrêté' }) -Cle $_.Name `
            -Systeme ($sig.Signataire -match '^Microsoft')
        Set-Risk $it
        $it
    }
}

function Get-ChromiumExtensions {
    $browsers = @(
        @('Chrome', "$env:LOCALAPPDATA\Google\Chrome\User Data"),
        @('Edge', "$env:LOCALAPPDATA\Microsoft\Edge\User Data"),
        @('Brave', "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data"),
        @('Vivaldi', "$env:LOCALAPPDATA\Vivaldi\User Data"),
        @('Opera', "$env:APPDATA\Opera Software"))
    foreach ($b in $browsers) {
        if (-not (Test-Path -LiteralPath $b[1])) { continue }
        Get-ChildItem -LiteralPath $b[1] -Directory -EA SilentlyContinue | ForEach-Object {
            $profil = $_.Name
            $extRoot = Join-Path $_.FullName 'Extensions'
            Get-ChildItem -LiteralPath $extRoot -Directory -EA SilentlyContinue | Where-Object Name -match '^[a-p]{32}$' | ForEach-Object {
                $id = $_.Name
                $ver = Get-ChildItem -LiteralPath $_.FullName -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if (-not $ver) { return }
                try { $m = Get-Content -LiteralPath (Join-Path $ver.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return }
                $name = [string]$m.name
                if ($name -match '^__MSG_(.+)__$') {
                    $msg = $matches[1]
                    foreach ($lang in 'fr', 'fr_FR', $m.default_locale, 'en', 'en_US') {
                        if (-not $lang) { continue }
                        $f = Join-Path $ver.FullName "_locales\$lang\messages.json"
                        if (Test-Path -LiteralPath $f) {
                            try {
                                $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json
                                if ($j.$msg.message) { $name = $j.$msg.message; break }
                            } catch {}
                        }
                    }
                }
                $perms = @($m.permissions) + @($m.host_permissions) + @($m.content_scripts | ForEach-Object { $_.matches }) | ForEach-Object { [string]$_ }
                $score = 0; $why = @()
                if ($perms -match '<all_urls>|^\*://\*/|^https?://\*/') { $score += 2; $why += 'Peut lire et modifier toutes les pages web' }
                if ($perms -contains 'cookies') { $score += 1; $why += 'Accès aux cookies (sessions ouvertes)' }
                if ($perms -match '^(webRequest|webRequestBlocking|proxy|debugger)$') { $score += 1; $why += 'Peut surveiller ou détourner le trafic' }
                if ($perms -match '^(nativeMessaging)$') { $score += 1; $why += 'Communique avec un programme du PC' }
                if ($perms -match '^(history|clipboardRead|management)$') { $score += 1; $why += 'Accès à l''historique, au presse-papiers ou aux autres extensions' }
                $it = New-Item2 -Categorie 'Extensions navigateur' -Nom $name -Editeur "$($b[0]) / $profil" -Version $m.version -Chemin $ver.FullName `
                    -Installe $_.CreationTime -Etat 'Installé' -Action 'extension' -Cle "$($b[0])|$id"
                $it.Score = $score; Set-RiskLabel $it
                $it.Raisons = if ($why) { $why -join ' ; ' } else { 'Permissions limitées' }
                $it
            }
            # Extensions chargees "non empaquetees" : technique courante des malwares
            foreach ($pf in 'Preferences', 'Secure Preferences') {
                $f = Join-Path $_.FullName $pf
                if (-not (Test-Path -LiteralPath $f)) { continue }
                try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
                if (-not $j.extensions.settings) { continue }
                foreach ($prop in $j.extensions.settings.PSObject.Properties) {
                    if ($prop.Value.location -ne 4 -or -not $prop.Value.path) { continue }
                    $it = New-Item2 -Categorie 'Extensions navigateur' -Nom "Extension non empaquetée : $(Split-Path $prop.Value.path -Leaf)" `
                        -Editeur "$($b[0]) / $profil" -Chemin $prop.Value.path -Etat 'Installé' -Action 'extension' -Cle "$($b[0])|$($prop.Name)"
                    $it.Score = 5; Set-RiskLabel $it
                    $it.Raisons = 'Chargée à la main en mode développeur, hors boutique officielle'
                    $it
                }
            }
        }
    }
    Get-ChildItem "$env:APPDATA\Mozilla\Firefox\Profiles" -Directory -EA SilentlyContinue | ForEach-Object {
        $f = Join-Path $_.FullName 'extensions.json'
        if (-not (Test-Path -LiteralPath $f)) { return }
        try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return }
        foreach ($a in $j.addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' }) {
            $it = New-Item2 -Categorie 'Extensions navigateur' -Nom $a.defaultLocale.name -Editeur 'Firefox' -Version $a.version -Chemin $a.path `
                -Etat $(if ($a.active) { 'Actif' } else { 'Désactivé' }) -Action 'extension' -Cle "Firefox|$($a.id)"
            if ($a.userPermissions.origins -contains '<all_urls>') { $it.Score = 2; $it.Raisons = 'Peut lire et modifier toutes les pages web' }
            Set-RiskLabel $it
            $it
        }
    }
}

function Get-DevPackages {
    $pyRoots = @()
    $pyRoots += Get-ChildItem "$env:LOCALAPPDATA\Programs\Python", "$env:ProgramFiles\Python*" -Directory -EA SilentlyContinue | ForEach-Object FullName
    $pyRoots += Get-ChildItem "$env:APPDATA\Python" -Directory -EA SilentlyContinue | ForEach-Object FullName
    foreach ($r in $pyRoots) {
        foreach ($sp in "$r\Lib\site-packages", "$r\site-packages") {
            Get-ChildItem -LiteralPath $sp -Directory -Filter *.dist-info -EA SilentlyContinue | ForEach-Object {
                if ($_.Name -match '^(.+?)-([^-]+)\.dist-info$') {
                    New-Item2 -Categorie 'Modules de développement' -Nom $matches[1] -Editeur "Python ($(Split-Path $r -Leaf))" -Version $matches[2] `
                        -Installe $_.CreationTime -Chemin $_.FullName -Etat 'Installé' -Action 'pip' -Cle "$r|$($matches[1])" -Raisons 'Bibliothèque Python'
                }
            }
        }
    }
    Get-ChildItem "$env:APPDATA\npm\node_modules" -Directory -EA SilentlyContinue | ForEach-Object {
        New-Item2 -Categorie 'Modules de développement' -Nom $_.Name -Editeur 'npm (global)' -Installe $_.CreationTime -Chemin $_.FullName `
            -Etat 'Installé' -Action 'dossier' -Cle $_.FullName -Raisons 'Module Node.js'
    }
    Get-ChildItem "$env:USERPROFILE\.vscode\extensions" -Directory -EA SilentlyContinue | ForEach-Object {
        New-Item2 -Categorie 'Modules de développement' -Nom $_.Name -Editeur 'Extension VS Code' -Installe $_.CreationTime -Chemin $_.FullName `
            -Etat 'Installé' -Action 'vscode' -Cle ($_.Name -replace '-\d+\.\d+.*$', '') -Raisons 'Extension Visual Studio Code'
    }
    Get-ChildItem 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss' -EA SilentlyContinue | ForEach-Object {
        $p = Get-ItemProperty -LiteralPath $_.PSPath
        New-Item2 -Categorie 'Modules de développement' -Nom $p.DistributionName -Editeur 'Linux (WSL)' -Chemin $p.BasePath -Etat 'Installé' -Raisons 'Système Linux dans Windows'
    }
}

function Get-FolderSizeMB([string]$path) {
    $sum = (Get-ChildItem -LiteralPath $path -Recurse -File -Force -EA SilentlyContinue | Measure-Object Length -Sum).Sum
    [math]::Round(($sum / 1MB), 1)
}

# Logiciels qui ne sont declares nulle part : portables, restes de desinstallation, installateurs.
function Get-Unregistered($known) {
    $knownPaths = @($known | ForEach-Object { $_.Chemin; if ($_.Commande) { Resolve-Exe $_.Commande } } |
        Where-Object { $_ -and $_ -match '^[A-Za-z]:\\' -and $_ -notmatch '(?i)msiexec' } | ForEach-Object { $_.ToLower() })
    $knownPaths += @(Get-ChildItem 'HKCU:\SOFTWARE\Python\PythonCore\*\InstallPath', 'HKLM:\SOFTWARE\Python\PythonCore\*\InstallPath' -EA SilentlyContinue |
        ForEach-Object { $_.GetValue('') } | Where-Object { $_ } | ForEach-Object { (Join-Path $_ 'python.exe').ToLower() })
    $isKnown = {
        param($dir)
        $d = $dir.ToLower().TrimEnd('\') + '\'
        foreach ($k in $knownPaths) { if ($k.StartsWith($d) -or ($k + '\') -eq $d) { return $true } }
        return $false
    }
    $skip = '^(?i)(Windows.*|Program Files.*|ProgramData|Users|\$.*|System Volume Information|Recovery|PerfLogs|Config\.Msi|Documents and Settings|OneDriveTemp|Common Files|ModifiableWindowsApps|WindowsApps|Microsoft.*|Reference Assemblies|MSBuild|dotnet|IIS.*|Internet Explorer|Hyper-V)$'
    $roots = @("$env:ProgramFiles", "${env:ProgramFiles(x86)}", "$env:LOCALAPPDATA\Programs")
    $roots += Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -gt 0 } | ForEach-Object Root
    foreach ($root in $roots) {
        Get-ChildItem -LiteralPath $root -Directory -EA SilentlyContinue | Where-Object { $_.Name -notmatch $skip } | ForEach-Object {
            $dir = $_
            if (& $isKnown $dir.FullName) { return }
            $exe = Get-ChildItem -LiteralPath $dir.FullName -Filter *.exe -File -Recurse -Depth 2 -EA SilentlyContinue |
                Sort-Object Length -Descending | Select-Object -First 1
            if (-not $exe) { return }
            $it = New-Item2 -Categorie 'Portables et restes' -Nom $dir.Name -Taille (Get-FolderSizeMB $dir.FullName) -Installe $dir.CreationTime `
                -Chemin $exe.FullName -Etat 'Non déclaré' -Action 'dossier' -Cle $dir.FullName -Raisons 'Dossier avec programme, non déclaré dans Windows'
            Set-Risk $it
            $it.Utilise = $script:LastUse[$exe.Name.ToLower()]
            $it
        }
    }
    $places = @("$env:USERPROFILE\Downloads", [Environment]::GetFolderPath('Desktop'), $env:TEMP)
    foreach ($place in $places) {
        Get-ChildItem -LiteralPath $place -File -Recurse -Depth 1 -EA SilentlyContinue |
            Where-Object Extension -match '^\.(exe|msi|bat|cmd|ps1|vbs|js|jse|wsf|hta|scr|jar|com|pif|iso|img)$' | ForEach-Object {
            $it = New-Item2 -Categorie 'Installateurs et scripts' -Nom $_.Name -Taille ([math]::Round($_.Length / 1MB, 1)) -Installe $_.CreationTime `
                -Chemin $_.FullName -Etat 'Fichier' -Action 'fichier' -Cle $_.FullName
            Set-Risk $it
            if ($_.Extension -match '^\.(scr|pif|hta|vbs|jse|wsf)$') { $it.Score += 4; Set-RiskLabel $it; $it.Raisons += ' ; Type de fichier souvent utilisé par les virus' }
            $it
        }
    }
}

function Get-Ports {
    $conns = Get-NetTCPConnection -State Listen -EA SilentlyContinue |
        Where-Object { $_.LocalAddress -notmatch '^(127\.|::1$)' } | Group-Object OwningProcess
    foreach ($g in $conns) {
        $p = Get-Process -Id ([int]$g.Name) -EA SilentlyContinue
        if (-not $p) { continue }
        $ports = ($g.Group.LocalPort | Sort-Object -Unique) -join ', '
        $path = $p.Path
        $it = New-Item2 -Categorie 'Ports ouverts (réseau)' -Nom "$($p.ProcessName) - port $ports" -Chemin $path -Etat 'En écoute' -Action 'processus' -Cle "$($p.Id)|$($p.ProcessName)" `
            -Systeme ([int]$g.Name -le 4 -or $p.ProcessName -match '^(svchost|lsass|wininit|services|System|spoolsv)$')
        Set-Risk $it
        if (-not $it.Systeme) { $it.Score += 1; Set-RiskLabel $it }
        $it.Raisons = "Accepte des connexions venant du réseau ; $($it.Raisons)"
        if ($ports -match '(^|, )(3389|5900|22|23|445|5938|7070)($|, )' -and -not $it.Systeme) { $it.Score += 3; Set-RiskLabel $it }
        $it
    }
}

# Emplacements que les malwares utilisent pour rester sur un PC.
function Get-Sensitive {
    $hosts = "$env:windir\System32\drivers\etc\hosts"
    $lines = Get-Content -LiteralPath $hosts -EA SilentlyContinue | Where-Object { $_ -match '^\s*[0-9a-fA-F:.]+\s+\S' }
    $lines | Group-Object { ($_.Trim() -split '\s+')[0] } | ForEach-Object {
        $ip = $_.Name
        $names = @($_.Group | ForEach-Object { (($_ -replace '#.*$', '').Trim() -split '\s+') | Select-Object -Skip 1 })
        if ($names.Count -eq 1 -and $names[0] -eq 'localhost') { return }
        $it = New-Item2 -Categorie 'Points sensibles' -Nom "Fichier hosts : $($names.Count) adresse(s) redirigée(s) vers $ip" -Chemin $hosts -Etat 'Actif' -Action 'hosts' -Cle $ip
        $it.Score = if ($ip -in '127.0.0.1', '0.0.0.0', '::1') { 1 } else { 5 }
        Set-RiskLabel $it
        $it.Raisons = "Redirige des adresses Internet sur ce PC : $($names -join ', ')"
        $it
    }
    $inet = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -EA SilentlyContinue
    foreach ($v in @(@('Proxy', $(if ($inet.ProxyEnable -eq 1) { $inet.ProxyServer })), @('Script de proxy automatique', $inet.AutoConfigURL))) {
        if ($v[1]) {
            $it = New-Item2 -Categorie 'Points sensibles' -Nom "$($v[0]) : $($v[1])" -Etat 'Actif'
            $it.Score = 5; Set-RiskLabel $it; $it.Raisons = 'Tout le trafic web peut passer par un intermédiaire'
            $it
        }
    }
    Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options' -EA SilentlyContinue | ForEach-Object {
        $dbg = $_.GetValue('Debugger')
        if ($dbg) {
            $it = New-Item2 -Categorie 'Points sensibles' -Nom "Detournement de $($_.PSChildName)" -Chemin (Resolve-Payload $dbg) -Commande $dbg -Etat 'Actif'
            Set-Risk $it; $it.Score += 5; Set-RiskLabel $it; $it.Raisons = "Un autre programme est lancé à sa place ; $($it.Raisons)"
            $it
        }
    }
    $wl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -EA SilentlyContinue
    $wlu = Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -EA SilentlyContinue
    $bad = @()
    if ($wl.Shell -and $wl.Shell.Trim() -ne 'explorer.exe') { $bad += "Shell = $($wl.Shell)" }
    if ($wl.Userinit -and $wl.Userinit.Trim().TrimEnd(',') -notmatch '^(?i)C:\\Windows\\system32\\userinit\.exe$') { $bad += "Userinit = $($wl.Userinit)" }
    if ($wlu.Shell) { $bad += "Shell utilisateur = $($wlu.Shell)" }
    $appinit = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows' -EA SilentlyContinue).AppInit_DLLs
    if ($appinit) { $bad += "AppInit_DLLs = $appinit" }
    foreach ($b in $bad) {
        $it = New-Item2 -Categorie 'Points sensibles' -Nom "Ouverture de session modifiée : $b" -Etat 'Actif'
        $it.Score = 8; Set-RiskLabel $it; $it.Raisons = 'Réglage Windows modifié, typique d''un logiciel malveillant'
        $it
    }
    Get-CimInstance -Namespace root\subscription -ClassName __EventConsumer -EA SilentlyContinue | ForEach-Object {
        $kind = $_.CimClass.CimClassName
        if ($_.Name -eq 'SCM Event Log Consumer') { return }
        $it = New-Item2 -Categorie 'Points sensibles' -Nom "Abonnement WMI : $($_.Name)" -Commande "$($_.CommandLineTemplate)$($_.ScriptText)" -Etat 'Actif'
        $it.Score = if ($kind -match 'CommandLine|ActiveScript') { 8 } else { 3 }
        Set-RiskLabel $it; $it.Raisons = 'Exécution cachée déclenchée par Windows'
        $it
    }
    # Regles du pare-feu qui autorisent des programmes places dans des dossiers utilisateur
    $fw = Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules' -EA SilentlyContinue
    if ($fw) {
        $seen = @{}
        foreach ($n in $fw.GetValueNames()) {
            $v = [string]$fw.GetValue($n)
            if ($v -notmatch '\|Action=Allow\|Active=TRUE\|Dir=In\|' -or $v -notmatch '\|App=([^|]+)\|') { continue }
            $app = [Environment]::ExpandEnvironmentVariables($matches[1])
            if ($seen[$app] -or -not (Test-UserWritable $app)) { continue }
            $seen[$app] = 1
            $it = New-Item2 -Categorie 'Points sensibles' -Nom "Pare-feu ouvert pour $(Split-Path $app -Leaf)" -Chemin $app -Etat 'Actif' -Action 'parefeu' -Cle $app
            Set-Risk $it; $it.Score += 1; Set-RiskLabel $it; $it.Raisons = "Autorisé à recevoir des connexions ; $($it.Raisons)"
            $it
        }
    }
}

# ---------------------------------------------------------------- Scan complet

function Invoke-Scan($progress) {
    $script:SigCache = @{}
    $script:Errors.Clear()
    Initialize-LastUse
    $all = New-Object System.Collections.ArrayList
    $steps = @(
        @('Programmes installés', { Get-Programs }),
        @('Applications du Store', { Get-StoreApps }),
        @('Démarrage automatique', { Get-StartupItems }),
        @('Tâches planifiées', { Get-Tasks }),
        @('Services', { Get-Services2 }),
        @('Pilotes', { Get-Drivers }),
        @('Extensions des navigateurs', { Get-ChromiumExtensions }),
        @('Modules de développement', { Get-DevPackages }),
        @('Ports ouverts', { Get-Ports }),
        @('Points sensibles', { Get-Sensitive }),
        @('Logiciels non déclarés (tous les disques)', { Get-Unregistered $all }))
    $i = 0
    foreach ($s in $steps) {
        $i++
        if ($progress) { $progress.Texte = "$($s[0])... ($i/$($steps.Count))"; $progress.Pct = [int](100 * ($i - 1) / $steps.Count) }
        try { foreach ($x in @(& $s[1])) { if ($x) { [void]$all.Add($x) } } }
        catch { [void]$script:Errors.Add("$($s[0]) : $($_.Exception.Message)") }
    }
    if ($progress) { $progress.Texte = 'Bilan de sécurité...'; $progress.Pct = 95 }
    return , $all.ToArray()
}

# Marque ce qui est apparu depuis le scan precedent.
function Compare-Snapshot($items, [string]$dataDir) {
    if (-not (Test-Path -LiteralPath $dataDir)) { [void](New-Item -ItemType Directory -Force $dataDir) }
    $file = Join-Path $dataDir 'connu.json'
    $old = $null
    if (Test-Path -LiteralPath $file) {
        try {
            $old = @{}
            foreach ($k in (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json)) { $old[$k] = 1 }
        } catch { $old = $null }
    }
    $now = @{}
    foreach ($it in $items) {
        if ($it.Categorie -eq 'Ports ouverts (réseau)') { continue }
        $k = "$($it.Categorie)|$($it.Nom)|$($it.Cle -replace '_[\d.]+_', '_')"
        $now[$k] = 1
        if ($old -and -not $old.ContainsKey($k)) { $it.Nouveau = 'NOUVEAU' }
    }
    ConvertTo-Json @($now.Keys) | Set-Content -LiteralPath $file -Encoding UTF8
}

# ---------------------------------------------------------------- Bilan de sécurité

function Get-SecurityReport {
    $r = New-Object System.Collections.ArrayList
    $admin = Test-Admin
    $add = {
        param($nom, $etat, $detail, $conseil, $ouvrir)
        [void]$r.Add([pscustomobject]@{ Controle = $nom; Etat = $etat; Detail = $detail; Conseil = $conseil; Ouvrir = $ouvrir })
    }
    try {
        $mp = Get-MpComputerStatus -EA Stop
        $pref = Get-MpPreference -EA Stop
        & $add 'Antivirus en temps réel' $(if ($mp.RealTimeProtectionEnabled) { 'OK' } else { 'DANGER' }) "Defender : $($mp.RealTimeProtectionEnabled)" 'Activez la protection en temps réel (ou vérifiez votre autre antivirus).' 'windowsdefender://threatsettings'
        & $add 'Définitions antivirus' $(if ($mp.AntivirusSignatureAge -le 3) { 'OK' } else { 'ATTENTION' }) "Âge : $($mp.AntivirusSignatureAge) jour(s)" 'Lancez une mise à jour de la protection.' 'windowsdefender://threat'
        & $add 'Protection contre les falsifications' $(if ($mp.IsTamperProtected) { 'OK' } else { 'ATTENTION' }) '' 'Empêche un virus de couper l''antivirus.' 'windowsdefender://threatsettings'
        & $add 'Blocage des applications indésirables' $(if ($pref.PUAProtection -eq 1) { 'OK' } else { 'ATTENTION' }) $(switch ($pref.PUAProtection) { 1 { 'Actif' } 2 { 'Surveillance seulement, rien n''est bloqué' } default { 'Désactivé' } }) 'Bloque les barres d''outils et logiciels publicitaires cachés dans les installateurs.' 'windowsdefender://appbrowser'
        & $add 'Anti-rançongiciel (dossiers protégés)' $(if ($pref.EnableControlledFolderAccess -eq 1) { 'OK' } else { 'ATTENTION' }) '' 'Protège Documents et Photos contre le chiffrement. Certains logiciels devront être autorisés.' 'windowsdefender://ransomwareprotection'
        if ($admin) {
            $ex = @($pref.ExclusionPath) + @($pref.ExclusionProcess) + @($pref.ExclusionExtension) | Where-Object { $_ }
            & $add 'Exclusions de l''antivirus' $(if ($ex) { 'ATTENTION' } else { 'OK' }) ($ex -join ' ; ') 'Tout ce qui est exclu n''est jamais analysé : retirez ce que vous ne reconnaissez pas.' 'windowsdefender://exclusions'
        } else { & $add 'Exclusions de l''antivirus' 'INCONNU' 'Nécessite les droits administrateur' '' 'windowsdefender://exclusions' }
    } catch { & $add 'Antivirus Defender' 'INCONNU' $_.Exception.Message 'Vérifiez dans Sécurité Windows.' 'windowsdefender:' }
    try {
        $off = Get-NetFirewallProfile -EA Stop | Where-Object { "$($_.Enabled)" -ne 'True' }
        & $add 'Pare-feu Windows' $(if ($off) { 'DANGER' } else { 'OK' }) $(if ($off) { "Coupe pour : $($off.Name -join ', ')" } else { 'Actif sur tous les réseaux' }) 'Gardez-le actif partout.' 'windowsdefender://network'
    } catch { & $add 'Pare-feu Windows' 'INCONNU' '' '' 'windowsdefender://network' }
    $sys = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -EA SilentlyContinue
    & $add 'Contrôle de compte (UAC)' $(if ($sys.EnableLUA -eq 0) { 'DANGER' } elseif ($sys.ConsentPromptBehaviorAdmin -eq 0) { 'ATTENTION' } else { 'OK' }) '' 'Demande confirmation avant qu''un programme prenne tous les droits.' 'UserAccountControlSettings.exe'
    $me = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdminAccount = [bool]($me.Claims | Where-Object Value -eq 'S-1-5-32-544')
    & $add 'Compte utilisé au quotidien' $(if ($isAdminAccount) { 'ATTENTION' } else { 'OK' }) $(if ($isAdminAccount) { 'Votre compte est administrateur' } else { 'Compte standard' }) 'Idée forte : un compte standard pour tous les jours, un compte administrateur à part.' 'ms-settings:otherusers'
    $rdp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -EA SilentlyContinue).fDenyTSConnections
    & $add 'Bureau à distance' $(if ($rdp -eq 0) { 'ATTENTION' } else { 'OK' }) $(if ($rdp -eq 0) { 'Activé' } else { 'Désactivé' }) 'Désactivez-le si vous ne vous en servez pas.' 'ms-settings:remotedesktop'
    $ra = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' -EA SilentlyContinue).fAllowToGetHelp
    & $add 'Assistance à distance' $(if ($ra -eq 1) { 'ATTENTION' } else { 'OK' }) '' 'Désactivez-la si personne ne vous dépanne par ce moyen.' 'SystemPropertiesRemote.exe'
    $smb1 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -EA SilentlyContinue).SMB1
    $smb1drv = Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10'
    & $add 'Vieux partage réseau SMB1' $(if ($smb1 -eq 1 -or $smb1drv) { 'DANGER' } else { 'OK' }) '' 'Protocole utilise par WannaCry : à désinstaller.' 'optionalfeatures.exe'
    $shares = Get-CimInstance Win32_Share -EA SilentlyContinue | Where-Object { $_.Type -eq 0 }
    & $add 'Dossiers partagés' $(if ($shares) { 'ATTENTION' } else { 'OK' }) (($shares | ForEach-Object { "$($_.Name) = $($_.Path)" }) -join ' ; ') 'Ne partagez que le nécessaire.' 'fsmgmt.msc'
    $wl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -EA SilentlyContinue
    & $add 'Ouverture de session automatique' $(if ($wl.AutoAdminLogon -eq '1') { 'DANGER' } else { 'OK' }) '' 'Demandez un mot de passe ou un code PIN au démarrage.' 'ms-settings:signinoptions'
    try {
        $users = Get-LocalUser -EA Stop | Where-Object Enabled
        & $add 'Comptes actifs sur le PC' $(if ($users.Name -match '^(Invit|Guest|Administrat)') { 'ATTENTION' } else { 'OK' }) ($users.Name -join ', ') 'Supprimez les comptes inconnus.' 'ms-settings:otherusers'
    } catch {}
    try {
        $sb = Confirm-SecureBootUEFI -EA Stop
        & $add 'Démarrage sécurisé (Secure Boot)' $(if ($sb) { 'OK' } else { 'ATTENTION' }) '' 'À activer dans le BIOS.' 'ms-settings:recovery'
    } catch {
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -EA SilentlyContinue).UEFISecureBootEnabled
        & $add 'Démarrage sécurisé (Secure Boot)' $(if ($v -eq 1) { 'OK' } elseif ($v -eq 0) { 'ATTENTION' } else { 'INCONNU' }) '' 'À activer dans le BIOS.' 'ms-settings:recovery'
    }
    if ($admin) {
        try {
            $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -EA Stop
            & $add 'Chiffrement du disque (BitLocker)' $(if ("$($bl.ProtectionStatus)" -eq 'On') { 'OK' } else { 'ATTENTION' }) "$($bl.VolumeStatus)" 'En cas de vol, les fichiers restent illisibles. Sauvegardez la clé de récupération AVANT.' 'control.exe /name Microsoft.BitLockerDriveEncryption'
        } catch { & $add 'Chiffrement du disque (BitLocker)' 'INCONNU' '' '' 'ms-settings:deviceencryption' }
    } else { & $add 'Chiffrement du disque (BitLocker)' 'INCONNU' 'Nécessite les droits administrateur' '' 'ms-settings:deviceencryption' }
    $hf = Get-HotFix -EA SilentlyContinue | Where-Object InstalledOn | Sort-Object InstalledOn -Descending | Select-Object -First 1
    if ($hf) {
        $age = [int]((Get-Date) - $hf.InstalledOn).TotalDays
        & $add 'Mises à jour Windows' $(if ($age -le 45) { 'OK' } else { 'ATTENTION' }) "Dernière : il y a $age jour(s)" 'Installez les mises à jour.' 'ms-settings:windowsupdate'
    }
    $hide = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -EA SilentlyContinue).HideFileExt
    & $add 'Extensions de fichiers visibles' $(if ($hide -eq 0) { 'OK' } else { 'ATTENTION' }) '' 'Affichez-les pour repérer les pièges du type facture.pdf.exe.' 'control.exe folders'
    $dns = Get-DnsClientServerAddress -AddressFamily IPv4 -EA SilentlyContinue | ForEach-Object ServerAddresses | Sort-Object -Unique
    & $add 'Serveurs DNS' 'INFO' ($dns -join ', ') 'Idée : un DNS filtrant (Quad9 9.9.9.9) bloque les sites malveillants connus.' 'ms-settings:network'
    return , $r.ToArray()
}

# ---------------------------------------------------------------- Actions

function Write-Journal([string]$dataDir, [string]$msg) {
    if (-not (Test-Path -LiteralPath $dataDir)) { [void](New-Item -ItemType Directory -Force $dataDir) }
    Add-Content -LiteralPath (Join-Path $dataDir 'journal.txt') -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" -Encoding UTF8
}

# Elements dont la suppression casserait Windows ou la securite : toujours refuses.
function Get-Protection($it) {
    if ($it.Action -eq 'aucune') { return 'Cet element est affiché pour information : Windows le gère lui-même.' }
    if ($it.Systeme -and $it.Action -in 'store', 'tache', 'service', 'processus') { return 'Composant de Windows : suppression bloquée pour ne pas casser le PC.' }
    if ($it.Action -eq 'service' -and $it.Cle -match '^(WinDefend|WdNisSvc|Sense|mpssvc|wuauserv|SecurityHealthService|wscsvc|BFE|EventLog|RpcSs)$') { return 'Service de sécurité ou vital : bloqué.' }
    if ($it.Action -in 'dossier', 'fichier') {
        $p = $it.Cle.TrimEnd('\')
        $forbidden = @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:USERPROFILE, $env:LOCALAPPDATA, $env:APPDATA, "$env:SystemDrive\Users")
        if ($p -match '^[A-Za-z]:$' -or $forbidden -contains $p -or $p -like "$env:windir\*") { return 'Dossier système : bloqué.' }
        if ($PSCommandPath -and $PSCommandPath -like "$p\*") { return 'Ce dossier contient Grand Menage lui-même.' }
    }
    return $null
}

function Get-RemoveDescription($it) {
    switch ($it.Action) {
        'programme'         { "Lance le désinstalleur officiel :`n$($it.Commande)" }
        'store'             { 'Désinstalle l''application du Store.' }
        'demarrage'         { 'Retire l''entrée du démarrage (copie de sauvegarde conservée). Le programme reste installé.' }
        'demarrage-fichier' { 'Envoie le raccourci de démarrage à la corbeille. Le programme reste installé.' }
        'tache'             { 'Supprime la tâche planifiée (copie de sauvegarde conservée).' }
        'service'           { 'Arrête et supprime le service (sauvegarde du registre conservée). Préférez "Désactiver".' }
        'extension'         { 'Une extension se retire depuis le navigateur : son adresse sera copiée, collez-la dans la barre d''adresse.' }
        'dossier'           { "Envoie ce dossier complet ($($it.Taille) Mo) à la corbeille :`n$($it.Cle)`nVérifiez qu'il ne contient pas vos fichiers personnels." }
        'fichier'           { "Envoie ce fichier à la corbeille :`n$($it.Cle)" }
        'pip'               { 'Désinstalle le module avec pip.' }
        'vscode'            { 'Désinstalle l''extension VS Code.' }
        'processus'         { 'Arrête ce programme (il pourra redémarrer). Pour le retirer, désinstallez-le.' }
        'parefeu'           { 'Supprime les autorisations du pare-feu pour ce programme.' }
        'hosts'             { "Retire du fichier hosts les lignes pointant vers $($it.Cle) (copie de sauvegarde conservée)." }
    }
}

function Remove-ToRecycleBin([string]$path) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    if (Test-Path -LiteralPath $path -PathType Container) {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'AllDialogs', 'SendToRecycleBin', 'ThrowException')
    } else {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'AllDialogs', 'SendToRecycleBin', 'ThrowException')
    }
}

function Backup-RegKey([string]$regPath, [string]$dataDir, [string]$label) {
    $dir = Join-Path $dataDir 'sauvegardes'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Force $dir) }
    $file = Join-Path $dir "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$($label -replace '[^\w-]', '_').reg"
    & reg.exe export $regPath $file /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Sauvegarde impossible, rien n'a ete supprime." }
}

function Remove-Element($it, [string]$dataDir) {
    $block = Get-Protection $it
    if ($block) { return $block }
    try {
        switch ($it.Action) {
            'programme' {
                $c = [Environment]::ExpandEnvironmentVariables($it.Commande)
                if (-not $c) { return 'Aucun désinstalleur déclaré.' }
                if ($c -match '(?i)msiexec') {
                    if ($c -notmatch '\{[0-9A-Fa-f-]{36}\}') { return 'Commande MSI illisible.' }
                    Start-Process msiexec.exe -ArgumentList "/X$($matches[0])" -Wait
                } else {
                    if ($c.StartsWith('"')) {
                        $end = $c.IndexOf('"', 1); $exe = $c.Substring(1, $end - 1); $rest = $c.Substring($end + 1).Trim()
                    } elseif ($c -match '^(?i)(.+?\.(exe|bat|cmd))(\s+(.*))?$') { $exe = $matches[1]; $rest = [string]$matches[4] }
                    else { $exe = ($c -split '\s', 2)[0]; $rest = [string]($c -split '\s', 2)[1] }
                    if ($rest) { Start-Process -FilePath $exe -ArgumentList $rest -Wait -ErrorAction Stop }
                    else { Start-Process -FilePath $exe -Wait -ErrorAction Stop }
                }
                if (Test-Path -LiteralPath $it.Cle) { $res = 'Désinstalleur fermé, mais le programme est toujours déclaré (annulé, ou encore en cours).' }
            }
            'store' { Remove-AppxPackage -Package $it.Cle -ErrorAction Stop }
            'demarrage' {
                $h, $sub, $appr, $name = $it.Cle -split '\|', 4
                Backup-RegKey "$h\$sub" $dataDir "demarrage-$name"
                Remove-ItemProperty -LiteralPath "${h}:\$sub" -Name $name -ErrorAction Stop
            }
            'demarrage-fichier' { Remove-ToRecycleBin (($it.Cle -split '\|', 2)[1]) }
            'tache' {
                $path, $name = $it.Cle -split '\|', 2
                $dir = Join-Path $dataDir 'sauvegardes'
                if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Force $dir) }
                Export-ScheduledTask -TaskName $name -TaskPath $path -ErrorAction Stop |
                    Set-Content -LiteralPath (Join-Path $dir "$(Get-Date -Format 'yyyyMMdd-HHmmss')-tache-$($name -replace '[^\w-]', '_').xml") -Encoding Unicode
                Unregister-ScheduledTask -TaskName $name -TaskPath $path -Confirm:$false -ErrorAction Stop
            }
            'service' {
                Backup-RegKey "HKLM\SYSTEM\CurrentControlSet\Services\$($it.Cle)" $dataDir "service-$($it.Cle)"
                Stop-Service -Name $it.Cle -Force -ErrorAction SilentlyContinue
                $out = & sc.exe delete $it.Cle
                if ($LASTEXITCODE -ne 0) { return "Echec : $out" }
            }
            'extension' {
                $b, $id = $it.Cle -split '\|', 2
                $url = switch ($b) { 'Edge' { "edge://extensions/?id=$id" } 'Firefox' { 'about:addons' } 'Brave' { "brave://extensions/?id=$id" } default { "chrome://extensions/?id=$id" } }
                Set-Clipboard $url
                return "Adresse copiée : $url`nOuvrez $b, collez-la dans la barre d'adresse, puis cliquez sur Supprimer."
            }
            'dossier' { Remove-ToRecycleBin $it.Cle }
            'fichier' { Remove-ToRecycleBin $it.Cle }
            'pip' {
                $root, $pkg = $it.Cle -split '\|', 2
                $py = Join-Path $root 'python.exe'
                if (-not (Test-Path -LiteralPath $py)) { return 'python.exe introuvable pour ce module.' }
                $out = & $py -m pip uninstall -y $pkg
                if ($LASTEXITCODE -ne 0) { return "Echec pip : $out" }
            }
            'vscode' { $out = & code --uninstall-extension $it.Cle; if ($LASTEXITCODE -ne 0) { return "Echec : $out" } }
            'processus' {
                $procId, $name = $it.Cle -split '\|', 2
                $p = Get-Process -Id ([int]$procId) -ErrorAction Stop
                if ($p.ProcessName -ne $name) { return 'Le programme a changé depuis le scan : actualisez.' }
                Stop-Process -Id $p.Id -Force -ErrorAction Stop
            }
            'hosts' {
                $hosts = "$env:windir\System32\drivers\etc\hosts"
                $dir = Join-Path $dataDir 'sauvegardes'
                if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Force $dir) }
                Copy-Item -LiteralPath $hosts -Destination (Join-Path $dir "$(Get-Date -Format 'yyyyMMdd-HHmmss')-hosts") -ErrorAction Stop
                $keep = Get-Content -LiteralPath $hosts -ErrorAction Stop | Where-Object { $_ -notmatch "^\s*$([regex]::Escape($it.Cle))\s" }
                Set-Content -LiteralPath $hosts -Value $keep -ErrorAction Stop
            }
            'parefeu' {
                $rules = Get-NetFirewallApplicationFilter -ErrorAction Stop |
                    Where-Object { [Environment]::ExpandEnvironmentVariables($_.Program) -eq $it.Cle } | Get-NetFirewallRule
                if (-not $rules) { return 'Aucune règle trouvée.' }
                $rules | Remove-NetFirewallRule -ErrorAction Stop
            }
        }
    } catch { Write-Journal $dataDir "ECHEC suppression [$($it.Categorie)] $($it.Nom) : $($_.Exception.Message)"; return "Echec : $($_.Exception.Message)" }
    Write-Journal $dataDir "SUPPRIME [$($it.Categorie)] $($it.Nom) -- $($it.Cle)"
    if ($res) { return $res }
    return 'OK'
}

# Desactiver / reactiver : reversible, a preferer a la suppression.
function Set-ElementEnabled($it, [bool]$enable, [string]$dataDir) {
    if (-not $enable) {
        $block = Get-Protection $it
        if ($block) { return $block }
    }
    try {
        switch ($it.Action) {
            { $_ -in 'demarrage', 'demarrage-fichier' } {
                if ($it.Action -eq 'demarrage') { $h, $sub, $appr, $name = $it.Cle -split '\|', 4 }
                else { $h, $full = $it.Cle -split '\|', 2; $appr = 'StartupFolder'; $name = Split-Path $full -Leaf }
                if (-not $appr) { return 'Cette entree ne peut pas etre desactivee, seulement supprimee.' }
                $k = "${h}:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\$appr"
                if (-not (Test-Path -LiteralPath $k)) { [void](New-Item -Path $k -Force) }
                $bytes = [byte[]](@($(if ($enable) { 2 } else { 3 }), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
                New-ItemProperty -LiteralPath $k -Name $name -Value $bytes -PropertyType Binary -Force -ErrorAction Stop | Out-Null
            }
            'tache' {
                $path, $name = $it.Cle -split '\|', 2
                if ($enable) { Enable-ScheduledTask -TaskName $name -TaskPath $path -ErrorAction Stop | Out-Null }
                else { Disable-ScheduledTask -TaskName $name -TaskPath $path -ErrorAction Stop | Out-Null }
            }
            'service' {
                if ($enable) { Set-Service -Name $it.Cle -StartupType Manual -ErrorAction Stop }
                else { Stop-Service -Name $it.Cle -Force -ErrorAction SilentlyContinue; Set-Service -Name $it.Cle -StartupType Disabled -ErrorAction Stop }
            }
            default { return 'La desactivation ne concerne que le demarrage, les taches et les services.' }
        }
    } catch { return "Echec : $($_.Exception.Message)" }
    $it.Etat = if ($enable) { 'Actif' } else { 'Désactivé' }
    Write-Journal $dataDir "$(if ($enable) { 'REACTIVE' } else { 'DESACTIVE' }) [$($it.Categorie)] $($it.Nom) -- $($it.Cle)"
    return 'OK'
}
