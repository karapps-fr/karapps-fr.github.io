# Bac a sable Windows - lanceur simple pour Windows Sandbox
# Double-clic sur Lancer.bat pour ouvrir l'interface.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$sandboxExe = "$env:windir\System32\WindowsSandbox.exe"

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Bac a sable Windows"
$form.Size = New-Object System.Drawing.Size(520, 470)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)

$status = New-Object System.Windows.Forms.Label
$status.Location = "15,12"; $status.Size = "480,24"
$form.Controls.Add($status)

function Refresh-Status {
    if (Test-Path $sandboxExe) {
        $status.Text = "Windows Sandbox : installe, pret."
        $status.ForeColor = "DarkGreen"
        $btnEnable.Visible = $false
        $btnRun.Enabled = $true
    } else {
        $status.Text = "Windows Sandbox : non active sur ce PC."
        $status.ForeColor = "DarkRed"
        $btnEnable.Visible = $true
        $btnRun.Enabled = $false
    }
}

$lblF = New-Object System.Windows.Forms.Label
$lblF.Text = "Dossier contenant le logiciel a tester (copie en lecture seule) :"
$lblF.Location = "15,48"; $lblF.Size = "480,22"
$form.Controls.Add($lblF)

$txtF = New-Object System.Windows.Forms.TextBox
$txtF.Location = "15,72"; $txtF.Size = "385,26"
$txtF.Text = "$env:USERPROFILE\Downloads"
$form.Controls.Add($txtF)

$btnB = New-Object System.Windows.Forms.Button
$btnB.Text = "Parcourir"; $btnB.Location = "408,70"; $btnB.Size = "90,28"
$btnB.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    if ($d.ShowDialog() -eq "OK") { $txtF.Text = $d.SelectedPath }
})
$form.Controls.Add($btnB)

$chkNet = New-Object System.Windows.Forms.CheckBox
$chkNet.Text = "Autoriser Internet dans le bac a sable (decocher pour analyser un malware)"
$chkNet.Location = "15,112"; $chkNet.Size = "485,24"; $chkNet.Checked = $false
$form.Controls.Add($chkNet)

$chkGpu = New-Object System.Windows.Forms.CheckBox
$chkGpu.Text = "Acceleration graphique GPU (plus rapide, un peu moins isole)"
$chkGpu.Location = "15,142"; $chkGpu.Size = "485,24"; $chkGpu.Checked = $true
$form.Controls.Add($chkGpu)

$chkClip = New-Object System.Windows.Forms.CheckBox
$chkClip.Text = "Autoriser le presse-papiers partage"
$chkClip.Location = "15,172"; $chkClip.Size = "485,24"; $chkClip.Checked = $false
$form.Controls.Add($chkClip)

$chkProt = New-Object System.Windows.Forms.CheckBox
$chkProt.Text = "Client protege (isolation renforcee)"
$chkProt.Location = "15,202"; $chkProt.Size = "485,24"; $chkProt.Checked = $true
$form.Controls.Add($chkProt)

$lblR = New-Object System.Windows.Forms.Label
$lblR.Text = "Memoire RAM allouee (Mo) :"
$lblR.Location = "15,242"; $lblR.Size = "200,24"
$form.Controls.Add($lblR)

$numR = New-Object System.Windows.Forms.NumericUpDown
$numR.Location = "220,240"; $numR.Size = "100,26"
$numR.Minimum = 2048; $numR.Maximum = 24576; $numR.Increment = 1024; $numR.Value = 8192
$form.Controls.Add($numR)

$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = "Lancer le bac a sable"
$btnRun.Location = "15,290"; $btnRun.Size = "483,48"
$btnRun.BackColor = "SeaGreen"; $btnRun.ForeColor = "White"
$btnRun.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$btnRun.Add_Click({
    $net  = if ($chkNet.Checked)  { "Default" } else { "Disable" }
    $gpu  = if ($chkGpu.Checked)  { "Enable" }  else { "Disable" }
    $clip = if ($chkClip.Checked) { "Default" } else { "Disable" }
    $prot = if ($chkProt.Checked) { "Enable" }  else { "Disable" }
    $mapped = ""
    if ($txtF.Text -and (Test-Path $txtF.Text)) {
        $mapped = @"
  <MappedFolders>
    <MappedFolder>
      <HostFolder>$($txtF.Text)</HostFolder>
      <SandboxFolder>C:\A_Tester</SandboxFolder>
      <ReadOnly>true</ReadOnly>
    </MappedFolder>
  </MappedFolders>
  <LogonCommand>
    <Command>explorer.exe C:\A_Tester</Command>
  </LogonCommand>
"@
    }
    $xml = @"
<Configuration>
  <VGpu>$gpu</VGpu>
  <Networking>$net</Networking>
  <ClipboardRedirection>$clip</ClipboardRedirection>
  <ProtectedClient>$prot</ProtectedClient>
  <PrinterRedirection>Disable</PrinterRedirection>
  <AudioInput>Disable</AudioInput>
  <VideoInput>Disable</VideoInput>
  <MemoryInMB>$($numR.Value)</MemoryInMB>
$mapped
</Configuration>
"@
    $wsb = Join-Path $env:TEMP "BacASable.wsb"
    Set-Content -Path $wsb -Value $xml -Encoding UTF8
    Start-Process $wsb
})
$form.Controls.Add($btnRun)

$btnEnable = New-Object System.Windows.Forms.Button
$btnEnable.Text = "Activer Windows Sandbox (admin, redemarrage requis)"
$btnEnable.Location = "15,350"; $btnEnable.Size = "483,36"
$btnEnable.Add_Click({
    $cmd = "Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All -NoRestart; Write-Host 'Termine. Redemarrez le PC.'; Read-Host 'Entree pour fermer'"
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -Command $cmd"
})
$form.Controls.Add($btnEnable)

$note = New-Object System.Windows.Forms.Label
$note.Text = "Tout ce qui se passe dans le bac a sable disparait a sa fermeture."
$note.Location = "15,396"; $note.Size = "483,24"
$note.ForeColor = "Gray"
$form.Controls.Add($note)

Refresh-Status
[void]$form.ShowDialog()
