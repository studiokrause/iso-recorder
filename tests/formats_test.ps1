# Test formatow kanalu (3.8): rozdzielczosci do 3840x2160 i klatkaze ulamkowe, oraz skalowanie zrodla o innym rozmiarze.
# 1. Generator testowy: dla kazdego formatu nagranie i kontrola ffprobe (rozmiar, klatkaz, liczba klatek, ciaglosc).
# 2. Wejscie SRT o innym rozmiarze niz kanal (nadajnik ffmpeg): plik ma format kanalu, a obraz 4:3 w kanale 16:9 ma
#    czarne pasy po bokach - na karcie graficznej i na procesorze (ISOREC_NO_GPU=1).
# Uzycie:  tests\formats_test.ps1 [-Seconds 8] [-Port 9960] [-Exe build\IsoRecorder.exe]     Kod wyjscia 0 = wszystko poprawne.
param([int]$Seconds = 8, [int]$Port = 9960, [string]$Exe)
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

# $sender: argumenty ffmpeg; nadajnik SRT przyjmuje jedno polaczenie, a --size restartuje kanal, wiec jest wznawiany
function Record($appArgs, $seconds, $sender) {
    $snd = $null
    if ($sender) { $snd = Start-Process ffmpeg -ArgumentList $sender -PassThru -WindowStyle Hidden }
    $out = Join-Path $env:TEMP "isorec_fmt_$(Get-Date -Format 'HHmmssfff')"
    New-Item -ItemType Directory $out | Out-Null
    $p = Start-Process $Exe -ArgumentList (@('--demo', 1, '--lang', 'en', '--out', $out, '--rec-test', $seconds) + $appArgs) -PassThru
    $until = (Get-Date).AddSeconds($seconds + 60)
    while (-not $p.WaitForExit(300)) {
        if ($sender -and $snd.HasExited) { $snd = Start-Process ffmpeg -ArgumentList $sender -PassThru -WindowStyle Hidden }
        if ((Get-Date) -gt $until) { $p.Kill() }
    }
    if ($snd -and -not $snd.HasExited) { try { $snd.Kill() } catch { } }     # nadajnik moze wlasnie konczyc sie sam
    $out
}
function Probe($file) {
    $s = (ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=width,height,r_frame_rate,nb_read_packets -of json $file | ConvertFrom-Json).streams[0]
    $pts = @(ffprobe -v error -select_streams v:0 -show_entries packet=pts_time -of csv=p=0 $file | ForEach-Object { [double]::Parse($_.Trim(','), $inv) } | Sort-Object)
    $gap = 0.0; for ($i = 1; $i -lt $pts.Count; $i++) { $d = $pts[$i] - $pts[$i - 1]; if ($d -gt $gap) { $gap = $d } }
    [pscustomobject]@{ W = $s.width; H = $s.height; Rate = $s.r_frame_rate; Frames = [int]$s.nb_read_packets; Gap = $gap }
}

# kod klatkazu programu -> ulamek
$cases = @(
    @('1280x720', 23976, 24000, 1001), @('1280x720', 24, 24, 1), @('1920x1080', 25, 25, 1), @('1920x1080', 29970, 30000, 1001),
    @('1920x1080', 59940, 60000, 1001), @('1280x720', 60, 60, 1), @('3840x2160', 25, 25, 1), @('3840x2160', 29970, 30000, 1001)
)
foreach ($c in $cases) {
    $size, $code, $num, $den = $c
    $out = Record @('--size', $size, '--fps', $code) $Seconds
    $name = "$size $num/$den"
    $sc = Get-ChildItem $out -Filter *.json | Select-Object -First 1
    if (-not $sc) { Check $name $false 'brak nagrania'; Remove-Item $out -Recurse -Force; continue }
    $j = Get-Content $sc.FullName -Raw -Encoding utf8 | ConvertFrom-Json
    $i = Probe (Join-Path $out $j.parts[0].file)
    $r = $i.Rate -split '/'
    $rate = [double]$r[0] / [double]$r[1]
    $want = $num / $den
    $minFrames = ($Seconds - 1.0) * $want
    Check $name ($j.clean -and "$($i.W)x$($i.H)" -eq $size -and [math]::Abs($rate - $want) -lt 0.01 -and $i.Frames -ge $minFrames -and $i.Gap -lt 1.6 / $want -and [math]::Abs($j.video.fps - $want) -lt 0.001) `
        ("plik {0}x{1} {2}, {3} klatek (min {4:N0}), przerwa {5:N3} s" -f $i.W, $i.H, $i.Rate, $i.Frames, $minFrames, $i.Gap)
    Remove-Item $out -Recurse -Force
}

# srednia jasnosc wycinka klatki
function Luma($file, $crop) {
    $line = ffmpeg -hide_banner -loglevel error -ss 3 -i $file -frames:v 1 -vf "crop=$crop,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - 2>$null |
        Select-String 'YAVG=' | Select-Object -First 1
    if ($line) { [double]::Parse(($line.Line -replace '.*YAVG=', ''), $inv) } else { -1 }
}
foreach ($case in @(@('1024x768', '1920x1080'), @('1920x1080', '1280x720'))) {
    $srcSize, $chSize = $case
    foreach ($noGpu in 0, 1) {
        $a = "-hide_banner -loglevel error -re -f lavfi -i color=c=white:size=${srcSize}:rate=25 -f lavfi -i sine=sample_rate=48000 " +
             "-c:v libx264 -preset ultrafast -tune zerolatency -g 25 -pix_fmt yuv420p -c:a aac -f mpegts `"srt://127.0.0.1:$($Port)?mode=listener`""
        $env:ISOREC_NO_GPU = "$noGpu"
        $out = Record @('--size', $chSize, '--input', 'srt', '--uri', "srt://127.0.0.1:$Port") 8 $a
        $env:ISOREC_NO_GPU = $null
        $name = "SRT $srcSize -> kanal $chSize, $(if ($noGpu) { 'procesor' } else { 'karta' })"
        $sc = Get-ChildItem $out -Filter *.json | Select-Object -First 1
        if (-not $sc) { Check $name $false 'brak nagrania'; Remove-Item $out -Recurse -Force; continue }
        $j = Get-Content $sc.FullName -Raw -Encoding utf8 | ConvertFrom-Json
        $f = Join-Path $out $j.parts[0].file
        $i = Probe $f
        $mid = Luma $f 'iw/10:ih/10:iw*0.45:ih*0.45'
        $side = Luma $f 'iw/20:ih:0:0'
        $bars = $srcSize -eq '1024x768'
        $sideOk = if ($bars) { $side -lt 30 } else { $side -gt 200 }
        Check $name ("$($i.W)x$($i.H)" -eq $chSize -and $mid -gt 200 -and $sideOk -and $i.Frames -ge 150) `
            ("plik {0}x{1}, {2} klatek, jasnosc srodek {3:N0}, brzeg {4:N0}" -f $i.W, $i.H, $i.Frames, $mid, $side)
        if ($env:ISOREC_KEEP) { "pliki: $out" } else { Remove-Item $out -Recurse -Force }
        $Port++
    }
}
"Wynik: bledow $script:fail"
exit $script:fail
