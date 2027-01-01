# Finds the iPhone and copies files. Runs on a background thread.
# $S is a synchronized hashtable shared with the window. Nothing here ever deletes from the phone.

function Get-Shell { New-Object -ComObject Shell.Application }
function Wait-Pump { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 60 }

function Find-Phone($shell) {
    $r = @{ Status = 'none'; Folders = @() }
    foreach ($dev in $shell.NameSpace(17).Items()) {
        if ($dev.IsFileSystem) { continue }
        if ("$($dev.Path)" -notmatch 'vid_05ac' -and "$($dev.Name)" -notmatch 'iphone|ipad') { continue }
        $r.Status = 'locked'
        foreach ($storage in $dev.GetFolder.Items()) {
            if (-not $storage.IsFolder) { continue }
            foreach ($f in $storage.GetFolder.Items()) {
                if (-not $f.IsFolder) { continue }
                if ($f.Name -eq 'DCIM') {
                    foreach ($g in $f.GetFolder.Items()) { if ($g.IsFolder) { $r.Folders += $g } }
                } else { $r.Folders += $f }
            }
        }
        if ($r.Folders.Count) { $r.Status = 'ok'; break }
    }
    $r
}

function Get-ItemInfo($item) {
    $name = "$($item.ExtendedProperty('System.FileName'))"
    if (-not $name) { $name = "$($item.Name)" }
    $size = [long]0
    $raw = $item.ExtendedProperty('System.Size')
    if ($raw) { $size = [long]$raw }
    # Base name only, because Windows may hide file extensions.
    @{ Item = $item; Name = $name; Size = $size; Base = [IO.Path]::GetFileNameWithoutExtension($name) }
}

function Get-HistoryKey($folder, $info) {
    $month = $folder
    if ($folder -match '^(20\d{4})') { $month = $Matches[1] }
    "$month|$($info.Base)|$($info.Size)"
}

# Identifies a file already in the destination. With everything in one folder, two months can
# hold the same file name, so the date must match too.
function Get-HereKey($base, $size, $date) {
    if (-not $S.Flat) { return "$base|$size" }
    $d = ''
    try { $d = ([DateTime]$date).ToString('yyyyMMddHHmm') } catch { }
    "$base|$size|$d"
}

function Read-History($path) {
    $h = @{}
    if (Test-Path -LiteralPath $path) {
        foreach ($line in [IO.File]::ReadAllLines($path)) { $h[($line -split "`t")[0]] = $true }
    }
    $h
}

# Copies one file into its own empty temp folder and waits until it is completely written.
# Returns @{ File; Match } or $null if it never arrived.
function Copy-One($shell, $info, $tmp) {
    [void][IO.Directory]::CreateDirectory($tmp)
    # 4 no progress box, 16 yes to all, 512 no mkdir prompt, 1024 no error box
    $shell.NameSpace([string]$tmp).CopyHere($info.Item, 1556)
    $quietLimit = $S.QuietSeconds + $info.Size / 2MB      # seconds without any progress before giving up
    $last = [long]-1; $changed = [DateTime]::UtcNow
    while ($true) {
        $file = @([IO.Directory]::GetFiles($tmp)) | Select-Object -First 1
        $quiet = ([DateTime]::UtcNow - $changed).TotalSeconds
        if ($file) {
            $len = (New-Object IO.FileInfo $file).Length
            if ($len -ne $last) { $last = $len; $changed = [DateTime]::UtcNow; $quiet = 0 }
            $free = $false
            try { [IO.File]::Open($file, 'Open', 'Read', 'None').Close(); $free = $true } catch { }
            if ($free -and $len -gt 0) {
                if ($len -eq $info.Size) { return @{ File = $file; Match = $true } }
                if ($quiet -ge $S.SettleSeconds) { return @{ File = $file; Match = ($info.Size -eq 0) } }
            }
        }
        if ($quiet -gt $quietLimit) { return $null }
        Wait-Pump
    }
}

function Get-FreeName($dir, $name) {
    $p = Join-Path $dir $name; $n = 2
    while (Test-Path -LiteralPath $p) {
        $p = Join-Path $dir ('{0} ({1}){2}' -f [IO.Path]::GetFileNameWithoutExtension($name), $n, [IO.Path]::GetExtension($name)); $n++
    }
    $p
}

function Invoke-List {
    try {
        $r = Find-Phone (Get-Shell)
        $S.PhoneStatus = $r.Status
        $S.FolderNames = @($r.Folders | ForEach-Object { "$($_.Name)" } | Sort-Object -Descending -Unique)
    } catch { $S.PhoneStatus = 'none'; $S.FolderNames = @(); $S.Error = "$_" }
    $S.Phase = 'listed'
}

function Invoke-Copy {
    $stage = Join-Path $S.Dest '.copying'
    $problems = New-Object Collections.Generic.List[string]
    try {
        $shell = Get-Shell
        $phone = Find-Phone $shell
        if ($phone.Status -ne 'ok') { throw 'Cannot read the iPhone. Unlock it, check the cable, then try again.' }

        $history = Read-History $S.HistoryFile
        $jobs = New-Object Collections.Generic.List[object]
        foreach ($f in $phone.Folders) {
            $fname = "$($f.Name)"
            if ($S.Selected -notcontains $fname) { continue }
            $S.Current = "Checking $fname"
            $out = $S.Dest
            if (-not $S.Flat) { $out = Join-Path $S.Dest $fname }
            $here = @{}
            if (Test-Path -LiteralPath $out) {
                foreach ($e in (New-Object IO.DirectoryInfo $out).GetFiles()) {
                    $here[(Get-HereKey $e.BaseName $e.Length $e.LastWriteTime)] = $true
                    # "IMG_0001 (2)" is our own rename of a second IMG_0001
                    $here[(Get-HereKey ($e.BaseName -replace ' \(\d+\)$') $e.Length $e.LastWriteTime)] = $true
                }
            }
            foreach ($item in $f.GetFolder.Items()) {
                if ($S.Cancel) { break }
                if ($item.IsFolder) { continue }
                $info = Get-ItemInfo $item
                $key = Get-HistoryKey $fname $info
                $known = $info.Size -gt 0
                if ($known -and ($here.ContainsKey((Get-HereKey $info.Base $info.Size $item.ModifyDate)) -or ($S.SkipOld -and $history.ContainsKey($key)))) {
                    $S.Skipped++; continue
                }
                $info.Folder = $fname; $info.Out = $out; $info.Key = $key
                $jobs.Add($info); $S.TotalCount++; $S.TotalBytes += $info.Size
            }
        }

        $disk = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($S.Dest))
        if ($disk.AvailableFreeSpace -lt $S.TotalBytes + 500MB) {
            throw ('Not enough space on {0} Need {1:N1} GB, only {2:N1} GB free.' -f $disk.Name, ($S.TotalBytes / 1GB), ($disk.AvailableFreeSpace / 1GB))
        }

        $S.Started = [DateTime]::UtcNow
        $S.Phase = 'copying'
        $n = 0
        foreach ($j in $jobs) {
            if ($S.Cancel) { break }
            $S.Current = "$($j.Folder) / $($j.Name)"
            $got = $null
            foreach ($try in 1, 2) {
                $n++
                try { $got = Copy-One $shell $j (Join-Path $stage $n) } catch { $got = $null }
                if ($got -and $got.Match) { break }
                if ((Find-Phone $shell).Status -ne 'ok') {
                    throw 'The iPhone was disconnected or locked. Reconnect it and press Copy again with the same folder name. It will continue from here.'
                }
            }
            if ($got) {
                [void][IO.Directory]::CreateDirectory($j.Out)
                $final = Get-FreeName $j.Out ([IO.Path]::GetFileName($got.File))
                [IO.File]::Move($got.File, $final)
                try {
                    $d = [DateTime]$j.Item.ModifyDate
                    if ($d.Year -gt 2000) { [IO.File]::SetLastWriteTime($final, $d) }
                } catch { }
                if ($got.Match) {
                    $S.Copied++
                    if ($j.Size -gt 0) { [IO.File]::AppendAllText($S.HistoryFile, "$($j.Key)`t$($j.Folder)`t$([DateTime]::Now.ToString('yyyy-MM-dd'))`r`n") }
                } else { $problems.Add("CHECK   $($j.Folder)\$($j.Name) - copied, but the size is different from the iPhone") }
            } else { $problems.Add("FAILED  $($j.Folder)\$($j.Name) - not copied") }
            $S.DoneCount++; $S.DoneBytes += $j.Size
        }
    } catch { $S.Error = "$($_.Exception.Message)" }

    try { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } } catch { }
    $S.Problems = $problems.Count
    $report = Join-Path $S.Dest '_Please check.txt'
    try {
        if ($problems.Count) { [IO.File]::WriteAllLines($report, $problems) }
        elseif (-not $S.Error -and -not $S.Cancel -and (Test-Path -LiteralPath $report)) { Remove-Item -LiteralPath $report }
    } catch { }
    $S.Phase = 'done'
}
