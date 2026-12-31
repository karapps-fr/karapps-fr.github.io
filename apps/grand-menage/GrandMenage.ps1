# Grand Menage - interface. Liste tout ce qui est installe, note le risque, permet de faire le tri.
param(
    [switch]$SansAdmin,        # ne demande pas les droits administrateur (lecture surtout)
    [string]$Capture           # test : enregistre une image de la fenetre apres le scan puis quitte
)

$here = Split-Path -Parent $PSCommandPath
. (Join-Path $here 'Inventaire.ps1')

if (-not $SansAdmin -and -not (Test-Admin)) {
    try {
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$PSCommandPath`""
        exit
    } catch { }   # refus de l'UAC : on continue en mode limite
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
$dataDir = Join-Path $here 'donnees'

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Grand Ménage" Width="1320" Height="820" MinWidth="900" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#F3F4F7" FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Padding" Value="12,6"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="Wrap" TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="4,2"/></Style>
    <Style x:Key="Cell" TargetType="TextBlock"><Setter Property="TextTrimming" Value="CharacterEllipsis"/><Setter Property="Margin" Value="4,2"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
  </Window.Resources>
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="#1E1E24" Padding="16,10">
      <DockPanel>
        <Button x:Name="BtnScan" DockPanel.Dock="Right" Content="Rescanner le PC"/>
        <Button x:Name="BtnRestore" DockPanel.Dock="Right" Content="Créer un point de restauration"/>
        <Button x:Name="BtnExport" DockPanel.Dock="Right" Content="Exporter en CSV"/>
        <StackPanel>
          <TextBlock Text="Grand Ménage" Foreground="White" FontSize="20" FontWeight="Bold"/>
          <TextBlock x:Name="TxtResume" Foreground="#B9BCC8" Text="Analyse en cours..."/>
        </StackPanel>
      </DockPanel>
    </Border>
    <StatusBar DockPanel.Dock="Bottom">
      <StatusBarItem DockPanel.Dock="Right"><ProgressBar x:Name="Bar" Width="260" Height="12"/></StatusBarItem>
      <StatusBarItem><TextBlock x:Name="TxtStatus"/></StatusBarItem>
    </StatusBar>
    <TabControl x:Name="Tabs" Margin="8">
      <TabItem Header="  Inventaire et tri  ">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="240"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <ListBox x:Name="LstCat" Margin="4" BorderThickness="0"/>
          <DockPanel Grid.Column="1" Margin="4">
            <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,6">
              <TextBlock Text="Rechercher :" VerticalAlignment="Center" Margin="0,0,6,0"/>
              <TextBox x:Name="TxtSearch" Width="230" Padding="3" Margin="0,0,14,0"/>
              <ComboBox x:Name="CmbRisk" Width="190" Margin="0,0,14,0" SelectedIndex="0">
                <ComboBoxItem Content="Tous les niveaux de risque"/>
                <ComboBoxItem Content="Risque élevé seulement"/>
                <ComboBoxItem Content="À vérifier et élevé"/>
              </ComboBox>
              <CheckBox x:Name="ChkSys" Content="Masquer les composants Windows" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
              <CheckBox x:Name="ChkNew" Content="Nouveautés seulement" VerticalAlignment="Center" Margin="0,0,14,0"/>
              <CheckBox x:Name="ChkOld" Content="Pas utilisé depuis 6 mois ou jamais vu" VerticalAlignment="Center"/>
            </WrapPanel>
            <WrapPanel DockPanel.Dock="Bottom" Margin="0,6,0,0">
              <Button x:Name="BtnRemove" Content="Désinstaller / Supprimer" Background="#C92A2A" Foreground="White" FontWeight="Bold"/>
              <Button x:Name="BtnDisable" Content="Désactiver"/>
              <Button x:Name="BtnEnable" Content="Réactiver"/>
              <Button x:Name="BtnOpen" Content="Ouvrir le dossier"/>
              <Button x:Name="BtnVT" Content="Vérifier sur VirusTotal"/>
              <Button x:Name="BtnWeb" Content="C'est quoi ? (web)"/>
              <Button x:Name="BtnUncheck" Content="Tout décocher"/>
              <TextBlock x:Name="TxtSel" VerticalAlignment="Center"/>
            </WrapPanel>
            <Border DockPanel.Dock="Bottom" Background="White" Padding="8" Margin="0,6,0,0" Height="120">
              <ScrollViewer VerticalScrollBarVisibility="Auto">
                <TextBox x:Name="TxtDetail" IsReadOnly="True" BorderThickness="0" TextWrapping="Wrap" Text="Cliquez sur une ligne pour voir le détail."/>
              </ScrollViewer>
            </Border>
            <DataGrid x:Name="Grid" AutoGenerateColumns="False" CanUserAddRows="False" CanUserDeleteRows="False" HeadersVisibility="Column"
                      SelectionMode="Single" GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#E4E6EB" RowHeight="26" Background="White"
                      EnableRowVirtualization="True">
              <DataGrid.Columns>
                <DataGridTemplateColumn Width="34" SortMemberPath="Coche">
                  <DataGridTemplateColumn.CellTemplate><DataTemplate>
                    <CheckBox IsChecked="{Binding Coche, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </DataTemplate></DataGridTemplateColumn.CellTemplate>
                </DataGridTemplateColumn>
                <DataGridTextColumn Header="Risque" Width="100" IsReadOnly="True" Binding="{Binding Risque}" SortMemberPath="Score">
                  <DataGridTextColumn.ElementStyle>
                    <Style TargetType="TextBlock" BasedOn="{StaticResource Cell}">
                      <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#2B8A3E"/>
                      <Style.Triggers>
                        <DataTrigger Binding="{Binding Risque}" Value="4 - Élevé"><Setter Property="Foreground" Value="White"/><Setter Property="Background" Value="#C92A2A"/></DataTrigger>
                        <DataTrigger Binding="{Binding Risque}" Value="3 - À vérifier"><Setter Property="Background" Value="#FFD8A8"/><Setter Property="Foreground" Value="#7A3E00"/></DataTrigger>
                        <DataTrigger Binding="{Binding Risque}" Value="2 - Faible"><Setter Property="Foreground" Value="#8A6D00"/></DataTrigger>
                      </Style.Triggers>
                    </Style>
                  </DataGridTextColumn.ElementStyle>
                </DataGridTextColumn>
                <DataGridTextColumn Header="Nom" Width="2*" IsReadOnly="True" Binding="{Binding Nom}" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Catégorie" Width="150" IsReadOnly="True" Binding="{Binding Categorie}" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Éditeur" Width="*" IsReadOnly="True" Binding="{Binding Editeur}" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Taille (Mo)" Width="85" IsReadOnly="True" Binding="{Binding Taille}" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Installé" Width="85" IsReadOnly="True" Binding="{Binding Installe, StringFormat=dd/MM/yyyy}" SortMemberPath="Installe" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Utilisé" Width="85" IsReadOnly="True" Binding="{Binding Utilise, StringFormat=dd/MM/yyyy}" SortMemberPath="Utilise" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="État" Width="100" IsReadOnly="True" Binding="{Binding Etat}" ElementStyle="{StaticResource Cell}"/>
                <DataGridTextColumn Header="Nouveau" Width="75" IsReadOnly="True" Binding="{Binding Nouveau}" ElementStyle="{StaticResource Cell}"/>
              </DataGrid.Columns>
            </DataGrid>
          </DockPanel>
        </Grid>
      </TabItem>
      <TabItem Header="  Bilan sécurité  ">
        <DockPanel Margin="6">
          <TextBlock x:Name="TxtScore" DockPanel.Dock="Top" FontSize="18" FontWeight="Bold" Margin="4,4,4,10"/>
          <WrapPanel DockPanel.Dock="Bottom" Margin="0,8,0,0">
            <Button x:Name="BtnSetting" Content="Ouvrir le réglage concerné"/>
            <Button x:Name="BtnQuickScan" Content="Analyse antivirus rapide"/>
            <Button x:Name="BtnUpdates" Content="Voir les logiciels à mettre à jour"/>
            <Button x:Name="BtnJournal" Content="Journal et sauvegardes"/>
          </WrapPanel>
          <DataGrid x:Name="GridSec" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column" CanUserAddRows="False"
                    GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#E4E6EB" Background="White">
            <DataGrid.Columns>
              <DataGridTextColumn Header="État" Width="100" Binding="{Binding Etat}">
                <DataGridTextColumn.ElementStyle>
                  <Style TargetType="TextBlock" BasedOn="{StaticResource Wrap}">
                    <Setter Property="FontWeight" Value="Bold"/>
                    <Style.Triggers>
                      <DataTrigger Binding="{Binding Etat}" Value="OK"><Setter Property="Foreground" Value="#2B8A3E"/></DataTrigger>
                      <DataTrigger Binding="{Binding Etat}" Value="ATTENTION"><Setter Property="Foreground" Value="#D9480F"/></DataTrigger>
                      <DataTrigger Binding="{Binding Etat}" Value="DANGER"><Setter Property="Foreground" Value="White"/><Setter Property="Background" Value="#C92A2A"/></DataTrigger>
                    </Style.Triggers>
                  </Style>
                </DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
              <DataGridTextColumn Header="Contrôle" Width="260" Binding="{Binding Controle}" ElementStyle="{StaticResource Wrap}"/>
              <DataGridTextColumn Header="Constat" Width="*" Binding="{Binding Detail}" ElementStyle="{StaticResource Wrap}"/>
              <DataGridTextColumn Header="Conseil" Width="2*" Binding="{Binding Conseil}" ElementStyle="{StaticResource Wrap}"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>
    </TabControl>
  </DockPanel>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'BtnScan','BtnRestore','BtnExport','TxtResume','Bar','TxtStatus','Tabs','LstCat','TxtSearch','CmbRisk','ChkSys','ChkNew','ChkOld',
    'BtnRemove','BtnDisable','BtnEnable','BtnOpen','BtnVT','BtnWeb','BtnUncheck','TxtSel','TxtDetail','Grid','TxtScore','BtnSetting','BtnQuickScan','BtnUpdates','BtnJournal','GridSec') {
    $ui[$n] = $win.FindName($n)
}

$script:Items = @()
$script:Refreshing = $false

function Show-Msg($text, $icon = 'Information') { [void][Windows.MessageBox]::Show($win, $text, 'Grand Ménage', 'OK', $icon) }
function Ask($text) { [Windows.MessageBox]::Show($win, $text, 'Grand Ménage', 'YesNo', 'Warning', 'No') -eq 'Yes' }

function Update-View {
    if ($script:Refreshing) { return }
    [void]$ui.Grid.CommitEdit('Row', $true)
    $cat = if ($ui.LstCat.SelectedItem) { $ui.LstCat.SelectedItem.Tag } else { '' }
    $q = $ui.TxtSearch.Text.Trim()
    $minScore = @(0, 7, 4)[[math]::Max(0, $ui.CmbRisk.SelectedIndex)]
    $limit = (Get-Date).AddMonths(-6)
    $view = foreach ($it in $script:Items) {
        if ($cat -and $it.Categorie -ne $cat) { continue }
        if ($it.Score -lt $minScore) { continue }
        if ($ui.ChkSys.IsChecked -and $it.Systeme -and $it.Score -lt 4) { continue }
        if ($ui.ChkNew.IsChecked -and -not $it.Nouveau) { continue }
        if ($ui.ChkOld.IsChecked -and (($it.Utilise -and $it.Utilise -gt $limit) -or $it.Categorie -notin 'Programmes', 'Portables et restes')) { continue }
        if ($q -and "$($it.Nom) $($it.Editeur) $($it.Chemin)".IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        $it
    }
    $list = New-Object System.Collections.ObjectModel.ObservableCollection[object]
    foreach ($x in ($view | Sort-Object @{ e = 'Score'; Descending = $true }, Nom)) { $list.Add($x) }
    $ui.Grid.ItemsSource = $list
    $ui.TxtSel.Text = "$($list.Count) ligne(s) affichée(s)"
}

function Update-Categories {
    $script:Refreshing = $true
    $selected = if ($ui.LstCat.SelectedItem) { $ui.LstCat.SelectedItem.Tag } else { '' }
    $ui.LstCat.Items.Clear()
    $groups = @(@{ Name = ''; Label = 'TOUT'; Set = $script:Items })
    $groups += $script:Items | Group-Object Categorie | ForEach-Object { @{ Name = $_.Name; Label = $_.Name; Set = $_.Group } }
    foreach ($g in $groups) {
        $high = @($g.Set | Where-Object Score -ge 7).Count
        $li = New-Object Windows.Controls.ListBoxItem
        $li.Content = "$($g.Label)  ($(@($g.Set).Count))" + $(if ($high) { "   ⚠ $high" })
        $li.Tag = $g.Name; $li.Padding = '8,7'
        [void]$ui.LstCat.Items.Add($li)
        if ($g.Name -eq $selected) { $ui.LstCat.SelectedItem = $li }
    }
    $script:Refreshing = $false
    $high = @($script:Items | Where-Object Score -ge 7).Count
    $mid = @($script:Items | Where-Object { $_.Score -ge 4 -and $_.Score -lt 7 }).Count
    $new = @($script:Items | Where-Object Nouveau).Count
    $mode = if (Test-Admin) { '' } else { '  —  MODE LIMITÉ (sans droits administrateur)' }
    $ui.TxtResume.Text = "$($script:Items.Count) éléments  •  $high à risque élevé  •  $mid à vérifier  •  $new nouveauté(s)$mode"
}

# ---- Scan dans un fil separe pour garder la fenetre reactive
$script:Job = $null
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)

function Start-Scan {
    if ($script:Job) { return }
    $ui.BtnScan.IsEnabled = $false; $ui.BtnRemove.IsEnabled = $false
    $sync = [hashtable]::Synchronized(@{ Texte = 'Démarrage...'; Pct = 0 })
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($lib, $dataDir, $sync)
        . $lib
        $items = Invoke-Scan $sync
        Compare-Snapshot $items $dataDir
        @{ Items = $items; Sec = (Get-SecurityReport); Errors = @($script:Errors) }
    }).AddArgument((Join-Path $here 'Inventaire.ps1')).AddArgument($dataDir).AddArgument($sync)
    $script:Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Sync = $sync; Start = Get-Date }
    $timer.Start()
}

$timer.Add_Tick({
    if (-not $script:Job) { return }
    $ui.Bar.Value = $script:Job.Sync.Pct
    $ui.TxtStatus.Text = $script:Job.Sync.Texte
    if (-not $script:Job.Handle.IsCompleted) { return }
    $timer.Stop()
    try {
        $res = $script:Job.PS.EndInvoke($script:Job.Handle)[0]
        $script:Items = @($res.Items)
        $ui.GridSec.ItemsSource = @($res.Sec | Sort-Object { @{ DANGER = 0; ATTENTION = 1; INCONNU = 2; INFO = 3; OK = 4 }[$_.Etat] })
        $scored = @($res.Sec | Where-Object { $_.Etat -in 'OK', 'ATTENTION', 'DANGER' })
        $ok = @($scored | Where-Object Etat -eq 'OK').Count
        $ui.TxtScore.Text = "Protection : $ok contrôles sur $($scored.Count) sont bons"
        Update-Categories; Update-View
        $secs = [int]((Get-Date) - $script:Job.Start).TotalSeconds
        $ui.TxtStatus.Text = "Analyse terminée en $secs s." + $(if ($res.Errors) { "  Erreurs : $($res.Errors -join ' | ')" })
        $ui.Bar.Value = 100
    } catch { $ui.TxtStatus.Text = "Erreur pendant l'analyse : $($_.Exception.Message)" }
    $script:Job.PS.Dispose(); $script:Job.RS.Dispose(); $script:Job = $null
    $ui.BtnScan.IsEnabled = $true; $ui.BtnRemove.IsEnabled = $true
    if ($Capture) { Save-Capture }
})

function Save-Capture {
    $win.UpdateLayout()
    $win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
    $root = $win.Content
    $shot = {
        param($file)
        $win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$root.ActualWidth), ([int]$root.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($root)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($file); $enc.Save($fs); $fs.Close()
    }
    & $shot $Capture
    $ui.Tabs.SelectedIndex = 1; $win.UpdateLayout()
    & $shot ($Capture -replace '\.png$', '-securite.png')
    $win.Close()
}

function Get-Current {
    $it = $ui.Grid.SelectedItem
    if (-not $it) { Show-Msg 'Cliquez d''abord sur une ligne.' }
    $it
}

# Elements coches ; a defaut, la ligne selectionnee.
function Get-Targets {
    [void]$ui.Grid.CommitEdit('Row', $true)
    $c = @($script:Items | Where-Object Coche)
    if (-not $c.Count -and $ui.Grid.SelectedItem) { $c = @($ui.Grid.SelectedItem) }
    , $c
}

function New-RestorePoint {
    if (-not (Test-Admin)) { return 'Droits administrateur nécessaires.' }
    try {
        $win.Cursor = 'Wait'
        $warn = $null
        Checkpoint-Computer -Description "Grand Menage $(Get-Date -Format 'dd-MM HH:mm')" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable warn -WarningAction SilentlyContinue
        if ($warn) { return 'Windows a déjà créé un point de restauration depuis moins de 24 h : il n''en crée pas un nouveau.' }
        return 'Point de restauration créé.'
    } catch { return "Impossible (protection système désactivée sur C: ?) : $($_.Exception.Message)" }
    finally { $win.Cursor = $null }
}

$script:RestoreDone = $false

$ui.BtnRemove.Add_Click({
    $targets = Get-Targets
    if (-not $targets.Count) { Show-Msg 'Cochez les éléments à supprimer.'; return }
    $blocked = @($targets | Where-Object { Get-Protection $_ })
    $ok = @($targets | Where-Object { -not (Get-Protection $_) })
    if (-not $ok.Count) { Show-Msg (Get-Protection $blocked[0]) 'Warning'; return }
    $preview = ($ok | Select-Object -First 8 | ForEach-Object { "• $($_.Nom)`n   $(Get-RemoveDescription $_)" }) -join "`n"
    if ($ok.Count -gt 8) { $preview += "`n... et $($ok.Count - 8) autre(s) : " + (($ok | Select-Object -Skip 8 | ForEach-Object Nom) -join ', ') }
    if ($blocked.Count) { $preview += "`n`n$($blocked.Count) élément(s) protégé(s) seront ignorés." }
    if (@($ok | Where-Object { $_.Action -eq 'programme' -and $_.Score -ge 7 }).Count) {
        $preview += "`n`nATTENTION : un programme à risque élevé va lancer son propre désinstalleur avec tous les droits. En cas de doute, faites d'abord une analyse antivirus."
    }
    if (-not (Ask "Confirmer pour $($ok.Count) élément(s) ?`n`n$preview")) { return }
    if (-not $script:RestoreDone -and (Test-Admin) -and @($ok | Where-Object { $_.Action -in 'programme', 'service', 'store' }).Count) {
        if (Ask "Créer d'abord un point de restauration Windows ? (conseillé)") { Show-Msg (New-RestorePoint) }
        $script:RestoreDone = $true
    }
    $report = @(); $gone = @()
    foreach ($it in $ok) {
        $ui.TxtStatus.Text = "Suppression : $($it.Nom)..."
        $win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Background)
        $r = Remove-Element $it $dataDir
        $it.Coche = $false
        if ($r -eq 'OK') { $gone += $it } else { $report += "$($it.Nom) : $r" }
    }
    if ($gone.Count) { $script:Items = @($script:Items | Where-Object { $gone -notcontains $_ }) }
    Update-Categories; Update-View
    $ui.TxtStatus.Text = "$($gone.Count) élément(s) supprimé(s)."
    Show-Msg ("$($gone.Count) élément(s) supprimé(s)." + $(if ($report) { "`n`n" + ($report -join "`n`n") }))
})

function Invoke-Toggle([bool]$enable) {
    $targets = Get-Targets
    if (-not $targets.Count) { Show-Msg 'Cochez les éléments concernés.'; return }
    $verb = if ($enable) { 'Réactiver' } else { 'Désactiver' }
    if (-not (Ask "$verb $($targets.Count) élément(s) ?`n`n$(($targets | Select-Object -First 10 | ForEach-Object Nom) -join "`n")")) { return }
    $report = @(); $n = 0
    foreach ($it in $targets) {
        $r = Set-ElementEnabled $it $enable $dataDir
        $it.Coche = $false
        if ($r -eq 'OK') { $n++ } else { $report += "$($it.Nom) : $r" }
    }
    Update-View
    Show-Msg ("$n élément(s) traité(s)." + $(if ($report) { "`n`n" + ($report -join "`n") }))
}
$ui.BtnDisable.Add_Click({ Invoke-Toggle $false })
$ui.BtnEnable.Add_Click({ Invoke-Toggle $true })

$ui.BtnOpen.Add_Click({
    $it = Get-Current; if (-not $it) { return }
    if ($it.Chemin -and (Test-Path -LiteralPath $it.Chemin -PathType Leaf)) { Start-Process explorer.exe "/select,`"$($it.Chemin)`"" }
    elseif ($it.Chemin -and (Test-Path -LiteralPath $it.Chemin)) { Start-Process explorer.exe "`"$($it.Chemin)`"" }
    else { Show-Msg 'Pas de dossier connu pour cet élément.' }
})
$ui.BtnVT.Add_Click({
    $it = Get-Current; if (-not $it) { return }
    if (-not ($it.Chemin -and (Test-Path -LiteralPath $it.Chemin -PathType Leaf))) { Show-Msg 'Pas de fichier à vérifier pour cet élément.'; return }
    try {
        $hash = (Get-FileHash -LiteralPath $it.Chemin -Algorithm SHA256 -ErrorAction Stop).Hash.ToLower()
        # Seule l'empreinte du fichier est envoyee, jamais le fichier lui-meme.
        Start-Process "https://www.virustotal.com/gui/file/$hash"
    } catch { Show-Msg "Lecture impossible : $($_.Exception.Message)" }
})
$ui.BtnWeb.Add_Click({
    $it = Get-Current; if (-not $it) { return }
    $q = if ($it.Chemin -match '\.(exe|dll|sys)$') { "$($it.Nom) $(Split-Path $it.Chemin -Leaf)" } else { $it.Nom }
    Start-Process ("https://duckduckgo.com/?q=" + [Uri]::EscapeDataString("$q c'est quoi"))
})
$ui.BtnUncheck.Add_Click({ foreach ($i in $script:Items) { $i.Coche = $false }; Update-View })

$ui.Grid.Add_SelectionChanged({
    $it = $ui.Grid.SelectedItem
    if (-not $it) { return }
    $lines = @("$($it.Nom)  —  $($it.Risque)", "Pourquoi : $($it.Raisons)")
    if ($it.Signature) { $lines += "Signature : $($it.Signature)" }
    if ($it.Chemin) { $lines += "Fichier : $($it.Chemin)" }
    if ($it.Commande) { $lines += "Commande : $($it.Commande)" }
    $p = Get-Protection $it
    $lines += if ($p) { $p } else { "Si vous supprimez : $(Get-RemoveDescription $it)" }
    $ui.TxtDetail.Text = $lines -join "`n"
})

$ui.LstCat.Add_SelectionChanged({ Update-View })
$ui.TxtSearch.Add_TextChanged({ Update-View })
$ui.CmbRisk.Add_SelectionChanged({ Update-View })
foreach ($c in $ui.ChkSys, $ui.ChkNew, $ui.ChkOld) { $c.Add_Click({ Update-View }) }

$ui.BtnScan.Add_Click({ Start-Scan })
$ui.BtnRestore.Add_Click({ Show-Msg (New-RestorePoint) })
$ui.BtnExport.Add_Click({
    $d = New-Object Microsoft.Win32.SaveFileDialog
    $d.Filter = 'CSV (*.csv)|*.csv'; $d.FileName = "inventaire-$env:COMPUTERNAME-$(Get-Date -Format yyyyMMdd).csv"
    if ($d.ShowDialog($win)) {
        $script:Items | Select-Object Categorie, Nom, Editeur, Version, Taille, Installe, Utilise, Etat, Risque, Raisons, Signature, Chemin, Commande |
            Export-Csv -LiteralPath $d.FileName -NoTypeInformation -Encoding UTF8 -Delimiter ';'
        Show-Msg 'Inventaire exporté.'
    }
})
$ui.BtnSetting.Add_Click({
    $s = $ui.GridSec.SelectedItem
    if (-not $s) { Show-Msg 'Cliquez d''abord sur une ligne du bilan.'; return }
    $target, $arg = $s.Ouvrir -split ' ', 2
    try { if ($arg) { Start-Process $target $arg } else { Start-Process $target } } catch { Show-Msg "Impossible d'ouvrir : $($_.Exception.Message)" }
})
$ui.BtnQuickScan.Add_Click({
    if (Ask 'Lancer une analyse rapide avec Microsoft Defender ?') {
        Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile -Command Start-MpScan -ScanType QuickScan'
        Start-Process 'windowsdefender://threat'
    }
})
$ui.BtnUpdates.Add_Click({ Start-Process powershell -ArgumentList '-NoProfile -NoExit -Command winget upgrade' })
$ui.BtnJournal.Add_Click({
    if (-not (Test-Path -LiteralPath $dataDir)) { [void](New-Item -ItemType Directory -Force $dataDir) }
    Start-Process explorer.exe "`"$dataDir`""
})

$win.Add_ContentRendered({ Start-Scan })
[void]$win.ShowDialog()
