# Menu unique pour les deux outils : bac a sable jetable + VM permanentes
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$here = Split-Path -Parent $PSCommandPath

function Start-Tool($file) {
    $p = Join-Path $here $file
    if (-not (Test-Path $p)) {
        [void][System.Windows.Forms.MessageBox]::Show("Fichier introuvable : $p", "Lanceur", "OK", "Error")
        return
    }
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$p`""
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Mes machines virtuelles"
$form.Size = New-Object System.Drawing.Size(460, 330)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"; $form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 36)
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)

$title = New-Object System.Windows.Forms.Label
$title.Text = "Que voulez-vous lancer ?"; $title.ForeColor = "White"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
$title.Location = "20,16"; $title.Size = "410,36"
$form.Controls.Add($title)

function New-BigButton($text, $sub, $y, $color, $file) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = "$text`r`n$sub"
    $b.Location = New-Object System.Drawing.Point(20, $y); $b.Size = New-Object System.Drawing.Size(410, 100)
    $b.FlatStyle = "Flat"; $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $color; $b.ForeColor = "White"
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $b.Cursor = "Hand"
    $b.Add_Click(({ Start-Tool $file }).GetNewClosure())
    $form.Controls.Add($b)
}

New-BigButton "Bac a sable jetable" "Windows Sandbox : tout est efface a la fermeture" 64 ([System.Drawing.Color]::FromArgb(46, 139, 87)) "BacASable.ps1"
New-BigButton "VM permanentes" "Hyper-V : installation, checkpoints, parametres" 176 ([System.Drawing.Color]::FromArgb(52, 103, 190)) "GestionVM.ps1"

[void]$form.ShowDialog()
