# Test timecode i markerow (3.9). Dwa kanaly nagrywaja, dostaja markery (co 3 s i przez OSC, z nazwa i dla jednego kanalu).
# Sprawdzane: markery w pliku opisu (polozenie, nazwa, timecode), eksport EDL i XML, sciezka timecode w MOV zgodna (mp4mux jej nie zapisuje)
# z opisem, ten sam timecode startu w obu kanalach, drop-frame dla 29,97, ciagly timecode kolejnych czesci po splicie.
# Uzycie:  tests\markers_test.ps1 [-Exe build\IsoRecorder.exe]     Kod wyjscia 0 = wszystko poprawne.
param([string]$Exe, [int]$OscPort = 18011)
$ErrorActionPreference = 'Stop'
$inv = [cultureinfo]::InvariantCulture
$root = Split-Path $PSScriptRoot
if (-not $Exe) { $Exe = "$root\build\IsoRecorder.exe" }
if ($Exe -like "*\build\*") {
    $qt = Get-ChildItem C:\Qt -Directory | ForEach-Object { Get-ChildItem $_.FullName -Directory -Filter 'msvc*_64' } |
        Sort-Object FullName | Select-Object -Last 1 -ExpandProperty FullName
    $gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
    if (-not $gst) { $gst = "$env:LOCALAPPDATA\Programs\gstreamer\1.0\msvc_x86_64" }
    $env:PATH = "$qt\bin;$($gst.TrimEnd('\'))\bin;$env:PATH"
}
$script:fail = 0
function Check($name, $ok, $detail) { "{0}  {1}  {2}" -f $(if ($ok) { 'ok  ' } else { 'BLAD' }), $name, $detail; if (-not $ok) { $script:fail++ } }
function Send-Osc([string]$Path, [string]$Text) {
    function Pad($t) { $b = [Text.Encoding]::UTF8.GetBytes($t) + [byte]0; while ($b.Length % 4) { $b += [byte]0 }; $b }
    $packet = [byte[]]((Pad $Path) + $(if ($Text) { (Pad ',s') + (Pad $Text) } else { Pad ',' }))
    $udp = New-Object Net.Sockets.UdpClient
    [void]$udp.Send($packet, $packet.Length, '127.0.0.1', $OscPort)
    $udp.Close()
}
# timecode "HH:MM:SS:FF" (lub ";FF") jako numer klatki doby
function Frames($tc, $fps) {
    $p = $tc -split '[:;]' | ForEach-Object { [int]$_ }
    $nominal = [math]::Round($fps)
    $n = (($p[0] * 3600 + $p[1] * 60 + $p[2]) * $nominal) + $p[3]
    if ($tc.Contains(';')) { $min = $p[0] * 60 + $p[1]; $n -= ($nominal / 15) * ($min - [math]::Floor($min / 10)) }
    $n
}

foreach ($case in @(@('mov', 25, 25.0), @('mp4', 29970, (30000 / 1001)), @('mkv', 59940, (60000 / 1001)))) {
    $container, $code, $fps = $case
    $out = Join-Path $env:TEMP "isorec_mark_$(Get-Date -Format 'HHmmssfff')"
    New-Item -ItemType Directory $out | Out-Null
    $a = @('--demo', 2, '--lang', 'en', '--out', $out, '--container', $container, '--fps', $code, '--audio', 'none', '--osc-port', $OscPort,
           '--rec-test', 14, '--marker-every', 4, '--split-every', 6)
    $p = Start-Process $Exe -ArgumentList $a -PassThru
    Start-Sleep 9
    Send-Osc '/isorec/marker' 'Goal | home'
    Start-Sleep 2
    Send-Osc '/isorec/ch/2/marker' 'Only two'
    if (-not $p.WaitForExit(90000)) { $p.Kill() }
    $name = "$container $([math]::Round($fps, 2)) fps"
    $recs = @(Get-ChildItem $out -Filter *.json | Sort-Object Name | ForEach-Object {
        [pscustomobject]@{ File = $_; J = (Get-Content $_.FullName -Raw -Encoding utf8 | ConvertFrom-Json) } })
    Check "$name : dwa nagrania" ($recs.Count -eq 2) "($($recs.Count))"
    if ($recs.Count -ne 2) { Remove-Item $out -Recurse -Force; continue }
    $drop = $code -ne 25
    Check "$name : ten sam timecode startu, drop-frame = $drop" ($recs[0].J.timecode.start -eq $recs[1].J.timecode.start -and
        $recs[0].J.timecode.dropFrame -eq $drop -and $recs[0].J.timecode.start.Contains(';') -eq $drop) "($($recs[0].J.timecode.start) / $($recs[1].J.timecode.start))"
    foreach ($r in $recs) {
        $j = $r.J; $n = "$name, $($j.channel)"
        $m = @($j.markers)
        $named = @($m | Where-Object { $_.name -eq 'Goal | home' })
        $two = @($m | Where-Object { $_.name -eq 'Only two' })
        $wantTwo = if ($j.index -eq 2) { 1 } else { 0 }
        $sorted = $true; for ($i = 1; $i -lt $m.Count; $i++) { if ($m[$i].atMs -lt $m[$i - 1].atMs) { $sorted = $false } }
        Check "$n : markery (z licznika, z OSC z nazwa, tylko dla kanalu 2)" ($m.Count -ge 3 -and $named.Count -eq 1 -and $two.Count -eq $wantTwo -and $sorted -and $m[-1].atMs -lt 15000) `
            "($($m.Count): $(($m | ForEach-Object { '{0} @{1:N1}s' -f $_.name, ($_.atMs / 1000) }) -join ', '))"
        # timecode markera = timecode startu + polozenie
        $err = 0; foreach ($x in $m) { $d = [math]::Abs((Frames $x.timecode $fps) - (Frames $j.timecode.start $fps) - $x.atMs / 1000 * $fps); if ($d -gt $err) { $err = $d } }
        Check "$n : timecode markerow zgodny z polozeniem" ($err -le 1.01) ("(najwiekszy blad {0:N2} klatki)" -f $err)
        $base = Join-Path $out $r.File.BaseName
        $edl = if (Test-Path -LiteralPath "$base.markers.edl") { Get-Content -LiteralPath "$base.markers.edl" -Encoding utf8 } else { @() }
        $xmlOk = $false
        if (Test-Path -LiteralPath "$base.premiere.xml") { $x = [xml](Get-Content -LiteralPath "$base.premiere.xml" -Raw -Encoding utf8); $xmlOk = @($x.xmeml.sequence.marker).Count -eq $m.Count }
        Check "$n : eksport EDL i XML" (@($edl | Where-Object { $_ -match '\|C:ResolveColorBlue \|M:' }).Count -eq $m.Count -and $xmlOk) ''
        Check "$n : co najmniej dwie czesci z timecode" ($j.parts.Count -ge 2 -and @($j.parts | Where-Object { $_.timecode }).Count -eq $j.parts.Count) "($($j.parts.Count))"
        $bad = @()
        foreach ($part in $j.parts) {
            $f = Join-Path $out $part.file
            $frames = [int](ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0 $f).Trim(',')
            if ($frames -lt 20) { $bad += "$($part.file): klatek $frames" }
            if ($container -eq 'mov') {
                $tc = @(ffprobe -v error -show_entries stream_tags=timecode -of csv=p=0 $f | Where-Object { $_ })[0]
                if (-not $tc) { $bad += "$($part.file): brak timecode w pliku" }
                elseif ([math]::Abs((Frames $tc.Trim(',') $fps) - (Frames $part.timecode $fps)) -gt 1) { $bad += "$($part.file): w pliku $tc, w opisie $($part.timecode)" }
            }
        }
        Check "$n : pliki czesci$(if ($container -eq 'mov') { ' i sciezka timecode' })" ($bad.Count -eq 0) ($bad -join '; ')
    }
    Remove-Item $out -Recurse -Force
}
"Wynik: bledow $script:fail"
exit $script:fail
