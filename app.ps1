# iPhone Photo Copy - the window. Copy logic lives in core.ps1.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
Add-Type -Namespace Win -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);'

$core = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'core.ps1'))
$dataDir = Join-Path $env:LOCALAPPDATA 'iPhonePhotoCopy'
[void][IO.Directory]::CreateDirectory($dataDir)
$historyFile = Join-Path $dataDir 'history.txt'
$locationFile = Join-Path $dataDir 'location.txt'
$layoutFile = Join-Path $dataDir 'layout.txt'

$S = [hashtable]::Synchronized(@{ Phase = 'idle'; HistoryFile = $historyFile; SettleSeconds = 6; QuietSeconds = 60 })

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="iPhone Photo Copy" Width="620" Height="740" MinWidth="520" MinHeight="620"
        WindowStartupLocation="CenterScreen" Background="#F4F6F5" FontFamily="Segoe UI" FontSize="14" Foreground="#1C2522">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/><Setter Property="Foreground" Value="#1C2522"/>
      <Setter Property="BorderBrush" Value="#C3CCC8"/><Setter Property="Padding" Value="14,7"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1C2522"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="H" TargetType="TextBlock"><Setter Property="FontSize" Value="16"/><Setter Property="FontWeight" Value="SemiBold"/></Style>
  </Window.Resources>
  <Grid Margin="24">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <StackPanel x:Name="FolderPanel" Margin="0,0,0,22">
      <TextBlock Style="{StaticResource H}" Text="Name your new folder"/>
      <TextBox x:Name="NameBox" Margin="0,10,0,0" Padding="9,8" FontSize="15" BorderBrush="#C3CCC8" AutomationProperties.Name="Folder name"/>
      <DockPanel Margin="0,8,0,0">
        <Button x:Name="BrowseBtn" DockPanel.Dock="Right" Content="Change location"/>
        <TextBlock x:Name="PathText" VerticalAlignment="Center" Foreground="#56625D" TextTrimming="CharacterEllipsis" Margin="0,0,12,0"/>
      </DockPanel>
      <WrapPanel Margin="0,14,0,0">
        <RadioButton x:Name="FlatBtn" GroupName="Layout" IsChecked="True" Margin="0,0,24,0" Content="All files directly in this folder"/>
        <RadioButton x:Name="MonthBtn" GroupName="Layout" Content="Keep iPhone folders inside"/>
      </WrapPanel>
    </StackPanel>

    <DockPanel Grid.Row="1" x:Name="PhonePanel">
      <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
        <Button x:Name="RefreshBtn" DockPanel.Dock="Right" Content="Refresh"/>
        <TextBlock Style="{StaticResource H}" Text="iPhone folders to copy" VerticalAlignment="Center"/>
      </DockPanel>
      <CheckBox x:Name="SkipBox" DockPanel.Dock="Bottom" IsChecked="True" Margin="0,12,0,0" Content="Skip photos and videos I copied before"/>
      <Border Background="White" BorderBrush="#C3CCC8" BorderThickness="1" CornerRadius="6">
        <Grid>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="14,8"/></ScrollViewer>
          <TextBlock x:Name="EmptyText" TextWrapping="Wrap" TextAlignment="Center" VerticalAlignment="Center" Margin="40" Foreground="#56625D" LineHeight="22"/>
        </Grid>
      </Border>
    </DockPanel>

    <StackPanel Grid.Row="2" Margin="0,20,0,0">
      <ProgressBar x:Name="Bar" Height="8" Foreground="#0B7A5C" Background="#DDE4E1" BorderThickness="0" Visibility="Collapsed" Margin="0,0,0,10"/>
      <TextBlock x:Name="StatusText" TextWrapping="Wrap" Margin="0,0,0,12"/>
      <DockPanel LastChildFill="False">
        <Button x:Name="CopyBtn" DockPanel.Dock="Right" Content="Copy" Background="#0B7A5C" BorderBrush="#0B7A5C" Foreground="White" FontWeight="SemiBold" Padding="26,10" IsDefault="True"/>
        <Button x:Name="OpenBtn" DockPanel.Dock="Left" Content="Open folder" Padding="14,10" Visibility="Collapsed"/>
      </DockPanel>
    </StackPanel>
  </Grid>
</Window>
'@
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'FolderPanel','NameBox','BrowseBtn','PathText','FlatBtn','MonthBtn','PhonePanel','RefreshBtn','SkipBox','List','EmptyText','Bar','StatusText','CopyBtn','OpenBtn') { $ui[$n] = $w.FindName($n) }

$script:location = [Environment]::GetFolderPath('MyPictures')
if (Test-Path -LiteralPath $locationFile) {
    $saved = [IO.File]::ReadAllText($locationFile)
    if ($saved -and (Test-Path -LiteralPath $saved)) { $script:location = $saved }
}
if ((Test-Path -LiteralPath $layoutFile) -and [IO.File]::ReadAllText($layoutFile) -eq 'folders') { $ui.MonthBtn.IsChecked = $true }
$script:worker = $null

function Start-Worker($command) {
    if ($script:worker) { $script:worker.Runspace.Dispose(); $script:worker.Dispose() }
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('S', $S)
    $script:worker = [powershell]::Create()
    $script:worker.Runspace = $rs
    [void]$script:worker.AddScript("$core`n$command")
    $script:handle = $script:worker.BeginInvoke()
}

function Show-Path {
    $name = $ui.NameBox.Text.Trim()
    if ($name) { $ui.PathText.Text = Join-Path $script:location $name } else { $ui.PathText.Text = $script:location }
    $ui.PathText.ToolTip = $ui.PathText.Text
}

function Get-Picked { @($ui.List.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag }) }

function Update-CopyButton {
    if ($S.Phase -in 'scanning', 'copying') { return }
    $n = @(Get-Picked).Count
    $ui.CopyBtn.Content = 'Copy'
    if ($n -eq 1) { $ui.CopyBtn.Content = 'Copy 1 folder' } elseif ($n -gt 1) { $ui.CopyBtn.Content = "Copy $n folders" }
    $ui.CopyBtn.IsEnabled = ($n -gt 0)
}

function Start-List {
    $ui.List.Children.Clear()
    $ui.EmptyText.Text = 'Looking for your iPhone...'
    $ui.EmptyText.Visibility = 'Visible'
    $ui.RefreshBtn.IsEnabled = $false
    $S.Error = $null; $S.Phase = 'listing'
    Update-CopyButton
    Start-Worker 'Invoke-List'
}

function Show-List {
    $ui.RefreshBtn.IsEnabled = $true
    if ($S.PhoneStatus -ne 'ok') {
        if ($S.PhoneStatus -eq 'locked') { $ui.EmptyText.Text = "iPhone found, but it is not sharing photos yet.`nUnlock it, tap Allow or Trust, then press Refresh." }
        else { $ui.EmptyText.Text = "No iPhone found.`nPlug it in with a cable, unlock it, tap Trust, then press Refresh." }
        return
    }
    $ui.EmptyText.Visibility = 'Collapsed'
    # What was copied before, per iPhone folder
    $seen = @{}; $latest = ''
    if (Test-Path -LiteralPath $historyFile) {
        foreach ($line in [IO.File]::ReadAllLines($historyFile)) {
            $p = $line -split "`t"
            if ($p.Count -lt 3) { continue }
            if (-not $seen[$p[1]]) { $seen[$p[1]] = @{ Count = 0; Date = '' } }
            $seen[$p[1]].Count++; $seen[$p[1]].Date = $p[2]
            if ($p[1] -match '^(20\d{4})' -and $Matches[1] -gt $latest) { $latest = $Matches[1] }
        }
    }
    $en = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    foreach ($name in $S.FolderNames) {
        $title = $name; $note = ''
        $month = ''
        if ($name -match '^(20\d\d(0[1-9]|1[0-2]))') {
            $month = $Matches[1]
            $title = [DateTime]::ParseExact($month, 'yyyyMM', $en).ToString('MMMM yyyy', $en); $note = $name
        }
        if ($seen[$name]) {
            if ($note) { $note += ', ' }
            $note += "$($seen[$name].Count) copied before, last on $($seen[$name].Date)"
        }
        $c = New-Object Windows.Controls.CheckBox
        $c.Tag = $name; $c.Margin = '0,7'; $c.VerticalContentAlignment = 'Center'
        $t = New-Object Windows.Controls.TextBlock
        $t.Margin = '6,0,0,0'
        $t.Inlines.Add($title)
        if ($note) {
            $r = New-Object Windows.Documents.Run "   $note"
            $r.Foreground = '#56625D'; $r.FontSize = 12.5
            $t.Inlines.Add($r)
        }
        $c.Content = $t
        # Tick everything since last time. The last month is included because it may have grown.
        $c.IsChecked = ($latest -ne '' -and $month -ne '' -and $month -ge $latest)
        $c.Add_Click({ Update-CopyButton })
        [void]$ui.List.Children.Add($c)
    }
    Update-CopyButton
}

function Set-Busy($busy) {
    $ui.CopyBtn.IsDefault = -not $busy   # Enter must never press Stop
    $ui.FolderPanel.IsEnabled = -not $busy
    $ui.PhonePanel.IsEnabled = -not $busy
    if ($busy) {
        $ui.Bar.Visibility = 'Visible'; $ui.OpenBtn.Visibility = 'Collapsed'
        $ui.CopyBtn.Content = 'Stop'; $ui.CopyBtn.IsEnabled = $true
    }
}

function Start-Copy {
    $name = $ui.NameBox.Text.Trim().TrimEnd('.')
    if (-not $name) {
        $ui.StatusText.Text = 'Type a name for the new folder at the top first.'
        [void]$ui.NameBox.Focus()
        return
    }
    if ($name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) {
        $ui.StatusText.Text = 'A folder name cannot use these characters:  \ / : * ? " < > |'
        return
    }
    $dest = Join-Path $script:location $name
    if (Test-Path -LiteralPath $dest) {
        $a = [Windows.MessageBox]::Show($w, "`"$name`" already exists. Add to it?`n`nFiles already inside will stay as they are.", 'Folder already exists', 'YesNo', 'Question')
        if ($a -ne 'Yes') { return }
    }
    try { [void][IO.Directory]::CreateDirectory($dest) } catch { $ui.StatusText.Text = "Cannot create the folder. $($_.Exception.InnerException.Message)"; return }
    $S.Dest = $dest; $S.Selected = @(Get-Picked); $S.SkipOld = [bool]$ui.SkipBox.IsChecked
    $S.Flat = [bool]$ui.FlatBtn.IsChecked
    $layout = 'folders'; if ($S.Flat) { $layout = 'flat' }
    try { [IO.File]::WriteAllText($layoutFile, $layout) } catch { }
    $S.Cancel = $false; $S.Error = $null; $S.Current = 'Reading the iPhone'
    foreach ($k in 'Skipped','TotalCount','TotalBytes','DoneCount','DoneBytes','Copied','Problems') { $S[$k] = [long]0 }
    $S.Phase = 'scanning'
    Set-Busy $true
    $ui.Bar.IsIndeterminate = $true
    [void][Win.Power]::SetThreadExecutionState([uint32]2147483649)   # keep the laptop awake
    Start-Worker 'Add-Type -AssemblyName System.Windows.Forms; Invoke-Copy'
}

function Show-Done {
    [void][Win.Power]::SetThreadExecutionState([uint32]2147483648)
    $S.Phase = 'idle'
    Set-Busy $false
    $ui.Bar.IsIndeterminate = $false; $ui.Bar.Visibility = 'Collapsed'
    $m = "$($S.Copied) copied."
    if ($S.Skipped) { $m += " $($S.Skipped) skipped because you already have them." }
    if ($S.Problems) { $m += " $($S.Problems) need checking, see `"_Please check.txt`" in the folder." }
    if ($S.Error) { $m = "$($S.Error)`n$m" } elseif ($S.Cancel) { $m = "Stopped. $m" } else { $m = "Done. $m" }
    $ui.StatusText.Text = $m
    $ui.OpenBtn.Visibility = 'Visible'
    Update-CopyButton
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(200)
$timer.Add_Tick({
    # Safety net: the worker ended without reporting back
    if ($S.Phase -in 'listing', 'scanning', 'copying' -and $script:handle.IsCompleted) {
        if ($S.Phase -in 'scanning', 'copying') { $S.Error = 'The copy stopped unexpectedly. Press Copy again to continue.'; $S.Phase = 'done' }
        elseif ($S.Phase -eq 'listing') { $S.PhoneStatus = 'none'; $S.Phase = 'listed' }
    }
    switch ($S.Phase) {
        'listed' { $S.Phase = 'idle'; Show-List }
        'scanning' { if (-not $S.Cancel) { $ui.StatusText.Text = "$($S.Current)..." } }
        'copying' {
            $ui.Bar.IsIndeterminate = $false
            if ($S.TotalBytes) { $ui.Bar.Value = 100 * $S.DoneBytes / $S.TotalBytes }
            if (-not $S.Cancel) {
                $left = ''
                $sec = ([DateTime]::UtcNow - $S.Started).TotalSeconds
                if ($S.DoneBytes -and $sec -gt 15) {
                    $min = [Math]::Ceiling(($S.TotalBytes - $S.DoneBytes) / ($S.DoneBytes / $sec) / 60)
                    $left = ", about $min min left"
                }
                $ui.StatusText.Text = '{0} of {1} files, {2:N1} of {3:N1} GB{4}. Keep the iPhone unlocked.' -f $S.DoneCount, $S.TotalCount, ($S.DoneBytes / 1GB), ($S.TotalBytes / 1GB), $left
                $ui.StatusText.ToolTip = $S.Current
            }
        }
        'done' { Show-Done }
    }
})

$ui.NameBox.Add_TextChanged({ Show-Path; Update-CopyButton })
$ui.RefreshBtn.Add_Click({ Start-List })
$ui.OpenBtn.Add_Click({ Start-Process explorer.exe "`"$($S.Dest)`"" })
$ui.BrowseBtn.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'Where should the new folder be created?'
    $d.SelectedPath = $script:location
    if ($d.ShowDialog() -eq 'OK') {
        $script:location = $d.SelectedPath
        [IO.File]::WriteAllText($locationFile, $script:location)
        Show-Path
    }
})
$ui.CopyBtn.Add_Click({
    if ($S.Phase -in 'scanning', 'copying') {
        $S.Cancel = $true
        $ui.CopyBtn.IsEnabled = $false
        $ui.StatusText.Text = 'Stopping after the current file...'
    } else { Start-Copy }
})
$w.Add_Closing({
    if ($S.Phase -in 'scanning', 'copying') {
        $a = [Windows.MessageBox]::Show($w, 'Still copying. Close anyway? You can continue later with the same folder name.', 'iPhone Photo Copy', 'YesNo', 'Warning')
        if ($a -ne 'Yes') { $_.Cancel = $true }
    }
})
$w.Add_ContentRendered({ [void]$ui.NameBox.Focus(); $timer.Start(); Start-List })

Show-Path
Update-CopyButton
try { [void]$w.ShowDialog() }
catch { [void][Windows.MessageBox]::Show("$_", 'iPhone Photo Copy') }
[Environment]::Exit(0)
