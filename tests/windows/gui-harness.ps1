# Runs the REAL YouTubeMP3.ps1 (window construction, buttons, dialogs, timers) against a stand-in for Windows Forms.
#   pwsh -NoProfile -File tests/windows/gui-harness.ps1
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path (Split-Path $here -Parent) -Parent
$script:fail = 0
function Check($name, $ok, $extra = '') {
    if ($ok) { Write-Host "PASS  $name" } else { Write-Host "FAIL  $name  $extra"; $script:fail++ }
}

# ---- the stand-in toolkit -----------------------------------------------------------------
$src = Get-Content (Join-Path $here 'winforms-stub.cs') -Raw
$src = [regex]::Replace($src, 'public class (\w+) : (StubUI\.\w+) \{ \}', 'public class $1 : $2 { public $1() : base() { } public $1(object a) : base(a) { } public $1(object a, object b) : base(a, b) { } public $1(object a, object b, object c) : base(a, b, c) { } public $1(object a, object b, object c, object d) : base(a, b, c, d) { } }')
Add-Type -TypeDefinition $src -Language CSharp
# the script loads the GUI assemblies by name; there are none on Linux, so skip exactly those
function Add-Type {
    if ($args -contains 'System.Windows.Forms' -or $args -contains 'System.Drawing') { return }
    Microsoft.PowerShell.Utility\Add-Type @args
}

# Linux has no *named* event handles (Windows does); give the "show the running copy" signal an unnamed one
function New-Object {
    if ($args.Count -ge 1 -and $args[0] -eq 'System.Threading.EventWaitHandle') {
        return [System.Threading.EventWaitHandle]::new($false, [System.Threading.EventResetMode]::AutoReset)
    }
    # icons, fonts and bitmaps cannot be created on Linux: hand out an inert stand-in
    if ($args.Count -ge 1 -and $args[0] -in @('System.Drawing.Icon', 'System.Drawing.Font', 'System.Drawing.Bitmap', 'System.Drawing.SolidBrush')) {
        return [StubUI.Stub]::new()
    }
    Microsoft.PowerShell.Utility\New-Object @args
}

# ---- a private copy of the app with stand-in tools ----------------------------------------------
$TC = (& python3 (Join-Path $here 'make_test_codes.py')) | ConvertFrom-Json
$env:YTDL_LICENSE_PUBKEY = $TC.pub
$env:YTDL_STORE_URL = 'http://127.0.0.1:9/none'
$app = Join-Path ([IO.Path]::GetTempPath()) ('ytdl-gui-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path (Join-Path $app 'tools'), (Join-Path $app 'mobile/server/web'), (Join-Path $app 'out') | Out-Null
Copy-Item (Join-Path $root 'YouTubeMP3.ps1') $app
Copy-Item (Join-Path $root 'assets/app.ico') $app
Copy-Item (Join-Path $root 'mobile/server/web/store.json') (Join-Path $app 'mobile/server/web')
Copy-Item (Join-Path $root 'mobile/tests/fake_ytdlp.py') (Join-Path $app 'tools/yt-dlp.exe'); & chmod +x (Join-Path $app 'tools/yt-dlp.exe')
New-Item -ItemType File -Path (Join-Path $app 'tools/ffmpeg.exe') | Out-Null
$argsLog = Join-Path $app 'args.jsonl'; $env:FAKE_ARGS_LOG = $argsLog
Set-Content -Path (Join-Path $app 'settings.json') -Value (@{ Folder = (Join-Path $app 'out'); LastUpdate = (Get-Date).ToString('yyyy-MM-dd') } | ConvertTo-Json)

# ---- start the real script ----------------------------------------------------------------------
. (Join-Path $app 'YouTubeMP3.ps1')

function Fire($ctrl, [string]$event, $evt = $null) {
    if ($null -eq $evt) { $evt = [pscustomobject]@{} }
    if ($ctrl.__h.ContainsKey($event)) { foreach ($h in @($ctrl.__h[$event])) { $evt | ForEach-Object -Process $h | Out-Null } }
}
function Pump-Until([scriptblock]$cond, [int]$seconds = 20) {
    $end = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $end) { Tick; if (& $cond) { return $true }; Start-Sleep -Milliseconds 150 }
    return $false
}
function Msgs { return , @([StubUI.UiLog]::Messages.ToArray()) }
function Clear-Msgs { [StubUI.UiLog]::Messages.Clear(); [StubUI.UiLog]::Answers.Clear() }
function Add-Link([string]$url, [bool]$mp3 = $true, [bool]$mp4 = $false, [string]$name = '', [string]$album = '') {
    $txtUrl.Text = $url; $txtName.Text = $name; $cmbAlbum.Text = $album
    $chkMp3.Checked = $mp3; $chkMp4.Checked = $mp4
    Fire $btnAdd 'Click'
}
function Items-Count { return @($script:Items).Count }
function Done-Count { return @($script:Items | Where-Object { $_.Status -eq 'Done' }).Count }

if ((Msgs).Count -gt 0) { Write-Host ('      first message: ' + ((Msgs)[0])) }
Check 'the real script starts and builds its window (no error dialog)' ($null -ne $script:Items -and (Msgs).Count -eq 0 -and ([StubUI.UiLog]::RunTarget).Text -eq 'YouTube Downloader') ('items=' + ($null -ne $script:Items) + ' msgs=' + (Msgs).Count + ' run=' + ($null -ne [StubUI.UiLog]::RunTarget))
Check 'window title' ($form.Text -eq 'YouTube Downloader')
Fire $form 'Shown'
Check 'Shown handler runs (albums, plan label, timer)' ($lblPlan.Text -like 'FREE - one file at a time, 3 per hour (used 0 of 3)*')
Check 'a fresh start is the Free version: header button offers Premium + price' ($btnPremium.Text -eq 'Get Premium - $0.99' -and -not $script:Premium)
Check 'Free: hourly-limit controls are locked and say why' (-not $numCount.Enabled -and -not $cmbU1.Enabled -and $lblLimitNote.Text -like '*Premium feature*')
Check 'album box starts empty' ($cmbAlbum.Text -eq '')

# ---- input checks ----
Add-Link 'hello world'
Check 'not a link -> message, nothing queued' ((Msgs)[0] -like '*do not look like links*' -and (Items-Count) -eq 0)
Clear-Msgs
Add-Link 'https://youtu.be/x' $false $false
Check 'no MP3/MP4 ticked -> message' ((Msgs) -contains 'Tick MP3, MP4, or both.' -and (Items-Count) -eq 0)
Clear-Msgs

# ---- Free: one file at a time ----
Add-Link 'https://youtu.be/a1 https://youtu.be/a2'
Check 'Free: two links at once -> upgrade offer, nothing queued' ((Msgs)[0] -like '*one file at a time*' -and (Items-Count) -eq 0)
Clear-Msgs
Add-Link 'https://youtu.be/a1' $true $true
Check 'Free: MP3 + MP4 together (2 files) -> upgrade offer, nothing queued' ((Msgs)[0] -like '*one file at a time*' -and (Items-Count) -eq 0)
Clear-Msgs

Add-Link 'https://youtu.be/wait-first'
Check 'Free: one link is accepted' ((Items-Count) -eq 1 -and $script:Items[0].Kind -eq 'MP3' -and $list.Items.Count -eq 1)
Check 'row shows type, link and status' ($script:Items[0].Row.SubItems[1].Text -eq 'MP3' -and $script:Items[0].Row.SubItems[2].Text -like '*wait-first')
Add-Link 'https://youtu.be/second'
Check 'Free: a second link while one is waiting -> "no queue" message' ((Msgs)[0] -like '*no queue*' -and (Items-Count) -eq 1)
Clear-Msgs
$ok = Pump-Until { (Done-Count) -ge 1 } 30
Check 'the download runs to completion through Tick (real process, fake yt-dlp)' ($ok -and $script:Items[0].Display -eq 'Fake Title waitfirst')
Check 'header counts the file against the hour' ($lblPlan.Text -like '*used 1 of 3*')
Tick
Check 'status line goes back to idle' ($lblStatus.Text -like 'Idle*')

# ---- three files, then the Free limit ----
foreach ($n in 2, 3) {
    Add-Link "https://youtu.be/hour$n"
    $null = Pump-Until { (Done-Count) -ge $n } 20
}
Check 'three files done in the hour' ((Done-Count) -eq 3 -and $lblPlan.Text -like '*used 3 of 3*')
Add-Link 'https://youtu.be/fourth'
Check 'Free: the 4th file -> limit message with the next free time' ((Msgs)[0] -like '*3 files per hour*' -and (Msgs)[0] -like '*Next free download*' -and (Items-Count) -eq 3)
Clear-Msgs

# ---- buy / activate Premium through the real dialog ----
[StubUI.UiLog]::Answers.Enqueue([System.Windows.Forms.DialogResult]::Yes)             # "Get Premium now?" -> Yes
$script:dialogLog = @()
[StubUI.UiLog]::OnShowDialog = [Action[StubUI.Stub]] {
    param($dlg)
    if ($dlg.Text -ne 'YouTube Downloader Premium') { return }
    $d = $script:PD
    $script:dialogLog += "status: $($d.St.Text)"
    $script:dialogLog += "buy-visible: $($d.Buy.Visible) none-visible: $($d.None.Visible)"
    Clear-Msgs
    $d.Code.Text = ''; Fire $d.Act 'Click'
    $script:dialogLog += "empty: $((Msgs)[-1])"
    Clear-Msgs
    $d.Code.Text = 'YTDP-NOT-A-CODE'; Fire $d.Act 'Click'
    $script:dialogLog += "wrong: $((Msgs)[-1])"
    $d.Code.Text = $TC.other; Fire $d.Act 'Click'
    $script:dialogLog += "other-key: $((Msgs)[-1]) premium=$($script:Premium)"
    Clear-Msgs
    $d.Code.Text = $TC.messy; Fire $d.Act 'Click'
    $script:dialogLog += "good: $((Msgs)[-1]) premium=$($script:Premium) buttons-hidden=$(-not $d.Act.Visible) remove-visible=$($d.Rm.Visible)"
}
Add-Link 'https://youtu.be/fourth'
[StubUI.UiLog]::OnShowDialog = $null
Check 'upgrade offer -> Yes opens the Premium dialog' ($script:dialogLog.Count -gt 0)
Check 'dialog (no buy link configured): tells the user to get a code from the seller' ($script:dialogLog[0] -like 'status: Free version*' -and $script:dialogLog[1] -like '*buy-visible: False none-visible: True*')
Check 'dialog: empty code -> asks to paste it' ($script:dialogLog -contains 'empty: Paste your activation code first.')
Check 'dialog: wrong code rejected' ($script:dialogLog -contains 'wrong: That code is not valid. Check it and try again (paste the whole code).')
Check 'dialog: a code signed by someone else is rejected' ($script:dialogLog -like 'other-key:*premium=False')
Check 'dialog: the right code (pasted messy) unlocks Premium' ($script:dialogLog -like 'good: Premium unlocked - thank you!*premium=True buttons-hidden=True remove-visible=True')
Check 'the code is saved (so it survives a restart)' ((Test-LicenseCode ([string]$script:Settings['LicenseCode'])) -eq $TC.id -and ((Get-Content (Join-Path $app 'settings.json') -Raw | ConvertFrom-Json).LicenseCode) -eq $TC.code)
Check 'header switches to PREMIUM' ($lblPlan.Text -like 'PREMIUM*' -and $btnPremium.Text -eq 'Premium active')
Check 'Premium: hourly-limit controls unlock' ($numCount.Enabled -and $cmbU1.Enabled -and $lblLimitNote.Text -like '*0 downloads = no limit*')
Clear-Msgs

# ---- Premium: queue + 3 per hour ----
$script:StartTimes.Clear()          # a fresh hour
$numCount.Value = 2; $numA.Value = 1; $cmbU1.SelectedItem = 'Hours'; Fill-SecondUnit $cmbU1 $numB $cmbU2; $numB.Value = 0
Add-Link 'https://youtu.be/p1 https://youtu.be/p2 https://youtu.be/p3 https://youtu.be/p4' $true $true
Check 'Premium: 4 links x MP3+MP4 = 8 queued items' ((Items-Count) -eq 11 -and @($script:Items | Where-Object { $_.Status -eq 'Queued' }).Count -eq 8)
$null = Pump-Until { @($script:Items | Where-Object { $_.Status -eq 'Done' }).Count -ge 5 } 30
Start-Sleep -Milliseconds 800; Tick
$waiting = @($script:Items | Where-Object { $_.Status -eq 'Queued' }).Count
Check 'Premium: only 2 per hour start (limit set to 2), the rest keep waiting' ((Done-Count) -eq 5 -and $waiting -eq 6 -and $lblStatus.Text -like 'Limit reached*')
Check 'Premium: queue persists (restart would restore the waiting links)' ((Get-Content (Join-Path $app 'queue.json') -Raw | ConvertFrom-Json).Count -eq 6)

# ---- remove / retry / clear ----
$row = $script:Items | Where-Object { $_.Status -eq 'Queued' } | Select-Object -First 1
$list.SelectedItems.Add($row.Row) | Out-Null
Fire $btnRemove 'Click'
Check 'Remove selected removes a waiting row' (-not ($script:Items -contains $row) -and (Items-Count) -eq 10)
Fire $btnClear 'Click'
Check 'Clear finished removes the finished rows only' ((Done-Count) -eq 0 -and (Items-Count) -eq 5)
Clear-Msgs

# ---- albums ----
$script:Items.Clear(); $list.Items.Clear(); $script:StartTimes.Clear()
$numCount.Value = 0
Add-Link 'https://youtu.be/album1' $true $false '' 'Road Trip'
$it = $script:Items[0]
Check 'album: typed name is stored on the item and registered' ($it.Album -eq 'Road Trip' -and (@($script:Settings['Albums']) -contains 'Road Trip'))
$null = Pump-Until { $it.Status -eq 'Done' } 20
$calls = @(Get-Content $argsLog | ForEach-Object { $_ | ConvertFrom-Json -NoEnumerate })
$last = $calls[-1]
Check 'album: yt-dlp gets the tag flags and the album folder' ($it.Status -eq 'Done' -and ($last -contains '--replace-in-metadata') -and ($last -contains 'Road Trip') -and (($last | Where-Object { $_ -like '*Road Trip*Fake Title*' -or $_ -like '*Road Trip/%(title)s*' }).Count -ge 1))
Check 'album: dropdown now lists the album' (@($cmbAlbum.Items) -contains 'Road Trip')
Check 'album: the last album stays in the box and in settings' ($cmbAlbum.Text -eq 'Road Trip' -and (Get-Content (Join-Path $app 'settings.json') -Raw | ConvertFrom-Json).Album -eq 'Road Trip')
New-Item -ItemType Directory -Force -Path (Join-Path (Join-Path $app 'out') 'Folder Made Elsewhere') | Out-Null
Refresh-Albums
Check 'album: folders that already exist in the save folder are offered too' (@($cmbAlbum.Items) -contains 'Folder Made Elsewhere')
Add-Link 'https://youtu.be/noalbum' $true $false '' ''
$it2 = $script:Items[1]; $null = Pump-Until { $it2.Status -eq 'Done' } 20
Check 'no album: plain download, no tag flags' ($it2.Status -eq 'Done' -and -not ((@(Get-Content $argsLog | ForEach-Object { $_ | ConvertFrom-Json -NoEnumerate })[-1]) -contains '--replace-in-metadata'))

# ---- remove Premium again ----
[StubUI.UiLog]::Answers.Enqueue([System.Windows.Forms.DialogResult]::Yes)
[StubUI.UiLog]::OnShowDialog = [Action[StubUI.Stub]] { param($dlg) if ($dlg.Text -eq 'YouTube Downloader Premium') { Fire $script:PD.Rm 'Click' } }
Fire $btnPremium 'Click'
[StubUI.UiLog]::OnShowDialog = $null
Check 'Remove Premium from this PC -> back to Free' (-not $script:Premium -and $lblPlan.Text -like 'FREE*' -and ((Get-Content (Join-Path $app 'settings.json') -Raw | ConvertFrom-Json).LicenseCode) -eq '')

# ---- closing the window ----
$script:Settings['Background'] = $true; $chkBg.Checked = $true
$evt = [pscustomobject]@{ CloseReason = [System.Windows.Forms.CloseReason]::UserClosing; Cancel = $false }
Fire $form 'FormClosing' $evt
Check 'closing with the X keeps the app running in the tray (window hidden, close cancelled)' ($evt.Cancel -and -not $form.Visible)

Remove-Item -Recurse -Force $app -ErrorAction SilentlyContinue
Write-Host "---- failures: $script:fail"
if ($script:fail -gt 0) { exit 1 }
