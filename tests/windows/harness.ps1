$ErrorActionPreference = 'Stop'
$here = if ($PSScriptRoot) { $PSScriptRoot } else { $global:HarnessDir }
$src = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) 'YouTubeMP3.ps1'
$tokens=$null;$errs=$null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($src,[ref]$tokens,[ref]$errs)
$want = 'Quote-Arg','Clean-Name','Normalize-Url','Format-Resume','Stop-ProcessTree','Find-Item','Remove-Row','Set-ItemState','Stop-Current','Remove-Selected','Retry-Selected','Get-WindowSeconds','Trim-StartTimes','Get-NextAllowedTime','Start-Download','Handle-Line','Pump-Process','Fill-SecondUnit','Init-UnitPair','Get-PauseSeconds','Update-Row','Set-Pause','Clear-Pause','Toggle-Pause','Clean-Subfolder','Clean-Album','Get-FreeBlock'
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    if ($want -contains $f.Name) { . ([scriptblock]::Create($f.Extent.Text)) }
}
# ---- the Premium-code block (constants + functions), checked against a throwaway key ----
$TC = (& python3 (Join-Path $here 'make_test_codes.py')) | ConvertFrom-Json
$env:YTDL_LICENSE_PUBKEY = $TC.pub
$AppDir = Join-Path $here 'nonexistent-app-dir'
$text = Get-Content $src -Raw
$a = $text.IndexOf('# ------------------------------------------------------------ Premium codes ----')
$b = $text.IndexOf("`nUpdate-License`n")
Invoke-Expression $text.Substring($a, $b - $a)
# ---- stubs for GUI-only things ----
function Get-StatusColor($s) { $null }
function Save-Queue {}
function Save-Settings {}
function Update-PauseUI {}
$UnitNames   = @('Days','Hours','Minutes','Seconds')
$UnitSeconds = @{ Days=86400; Hours=3600; Minutes=60; Seconds=1 }
$YtDlp = Join-Path $here 'fake-ytdlp.sh'; $ToolsDir='/tmp'
$script:Items = New-Object System.Collections.ArrayList
$script:StartTimes = New-Object System.Collections.ArrayList
$script:Current=$null;$script:Proc=$null;$script:OutTask=$null;$script:ErrTask=$null;$script:ExitSeen=$null;$script:Paused=$false;$script:ResumeAt=$null;$script:WasBusy=$false
function New-Row { [pscustomobject]@{ ForeColor=$null; ListView=$null; SubItems=@(1..5 | % { [pscustomobject]@{Text=''} }) } }
function New-Item2($url,$kind='MP3',$name='',$h=0) {
  $i=[pscustomobject]@{Id=($script:Items.Count+1);Url=$url;Name=$name;Folder='/tmp/ytout';Kind=$kind;Height=$h;Display=$(if ($name) { $name } else { '(original title)' });Text='Queued';Status='Queued';Row=(New-Row);LastError=$null;RemoveWhenDone=$false;Album='';StartedAt=$null}
  [void]$script:Items.Add($i); $i }
$fail = 0
function Check($name,$cond){ if($cond){Write-Host "PASS  $name"} else {Write-Host "FAIL  $name"; $script:fail++} }

# ---- pure helpers ----
Check 'Clean-Name strips ext+illegal' ((Clean-Name ' My: Song?.mp3 ') -eq 'My_ Song_')
Check 'Clean-Name strips .mp4' ((Clean-Name 'Clip.MP4') -eq 'Clip')
Check 'Normalize-Url adds https' ((Normalize-Url 'youtu.be/abc') -eq 'https://youtu.be/abc')
Check 'Normalize-Url rejects junk' ($null -eq (Normalize-Url 'hello world'))
Check 'Quote-Arg plain' ((Quote-Arg 'a b') -eq '"a b"')
Check 'Quote-Arg embedded quote' ((Quote-Arg 'a"b') -eq '"a\"b"')
Check 'Quote-Arg trailing backslash' ((Quote-Arg 'C:\x\') -eq '"C:\x\\"')

# ---- unit dropdown rules ----
function New-Combo { $c=[pscustomobject]@{Items=(New-Object System.Collections.ArrayList);SelectedItem=$null;Enabled=$true;SelectedIndex=-1}
  $c | Add-Member ScriptMethod AddRange { param($a) foreach($x in $a){[void]$this.Items.Add($x)} } -Force
  $c | Add-Member ScriptMethod Clear {} ; $c.Items | Add-Member ScriptMethod Clear { $this.RemoveRange(0,$this.Count) } -Force; $c }
function New-Num($v=0){ [pscustomobject]@{Value=[decimal]$v;Enabled=$true} }
$c1=New-Combo;$c2=New-Combo;$n2=New-Num 5
$c1.Items.AddRange([object[]]$UnitNames) 2>$null; foreach($u in $UnitNames){[void]$c1.Items.Add($u)} 
$c1.SelectedItem='Hours'
$second=$c2; $second | Add-Member ScriptMethod AddRange { param($a) foreach($x in $a){[void]$this.Items.Add($x)} } -Force
Fill-SecondUnit $c1 $n2 $c2
Check 'Hours -> Minutes,Seconds' (($c2.Items -join ',') -eq 'Minutes,Seconds' -and $c2.Enabled)
$c1.SelectedItem='Days'; Fill-SecondUnit $c1 $n2 $c2
Check 'Days -> Hours,Minutes,Seconds' (($c2.Items -join ',') -eq 'Hours,Minutes,Seconds')
$c1.SelectedItem='Seconds'; Fill-SecondUnit $c1 $n2 $c2
Check 'Seconds -> disabled, value 0' (-not $c2.Enabled -and -not $n2.Enabled -and $n2.Value -eq 0)

$script:Premium = $true            # the limit controls only count for Premium
# ---- limit maths ----
$numCount=New-Num 3; $numA=New-Num 1; $numB=New-Num 30
$cmbU1=[pscustomobject]@{SelectedItem='Hours'}; $cmbU2=[pscustomobject]@{SelectedItem='Minutes';Enabled=$true}
Check 'window = 1h30m = 5400s' ((Get-WindowSeconds) -eq 5400)
Check 'no limit when none started' ($null -eq (Get-NextAllowedTime))
$t0=(Get-Date).AddMinutes(-80); $t1=(Get-Date).AddMinutes(-60); $t2=(Get-Date).AddMinutes(-10)
foreach($t in $t0,$t1,$t2){[void]$script:StartTimes.Add($t)}
Check '3 in window -> blocked until oldest+90m' ((Get-NextAllowedTime) -and [math]::Abs(((Get-NextAllowedTime)-$t0.AddSeconds(5400)).TotalSeconds) -lt 1)
$script:StartTimes.Clear(); foreach($t in (Get-Date).AddMinutes(-200),$t1,$t2){[void]$script:StartTimes.Add($t)}
Check 'old start trimmed -> allowed' ($null -eq (Get-NextAllowedTime))
$numCount.Value=0
Check 'limit 0 = unlimited' ($null -eq (Get-NextAllowedTime))

# ---- pause maths ----
$numPA=New-Num 2; $numPB=New-Num 15; $cmbPU1=[pscustomobject]@{SelectedItem='Days'}; $cmbPU2=[pscustomobject]@{SelectedItem='Hours';Enabled=$true}
Check 'pause 2 days + 15 hours' ((Get-PauseSeconds) -eq (2*86400+15*3600))
$btnPause=[pscustomobject]@{Text=''}; $miPause=[pscustomobject]@{Text=''}
Toggle-Pause; Check 'toggle -> paused indefinite' ($script:Paused -and -not $script:ResumeAt)
Toggle-Pause; Check 'toggle -> resumed' (-not $script:Paused)
Set-Pause (Get-Date).AddHours(1); Check 'timed pause holds ResumeAt' ($script:Paused -and $script:ResumeAt)
Clear-Pause; Check 'Clear-Pause clears' (-not $script:Paused -and -not $script:ResumeAt)

# ---- downloads through the fake yt-dlp ----
function Run-Item($item,$maxSec=20){
  Start-Download $item; $sw=[Diagnostics.Stopwatch]::StartNew()
  while($script:Current -and $sw.Elapsed.TotalSeconds -lt $maxSec){ Pump-Process; Start-Sleep -Milliseconds 100 }
}
$env:FAKE_ARGS_LOG = Join-Path ([IO.Path]::GetTempPath()) 'ytdl-fake-args.txt'; Remove-Item $env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
$a=New-Item2 'https://youtu.be/ok1' 'MP3' '100% Mix'; Run-Item $a
$argsMp3 = (Get-Content $env:FAKE_ARGS_LOG -Raw)
Check 'mp3 args: -x --audio-format mp3' ($argsMp3 -match '-x' -and $argsMp3 -match 'audio-format' -and $argsMp3 -match 'mp3')
Check 'mp3 args: % in a custom name is escaped (%%)' ($argsMp3 -like '*100%% Mix.%(ext)s*')
Remove-Item $env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
Check 'mp3 ok -> Done, custom name kept as the title' ($a.Status -eq 'Done' -and $a.Display -eq '100% Mix')
$b=New-Item2 'https://youtu.be/mp4' 'MP4' '' 720; Run-Item $b
$argsMp4 = (Get-Content $env:FAKE_ARGS_LOG -Raw)
Check 'mp4 args: merge to mp4, 720p cap that tolerates unknown height' ($argsMp4 -match '--merge-output-format' -and $argsMp4 -match 'height<=\?720' -and $argsMp4 -notmatch '(?m)^-x$')
Check 'mp4 ok -> Done, .fNNN stripped' ($b.Status -eq 'Done' -and $b.Display -eq 'Video Title')
$c=New-Item2 'https://youtu.be/fail'; Run-Item $c
Check 'failure -> Failed + reason' ($c.Status -eq 'Failed' -and $c.Text -like '*Video unavailable*')
$a2=New-Item2 'https://youtu.be/ok2'; Run-Item $a2
Check 'mp3 ok -> Done + title from yt-dlp output' ($a2.Status -eq 'Done' -and $a2.Display -eq 'Nice Song')
$d=New-Item2 'https://youtu.be/slow'; Start-Download $d
$sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.Elapsed.TotalSeconds -lt 3){ Pump-Process; Start-Sleep -Milliseconds 100 }
Check 'slow one is Downloading' ($d.Status -eq 'Downloading' -and $script:Current -and $d.Text -like 'Downloading*')
$d.RemoveWhenDone=$true; Stop-Current
$sw=[Diagnostics.Stopwatch]::StartNew(); while($script:Current -and $sw.Elapsed.TotalSeconds -lt 10){ Pump-Process; Start-Sleep -Milliseconds 100 }
Check 'cancel -> process gone, current cleared' (-not $script:Current)
Check 'cancel + RemoveWhenDone -> row removed from items' (-not ($script:Items -contains $d))
# args actually sent
$captured = Get-Content /tmp/yttest/lastargs.txt -ErrorAction SilentlyContinue
# ================= Premium codes =================
$script:Settings = @{ LicenseCode = '' }
$sw = [Diagnostics.Stopwatch]::StartNew()
Check 'RFC 8032 vector 1 verifies' (Test-Ed25519 (ConvertFrom-Hex 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a') ([byte[]]@()) (ConvertFrom-Hex 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b'))
Check 'RFC 8032 vector 2 verifies' (Test-Ed25519 (ConvertFrom-Hex '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c') ([byte[]]@(0x72)) (ConvertFrom-Hex '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00'))
Check 'RFC 8032 vector with a changed message is rejected' (-not (Test-Ed25519 (ConvertFrom-Hex '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c') ([byte[]]@(0x73)) (ConvertFrom-Hex '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00')))
Check 'code made by the Python seller tool is valid (id matches)' ((Test-LicenseCode $TC.code) -eq $TC.id)
Check 'code pasted with spaces / lower case is valid' ((Test-LicenseCode $TC.messy) -eq $TC.id)
Check 'code signed with a different key is rejected' ($null -eq (Test-LicenseCode $TC.other))
Check 'tampered code is rejected' ($null -eq (Test-LicenseCode $TC.tampered))
Check 'empty / short / garbage codes are rejected' ($null -eq (Test-LicenseCode '') -and $null -eq (Test-LicenseCode 'hello') -and $null -eq (Test-LicenseCode ('YTDP-' + ('A' * 116))))
Check 'Format-LicenseCode gives the canonical YTDP-XXXXXX-... form' ((Format-LicenseCode $TC.messy) -eq $TC.code)
Write-Host ("      (5 code checks took {0:n1} s in PowerShell)" -f ($sw.Elapsed.TotalSeconds))
$script:Settings['LicenseCode'] = $TC.code; Update-License
Check 'Update-License: stored code -> Premium on' ($script:Premium -and $script:LicenseId -eq $TC.id)
$script:Settings['LicenseCode'] = $TC.tampered; Update-License
Check 'Update-License: bad stored code -> Free' (-not $script:Premium)

# ================= Free version rules =================
$script:Premium = $false
$script:Items = New-Object System.Collections.ArrayList; $script:StartTimes = New-Object System.Collections.ArrayList
$script:FreePerHour = 3
Check 'Free: first single file is allowed' ($null -eq (Get-FreeBlock 1))
Check 'Free: two files at once (MP3+MP4 or 2 links) is blocked' ((Get-FreeBlock 2).Message -like '*one file at a time*')
$qi = New-Item2 'https://youtu.be/x'; $qi.Status = 'Queued'
Check 'Free: no queue while a link is waiting' ((Get-FreeBlock 1).Message -like '*no queue*')
$qi.Status = 'Done'
foreach ($m in 50, 30, 10) { [void]$script:StartTimes.Add((Get-Date).AddMinutes(-$m)) }
$blk = Get-FreeBlock 1
Check 'Free: 3 files in the last hour -> blocked, with the time the next one is free' ($blk.Message -like '*3 files per hour*' -and [Math]::Abs(($blk.NextAt - (Get-Date).AddMinutes(10)).TotalSeconds) -lt 5)
$script:StartTimes.Clear(); foreach ($m in 70, 30, 10) { [void]$script:StartTimes.Add((Get-Date).AddMinutes(-$m)) }
Check 'Free: a file older than an hour no longer counts' ($null -eq (Get-FreeBlock 1))
$script:Premium = $true
Check 'Premium: never blocked by the Free rules (queue allowed)' ($null -eq (Get-FreeBlock 5))
$script:Premium = $false

# ================= albums =================
Check 'Clean-Subfolder makes a safe folder name' ((Clean-Subfolder 'Rock & Roll: "Vol 1"/x') -eq 'Rock & Roll_ _Vol 1__x' -and (Clean-Subfolder '..') -eq '' -and (Clean-Subfolder '../etc') -eq '_etc')
Check 'Clean-Album keeps what was typed (minus control characters)' ((Clean-Album "  Road`tTrip ") -eq 'RoadTrip' -or (Clean-Album "  Road Trip ") -eq 'Road Trip')
$env:FAKE_ARGS_LOG = Join-Path ([IO.Path]::GetTempPath()) 'ytdl-fake-args-album.txt'; Remove-Item $env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
$script:Items.Clear(); $script:Premium = $true
$al = New-Item2 'https://youtu.be/album1' 'MP3'; $al | Add-Member NoteProperty Album 'Rock & Roll: "Vol 1" \1' -Force; $al | Add-Member NoteProperty StartedAt $null -Force
Run-Item $al
$argsAlbum = Get-Content $env:FAKE_ARGS_LOG -Raw
Check 'album: tag flags are sent (copy id into meta_album, then replace its text)' ($argsAlbum -match '--parse-metadata' -and $argsAlbum -match '%\(id\)s:%\(meta_album\)s' -and $argsAlbum -match '--replace-in-metadata')
Check 'album: backslashes in the name are doubled for yt-dlp' ($argsAlbum -match [regex]::Escape('Rock & Roll: "Vol 1" \\1'))
Check 'album: the file goes into the album sub-folder' ($argsAlbum -like '*Rock & Roll_ _Vol 1_*')
Remove-Item $env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
$none = New-Item2 'https://youtu.be/noalbum' 'MP3'; $none | Add-Member NoteProperty Album '' -Force; $none | Add-Member NoteProperty StartedAt $null -Force
Run-Item $none
Check 'no album: no tag flags and no sub-folder' ((Get-Content $env:FAKE_ARGS_LOG -Raw) -notmatch 'replace-in-metadata')
# a failed download is refunded (does not use up the hour)
$script:StartTimes.Clear()
$bad = New-Item2 'https://youtu.be/fail-refund' 'MP3'; $bad | Add-Member NoteProperty Album '' -Force; $bad | Add-Member NoteProperty StartedAt $null -Force
Run-Item $bad
Check 'failed download is not counted against the hourly allowance' ($bad.Status -eq 'Failed' -and $script:StartTimes.Count -eq 0)
$ok = New-Item2 'https://youtu.be/ok-counted' 'MP3'; $ok | Add-Member NoteProperty Album '' -Force; $ok | Add-Member NoteProperty StartedAt $null -Force
Run-Item $ok
Check 'successful download counts' ($ok.Status -eq 'Done' -and $script:StartTimes.Count -eq 1)

# ================= store info (price + buy link) =================
$srvDir = Join-Path ([IO.Path]::GetTempPath()) 'ytdl-store-test'; New-Item -ItemType Directory -Force -Path $srvDir | Out-Null
Set-Content -Path (Join-Path $srvDir 'store.json') -Value '{"name":"Premium","price":"$1.49","url":"https://example.com/buy","message":"Hello"}'
$port = 18765; $py = Start-Process python3 -ArgumentList @('-m','http.server',"$port",'--bind','127.0.0.1','--directory',$srvDir) -PassThru
Start-Sleep -Milliseconds 800
$env:YTDL_STORE_URL = "http://127.0.0.1:$port/store.json"
$si = Get-StoreInfo
Check 'store info: price and buy link come from the project page' ($si.Price -eq '$1.49' -and $si.Url -eq 'https://example.com/buy' -and $si.Message -eq 'Hello')
Set-Content -Path (Join-Path $srvDir 'store.json') -Value '{"price":"$2","url":"http://insecure.example/buy"}'
Check 'store info: a non-https buy link is ignored' ((Get-StoreInfo).Url -eq '')
Stop-Process -Id $py.Id -Force -ErrorAction SilentlyContinue
$env:YTDL_STORE_URL = 'http://127.0.0.1:9/none'
$si = Get-StoreInfo
Check 'store info: unreachable page -> safe defaults ($0.99, no link)' ($si.Price -eq '$0.99' -and $si.Url -eq '')

Write-Host "---- failures: $fail"
