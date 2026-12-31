# Gestionnaire de VM Hyper-V - VM permanentes avec checkpoints
# Se relance automatiquement en administrateur.

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$hvOk = [bool](Get-Command Get-VM -ErrorAction SilentlyContinue) -and (Test-Path "$env:windir\System32\vmms.exe")

function Msg($t, $icon = "Information") { [void][System.Windows.Forms.MessageBox]::Show($t, "Gestion VM", "OK", $icon) }

$form = New-Object System.Windows.Forms.Form
$form.Text = "Gestion VM (Hyper-V)"
$form.Size = New-Object System.Drawing.Size(760, 610)
$form.StartPosition = "CenterScreen"
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)

if (-not $hvOk) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = "Hyper-V n'est pas active sur ce PC."
    $l.Location = "20,20"; $l.Size = "700,28"; $l.ForeColor = "DarkRed"
    $form.Controls.Add($l)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = "Activer Hyper-V (redemarrage requis)"
    $b.Location = "20,60"; $b.Size = "340,44"
    $b.Add_Click({
        Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart | Out-Null
        Msg "Hyper-V active. Redemarrez le PC, puis relancez cet outil."
        $form.Close()
    })
    $form.Controls.Add($b)
    [void]$form.ShowDialog()
    exit
}

# --- Liste des VM ---
$list = New-Object System.Windows.Forms.ListView
$list.View = "Details"; $list.FullRowSelect = $true; $list.MultiSelect = $false
$list.Location = "15,15"; $list.Size = "715,200"
[void]$list.Columns.Add("Nom", 180)
[void]$list.Columns.Add("Etat", 110)
[void]$list.Columns.Add("CPU", 60)
[void]$list.Columns.Add("RAM (Go)", 80)
[void]$list.Columns.Add("Checkpoints", 90)
$form.Controls.Add($list)

$cp = New-Object System.Windows.Forms.ListBox
$cp.Location = "15,250"; $cp.Size = "715,90"
$form.Controls.Add($cp)
$lc = New-Object System.Windows.Forms.Label
$lc.Text = "Checkpoints de la VM selectionnee :"; $lc.Location = "15,225"; $lc.Size = "400,22"
$form.Controls.Add($lc)

function Get-Sel { if ($list.SelectedItems.Count -eq 1) { $list.SelectedItems[0].Text } else { $null } }

function Refresh-List {
    $sel = Get-Sel
    $list.Items.Clear()
    foreach ($vm in Get-VM) {
        $n = @(Get-VMSnapshot -VMName $vm.Name -ErrorAction SilentlyContinue).Count
        $it = New-Object System.Windows.Forms.ListViewItem($vm.Name)
        [void]$it.SubItems.Add([string]$vm.State)
        [void]$it.SubItems.Add([string]$vm.ProcessorCount)
        [void]$it.SubItems.Add([string][math]::Round($vm.MemoryAssigned/1GB + ($(if ($vm.MemoryAssigned -eq 0) { $vm.MemoryStartup/1GB } else { 0 })), 1))
        [void]$it.SubItems.Add([string]$n)
        [void]$list.Items.Add($it)
        if ($vm.Name -eq $sel) { $it.Selected = $true }
    }
}
function Refresh-Cp {
    $cp.Items.Clear()
    $v = Get-Sel
    if ($v) { Get-VMSnapshot -VMName $v -ErrorAction SilentlyContinue | ForEach-Object { [void]$cp.Items.Add($_.Name) } }
}
$list.Add_SelectedIndexChanged({ Refresh-Cp })

function Add-Btn($text, $x, $y, $w, $action) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, 34)
    $b.Add_Click($action)
    $form.Controls.Add($b)
}

Add-Btn "Demarrer" 140 355 100 { $v = Get-Sel; if ($v) { Start-VM $v; Refresh-List } }
Add-Btn "Ouvrir l'ecran" 245 355 115 { $v = Get-Sel; if ($v) { Start-Process vmconnect.exe -ArgumentList "localhost", $v } }
Add-Btn "Mettre en veille" 365 355 120 { $v = Get-Sel; if ($v) { Save-VM $v; Refresh-List } }
Add-Btn "Eteindre" 490 355 100 { $v = Get-Sel; if ($v) { Stop-VM $v -Force; Refresh-List } }
Add-Btn "Actualiser" 595 355 135 { Refresh-List; Refresh-Cp }
Add-Btn "Booter sur l'ISO" 15 355 120 {
    # Redemarre la VM et envoie la touche Espace pendant 25 s pour passer
    # l'invite "Press any key to boot from CD or DVD".
    $v = Get-Sel; if (-not $v) { return }
    try {
        $form.Cursor = "WaitCursor"
        if ((Get-VM $v).State -ne "Off") { Stop-VM $v -TurnOff -Force }
        $dvd = Get-VMDvdDrive -VMName $v | Select-Object -First 1
        if ($dvd) { Set-VMFirmware -VMName $v -FirstBootDevice $dvd }
        Start-VM $v
        Start-Process vmconnect.exe -ArgumentList "localhost", $v
        $cs = Get-CimInstance -Namespace root\virtualization\v2 -ClassName Msvm_ComputerSystem -Filter "ElementName='$v'"
        $kb = Get-CimAssociatedInstance -InputObject $cs -ResultClassName Msvm_Keyboard
        $end = (Get-Date).AddSeconds(25)
        while ((Get-Date) -lt $end) {
            [void](Invoke-CimMethod -InputObject $kb -MethodName TypeKey -Arguments @{ keyCode = 32 })
            Start-Sleep -Milliseconds 400
            [System.Windows.Forms.Application]::DoEvents()
        }
    } catch { Msg ("Erreur : " + $_.Exception.Message) "Error" }
    $form.Cursor = "Default"; Refresh-List
}

Add-Btn "Creer un checkpoint" 15 395 170 {
    $v = Get-Sel; if (-not $v) { return }
    $name = "Checkpoint " + (Get-Date -Format "dd-MM HH:mm")
    Checkpoint-VM -Name $v -SnapshotName $name
    Refresh-List; Refresh-Cp
}
Add-Btn "Restaurer le checkpoint" 190 395 190 {
    $v = Get-Sel; $c = $cp.SelectedItem
    if (-not $v -or -not $c) { Msg "Selectionnez une VM et un checkpoint."; return }
    if ([System.Windows.Forms.MessageBox]::Show("Revenir a '$c' ? L'etat actuel sera perdu.", "Confirmer", "YesNo", "Warning") -eq "Yes") {
        Restore-VMSnapshot -VMName $v -Name $c -Confirm:$false
        Refresh-List
    }
}
Add-Btn "Supprimer checkpoint" 385 395 170 {
    $v = Get-Sel; $c = $cp.SelectedItem
    if ($v -and $c) { Remove-VMSnapshot -VMName $v -Name $c; Refresh-List; Refresh-Cp }
}
Add-Btn "Supprimer la VM" 560 395 170 {
    $v = Get-Sel; if (-not $v) { return }
    if ([System.Windows.Forms.MessageBox]::Show("Supprimer la VM '$v' et son disque definitivement ?", "Confirmer", "YesNo", "Warning") -eq "Yes") {
        $paths = (Get-VMHardDiskDrive -VMName $v).Path
        Stop-VM $v -TurnOff -Force -ErrorAction SilentlyContinue
        Get-VMSnapshot -VMName $v -ErrorAction SilentlyContinue | Remove-VMSnapshot
        Remove-VM $v -Force
        foreach ($p in $paths) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
        Refresh-List; Refresh-Cp
    }
}

# --- Parametres d'une VM (affichage + materiel) ---
function Get-RdpConfigFile($vmName) {
    $dir = "$env:APPDATA\Microsoft\Windows\Hyper-V\Client\1.0"
    if (-not (Test-Path $dir)) { return $null }
    Get-ChildItem $dir -Filter "vmconnect.rdp.*.config" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "*.bak" -and ((Get-Content $_.FullName -Raw) -match [regex]::Escape(">$vmName<")) } |
        Select-Object -First 1
}
function Get-XmlSetting($xml, $name) {
    $xml.SelectSingleNode("//setting[@name='$name']/value")
}

function Show-VmSettings($vmName) {
    $vm = Get-VM -Name $vmName
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Parametres de $vmName"; $dlg.Size = New-Object System.Drawing.Size(460, 470)
    $dlg.StartPosition = "CenterParent"; $dlg.FormBorderStyle = "FixedDialog"; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 10)

    $g1 = New-Object System.Windows.Forms.GroupBox
    $g1.Text = "Affichage"; $g1.Location = "15,12"; $g1.Size = "415,140"; $dlg.Controls.Add($g1)
    $cMon = New-Object System.Windows.Forms.CheckBox; $cMon.Text = "Utiliser tous mes ecrans (decocher = un seul ecran)"; $cMon.Location = "15,28"; $cMon.Size = "390,24"
    $cFull = New-Object System.Windows.Forms.CheckBox; $cFull.Text = "Ouvrir en plein ecran"; $cFull.Location = "15,56"; $cFull.Size = "390,24"
    $cClip = New-Object System.Windows.Forms.CheckBox; $cClip.Text = "Presse-papiers partage avec mon PC"; $cClip.Location = "15,84"; $cClip.Size = "390,24"
    $lRes = New-Object System.Windows.Forms.Label; $lRes.Location = "15,112"; $lRes.Size = "390,22"; $lRes.ForeColor = "Gray"; $lRes.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    $g1.Controls.AddRange(@($cMon, $cFull, $cClip, $lRes))

    $cfg = Get-RdpConfigFile $vmName
    $xml = $null
    if ($cfg) {
        $xml = New-Object System.Xml.XmlDocument; $xml.Load($cfg.FullName)
        $cMon.Checked  = (Get-XmlSetting $xml "UseAllMonitors").InnerText -eq "True"
        $cFull.Checked = (Get-XmlSetting $xml "FullScreen").InnerText -eq "True"
        $cClip.Checked = (Get-XmlSetting $xml "ClipboardRedirection").InnerText -eq "True"
        $lRes.Text = "Reglages enregistres : " + $cfg.Name.Substring(0, 24) + "..."
    } else {
        foreach ($c in @($cMon, $cFull, $cClip)) { $c.Enabled = $false }
        $lRes.Text = "Aucun reglage enregistre : ouvrez l'ecran de la VM une fois (case 'Enregistrer mes parametres'), puis revenez ici."
    }

    $g2 = New-Object System.Windows.Forms.GroupBox
    $g2.Text = "Materiel (VM eteinte uniquement)"; $g2.Location = "15,162"; $g2.Size = "415,130"; $dlg.Controls.Add($g2)
    $off = ($vm.State -eq "Off")
    $l1 = New-Object System.Windows.Forms.Label; $l1.Text = "Processeurs :"; $l1.Location = "15,32"; $l1.Size = "130,24"
    $nC = New-Object System.Windows.Forms.NumericUpDown; $nC.Location = "150,30"; $nC.Size = "70,26"; $nC.Minimum = 1; $nC.Maximum = 16; $nC.Value = [math]::Min(16, [math]::Max(1, $vm.ProcessorCount))
    $l2 = New-Object System.Windows.Forms.Label; $l2.Text = "Memoire (Go) :"; $l2.Location = "15,66"; $l2.Size = "130,24"
    $nR = New-Object System.Windows.Forms.NumericUpDown; $nR.Location = "150,64"; $nR.Size = "70,26"; $nR.Minimum = 2; $nR.Maximum = 28; $nR.Value = [math]::Min(28, [math]::Max(2, [int][math]::Round($vm.MemoryStartup / 1GB)))
    $lS = New-Object System.Windows.Forms.Label; $lS.Location = "15,96"; $lS.Size = "390,24"; $lS.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    if (-not $off) { $nC.Enabled = $false; $nR.Enabled = $false; $lS.Text = "La VM est allumee : eteignez-la pour changer le materiel."; $lS.ForeColor = "DarkOrange" }
    $g2.Controls.AddRange(@($l1, $nC, $l2, $nR, $lS))

    $note = New-Object System.Windows.Forms.Label
    $note.Text = "Fermez la fenetre de la VM avant d'enregistrer, sinon Hyper-V reecrit ses reglages en se fermant."
    $note.Location = "15,302"; $note.Size = "415,40"; $note.ForeColor = "Gray"; $note.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $dlg.Controls.Add($note)

    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "Enregistrer"; $ok.Location = "215,360"; $ok.Size = "110,36"
    $ok.BackColor = "SeaGreen"; $ok.ForeColor = "White"
    $ko = New-Object System.Windows.Forms.Button; $ko.Text = "Annuler"; $ko.Location = "335,360"; $ko.Size = "95,36"
    $ko.Add_Click(({ $dlg.Close() }).GetNewClosure())
    $ok.Add_Click(({
        try {
            if ($xml) {
                $open = Get-Process vmconnect -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like "*$vmName*" }
                if ($open) { Msg "Fermez d'abord la fenetre de la VM '$vmName' (la VM continue de tourner), puis re-cliquez sur Enregistrer." "Warning"; return }
                Copy-Item $cfg.FullName "$($cfg.FullName).bak" -Force
                (Get-XmlSetting $xml "UseAllMonitors").InnerText = [string]$cMon.Checked
                (Get-XmlSetting $xml "FullScreen").InnerText = [string]$cFull.Checked
                (Get-XmlSetting $xml "ClipboardRedirection").InnerText = [string]$cClip.Checked
                $ws = New-Object System.Xml.XmlWriterSettings; $ws.Indent = $true; $ws.Encoding = New-Object System.Text.UTF8Encoding($false)
                $w = [System.Xml.XmlWriter]::Create($cfg.FullName, $ws); $xml.Save($w); $w.Close()
            }
            if ($off) {
                Set-VMProcessor -VMName $vmName -Count ([int]$nC.Value)
                Set-VMMemory -VMName $vmName -StartupBytes ([int64]$nR.Value * 1GB)
            }
            Msg "Parametres enregistres."
            $dlg.Close()
        } catch { Msg ("Erreur : " + $_.Exception.Message) "Error" }
    }).GetNewClosure())
    $dlg.Controls.AddRange(@($ok, $ko))
    [void]$dlg.ShowDialog($form)
}

Add-Btn "Parametres de la VM" 15 435 715 {
    $v = Get-Sel
    if (-not $v) { Msg "Selectionnez d'abord une VM dans la liste."; return }
    Show-VmSettings $v
    Refresh-List
}

# --- Creation d'une VM ---
$gb = New-Object System.Windows.Forms.GroupBox
$gb.Text = "Creer une nouvelle VM Windows"; $gb.Location = "15,485"; $gb.Size = "715,75"
$form.Controls.Add($gb)

function Add-Field($lbl, $x, $ctl) {
    $l = New-Object System.Windows.Forms.Label; $l.Text = $lbl
    $l.Location = New-Object System.Drawing.Point($x, 22); $l.Size = New-Object System.Drawing.Size(70, 20); $l.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    $gb.Controls.Add($l)
    $ctl.Location = New-Object System.Drawing.Point($x, 42)
    $gb.Controls.Add($ctl)
}
$tName = New-Object System.Windows.Forms.TextBox; $tName.Text = "Windows-Test"; $tName.Size = "120,26"
$nCpu = New-Object System.Windows.Forms.NumericUpDown; $nCpu.Minimum = 1; $nCpu.Maximum = 16; $nCpu.Value = 8; $nCpu.Size = "60,26"
$nRam = New-Object System.Windows.Forms.NumericUpDown; $nRam.Minimum = 2; $nRam.Maximum = 28; $nRam.Value = 12; $nRam.Size = "60,26"
$nDisk = New-Object System.Windows.Forms.NumericUpDown; $nDisk.Minimum = 40; $nDisk.Maximum = 2000; $nDisk.Value = 120; $nDisk.Size = "70,26"
$cNet = New-Object System.Windows.Forms.ComboBox; $cNet.DropDownStyle = "DropDownList"; [void]$cNet.Items.AddRange(@("Internet","Aucun reseau (malware)")); $cNet.SelectedIndex = 0; $cNet.Size = "130,26"
Add-Field "Nom" 10 $tName
Add-Field "CPU" 140 $nCpu
Add-Field "RAM (Go)" 205 $nRam
Add-Field "Disque Go" 270 $nDisk
Add-Field "Reseau" 345 $cNet

$bCreate = New-Object System.Windows.Forms.Button
$bCreate.Text = "Choisir l'ISO et creer"; $bCreate.Location = "490,38"; $bCreate.Size = "210,32"
$bCreate.BackColor = "SeaGreen"; $bCreate.ForeColor = "White"
$bCreate.Add_Click({
    $name = $tName.Text.Trim()
    if (-not $name) { Msg "Donnez un nom a la VM."; return }
    if (Get-VM -Name $name -ErrorAction SilentlyContinue) { Msg "Une VM porte deja ce nom."; return }
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Filter = "Image ISO (*.iso)|*.iso"; $d.Title = "ISO de Windows 11 (ou 10)"
    if ($d.ShowDialog() -ne "OK") { return }
    try {
        $form.Cursor = "WaitCursor"
        $vmPath = (Get-VMHost).VirtualMachinePath
        $vhd = Join-Path (Get-VMHost).VirtualHardDiskPath "$name.vhdx"
        $sw = if ($cNet.SelectedIndex -eq 0) { "Default Switch" } else { $null }
        if ($sw) { New-VM -Name $name -Generation 2 -MemoryStartupBytes ([int64]$nRam.Value * 1GB) -NewVHDPath $vhd -NewVHDSizeBytes ([int64]$nDisk.Value * 1GB) -SwitchName $sw | Out-Null }
        else     { New-VM -Name $name -Generation 2 -MemoryStartupBytes ([int64]$nRam.Value * 1GB) -NewVHDPath $vhd -NewVHDSizeBytes ([int64]$nDisk.Value * 1GB) | Out-Null }
        # Performance maximale : memoire fixe, tous les coeurs demandes
        Set-VM -Name $name -ProcessorCount ([int]$nCpu.Value) -StaticMemory -CheckpointType Standard -AutomaticStopAction Save -AutomaticCheckpointsEnabled $false
        Set-VMProcessor -VMName $name -ExposeVirtualizationExtensions $false
        # Windows 11 : Secure Boot + TPM virtuel
        Set-VMFirmware -VMName $name -EnableSecureBoot On
        Set-VMKeyProtector -VMName $name -NewLocalKeyProtector
        Enable-VMTPM -VMName $name
        Add-VMDvdDrive -VMName $name -Path $d.FileName
        $dvd = Get-VMDvdDrive -VMName $name
        Set-VMFirmware -VMName $name -FirstBootDevice $dvd
        if (-not $sw) {
            # Isolation maximale : pas de reseau, aucun service d'echange avec l'hote
            Get-VMNetworkAdapter -VMName $name | Disconnect-VMNetworkAdapter
            Get-VMIntegrationService -VMName $name | Disable-VMIntegrationService
        }
        $form.Cursor = "Default"
        Refresh-List
        Msg "VM '$name' creee. Selectionnez-la, cliquez Demarrer puis Ouvrir l'ecran, et installez Windows. Faites ensuite un checkpoint 'Windows propre'."
    } catch { $form.Cursor = "Default"; Msg ("Erreur : " + $_.Exception.Message) "Error" }
})
$gb.Controls.Add($bCreate)

Refresh-List
[void]$form.ShowDialog()
