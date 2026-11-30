$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech, System.Drawing
$W = 1920; $H = 1080; $RATE = 22050; $FPS = 15
# Gera um vídeo de teste (1920x1080, ~29 s) com duas apresentadoras desenhadas falando com a voz "Microsoft Maria" do Windows.
# Uso: powershell -ExecutionPolicy Bypass -File ferramentas\video-pessoas.ps1   (salve este arquivo como UTF-8 com BOM)
$work = Join-Path $env:TEMP 'ctprice-video-pessoas'; New-Item -ItemType Directory -Force $work | Out-Null
$saida = Join-Path $PSScriptRoot '07-video-pessoas-falando-1920x1080.mp4'
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ffmpeg) { $ffmpeg = (Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Recurse -Filter ffmpeg.exe | Select-Object -First 1).FullName }

$pessoas = @(
  @{ nome = 'Ana'; cargo = 'Recepção';    x = 640;  pele = '#F1C7A5'; cabelo = '#4A2C1A'; roupa = '#0A6E35'; longo = $true;  taxa = 0 },
  @{ nome = 'Bia'; cargo = 'Atendimento'; x = 1280; pele = '#A8714F'; cabelo = '#1C1410'; roupa = '#3E4C59'; longo = $false; taxa = 1 }
)
$falas = @(
  @{ p = 0; t = 'Olá! Bem-vindos à CT Price Organização Contábil.' },
  @{ p = 1; t = 'Este é um vídeo de teste das nossas TVs. Se você está ouvindo esta voz, o som está funcionando.' },
  @{ p = 0; t = 'Aqui vão aparecer avisos, comunicados e os resultados da equipe.' },
  @{ p = 1; t = 'Obrigada pela visita e tenha um ótimo dia!' }
)

# ---------- 1. falas (voz Maria) em PCM 16 bits mono ----------
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo($RATE, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
$voz = New-Object System.Speech.Synthesis.SpeechSynthesizer
$voz.SelectVoice('Microsoft Maria Desktop')
$pcm = New-Object System.Collections.Generic.List[byte]
$linha = New-Object System.Collections.Generic.List[int]   # fala ativa por amostra (-1 = pausa)
function Add-Silencio($seg, $idx) { $n = [int]($RATE * $seg); $pcm.AddRange((New-Object byte[] ($n * 2))); for ($i = 0; $i -lt $n; $i++) { $linha.Add($idx) } }
Add-Silencio 0.8 -2
for ($f = 0; $f -lt $falas.Count; $f++) {
  $voz.Rate = $pessoas[$falas[$f].p].taxa
  $ms = New-Object System.IO.MemoryStream
  $voz.SetOutputToAudioStream($ms, $fmt); $voz.Speak($falas[$f].t); $voz.SetOutputToNull()
  $b = $ms.ToArray(); $pcm.AddRange($b); for ($i = 0; $i -lt $b.Length / 2; $i++) { $linha.Add($f) }
  Add-Silencio 0.6 (-100 - $f)
}
Add-Silencio 0.8 (-100 - ($falas.Count - 1))
$dados = $pcm.ToArray()
$wav = Join-Path $work 'audio.wav'
$fs = [System.IO.File]::Create($wav); $bw = New-Object System.IO.BinaryWriter($fs)
$bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $bw.Write([int](36 + $dados.Length)); $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
$bw.Write([int]16); $bw.Write([int16]1); $bw.Write([int16]1); $bw.Write([int]$RATE); $bw.Write([int]($RATE * 2)); $bw.Write([int16]2); $bw.Write([int16]16)
$bw.Write([Text.Encoding]::ASCII.GetBytes('data')); $bw.Write([int]$dados.Length); $bw.Write($dados); $bw.Close()

# ---------- 2. boca por quadro (volume) ----------
$porQuadro = [int]($RATE / $FPS); $nq = [math]::Floor($linha.Count / $porQuadro)
$rms = New-Object double[] $nq; $max = 1
for ($q = 0; $q -lt $nq; $q++) {
  $s = 0.0; for ($i = 0; $i -lt $porQuadro; $i += 3) { $k = ($q * $porQuadro + $i) * 2; $v = [BitConverter]::ToInt16($dados, $k); $s += $v * $v }
  $rms[$q] = [math]::Sqrt($s / ($porQuadro / 3)); if ($rms[$q] -gt $max) { $max = $rms[$q] }
}

# ---------- 3. desenho ----------
function C($h) { [System.Drawing.ColorTranslator]::FromHtml($h) }
$topo = [System.Drawing.Image]::FromFile((Join-Path $PSScriptRoot '..\assets\ct-header.jpg'))
$fTxt = New-Object System.Drawing.Font('Segoe UI Semibold', 40)
$fNome = New-Object System.Drawing.Font('Segoe UI', 26, [System.Drawing.FontStyle]::Bold)
$fCargo = New-Object System.Drawing.Font('Segoe UI', 20)

function Draw-Pessoa($g, $p, $boca, $pisca, $falando) {
  $cx = $p.x; $cy = 430
  if ($falando) { $g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(90, 255, 255, 255))), $cx - 290, $cy - 260, 580, 640) }
  $pele = New-Object System.Drawing.SolidBrush (C $p.pele); $cab = New-Object System.Drawing.SolidBrush (C $p.cabelo)
  if ($p.longo) { $g.FillEllipse($cab, $cx - 165, $cy - 170, 330, 470) }
  # corpo
  $g.FillEllipse((New-Object System.Drawing.SolidBrush (C $p.roupa)), $cx - 230, $cy + 190, 460, 420)
  $g.FillRectangle($pele, $cx - 38, $cy + 110, 76, 110)
  $g.FillPie($pele, $cx - 60, $cy + 150, 120, 110, 0, 180)
  # orelhas e cabeça
  $g.FillEllipse($pele, $cx - 140, $cy - 20, 50, 80); $g.FillEllipse($pele, $cx + 90, $cy - 20, 50, 80)
  $g.FillEllipse($pele, $cx - 120, $cy - 150, 240, 290)
  # cabelo da frente
  if ($p.longo) { $g.FillPie($cab, $cx - 128, $cy - 165, 256, 200, 180, 180); $g.FillEllipse($cab, $cx - 132, $cy - 110, 42, 150) }
  else { foreach ($a in -100, -60, -20, 20, 60) { $g.FillEllipse($cab, $cx + $a - 30, $cy - 175, 90, 90) }; $g.FillPie($cab, $cx - 125, $cy - 160, 250, 170, 180, 180) }
  # sobrancelhas
  $pS = New-Object System.Drawing.Pen ((C $p.cabelo), 8); $pS.StartCap = 'Round'; $pS.EndCap = 'Round'
  $g.DrawArc($pS, $cx - 78, $cy - 48, 50, 24, 200, 140); $g.DrawArc($pS, $cx + 28, $cy - 48, 50, 24, 200, 140)
  # olhos
  if ($pisca) { $pO = New-Object System.Drawing.Pen ((C '#2B1A10'), 6); $g.DrawArc($pO, $cx - 72, $cy - 20, 40, 20, 0, 180); $g.DrawArc($pO, $cx + 32, $cy - 20, 40, 20, 0, 180) }
  else {
    $g.FillEllipse([System.Drawing.Brushes]::White, $cx - 74, $cy - 22, 44, 30); $g.FillEllipse([System.Drawing.Brushes]::White, $cx + 30, $cy - 22, 44, 30)
    $ir = New-Object System.Drawing.SolidBrush (C '#3B2416')
    $g.FillEllipse($ir, $cx - 62, $cy - 19, 22, 24); $g.FillEllipse($ir, $cx + 42, $cy - 19, 22, 24)
    $g.FillEllipse([System.Drawing.Brushes]::White, $cx - 54, $cy - 15, 7, 7); $g.FillEllipse([System.Drawing.Brushes]::White, $cx + 50, $cy - 15, 7, 7)
  }
  # nariz e bochechas
  $g.DrawArc((New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(120, 90, 40, 20)), 5), $cx - 14, $cy + 10, 28, 30, 20, 140)
  $boch = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(70, 230, 90, 90))
  $g.FillEllipse($boch, $cx - 100, $cy + 30, 50, 30); $g.FillEllipse($boch, $cx + 50, $cy + 30, 50, 30)
  # boca
  $my = $cy + 78
  switch ($boca) {
    0 { $pb = New-Object System.Drawing.Pen ((C '#8A3030'), 7); $pb.StartCap = 'Round'; $pb.EndCap = 'Round'; $g.DrawArc($pb, $cx - 32, $my - 20, 64, 30, 20, 140) }
    1 { $g.FillEllipse((New-Object System.Drawing.SolidBrush (C '#5A1E1E')), $cx - 28, $my - 8, 56, 24) }
    2 { $g.FillEllipse((New-Object System.Drawing.SolidBrush (C '#5A1E1E')), $cx - 32, $my - 14, 64, 46)
        $g.FillRectangle([System.Drawing.Brushes]::White, $cx - 20, $my - 12, 40, 9)
        $g.FillEllipse((New-Object System.Drawing.SolidBrush (C '#C8505A')), $cx - 18, $my + 14, 36, 16) }
  }
}

$cache = @{}
function Get-Quadro($fala, $falandoAgora, $boca, $pisca) {
  $key = "f$($fala)_$([int]$falandoAgora)_$($boca)_$([int]$pisca)"
  if ($cache.ContainsKey($key)) { return $cache[$key] }
  $bmp = New-Object System.Drawing.Bitmap($W, $H); $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
  $fundo = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Point(0, 0)), (New-Object System.Drawing.Point(0, $H)), (C '#EEF6F0'), (C '#C9E2D1'))
  $g.FillRectangle($fundo, 0, 0, $W, $H)
  # janelas ao fundo
  $jan = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(60, 255, 255, 255))
  foreach ($jx in 120, 1500) { $g.FillRectangle($jan, $jx, 230, 300, 420) }
  # faixa do topo com o logo oficial
  $g.FillRectangle((New-Object System.Drawing.SolidBrush (C '#05471F')), 0, 0, $W, 150)
  $g.DrawImage($topo, 0, 0, [int]($topo.Width * 150 / $topo.Height), 150)
  $pf = if ($fala -ge 0) { $falas[$fala].p } else { -1 }
  for ($i = 0; $i -lt 2; $i++) { $fal = ($falandoAgora -and $i -eq $pf); Draw-Pessoa $g $pessoas[$i] ($(if ($fal) { $boca } else { 0 })) $pisca $fal }
  # bancada e legenda
  $g.FillRectangle((New-Object System.Drawing.SolidBrush (C '#05471F')), 0, 790, $W, 290)
  $g.FillRectangle((New-Object System.Drawing.SolidBrush (C '#2FBF5C')), 0, 790, $W, 8)
  foreach ($p in $pessoas) {
    $g.FillRectangle((New-Object System.Drawing.SolidBrush (C '#03361B')), $p.x - 150, 812, 300, 78)
    $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'
    $g.DrawString($p.nome, $fNome, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(($p.x - 150), 814, 300, 40)), $sf)
    $g.DrawString($p.cargo, $fCargo, (New-Object System.Drawing.SolidBrush (C '#39E26B')), (New-Object System.Drawing.RectangleF(($p.x - 150), 852, 300, 34)), $sf)
  }
  if ($fala -ge 0) {
    $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $g.DrawString($falas[$fala].t, $fTxt, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(160, 900, 1600, 170)), $sf)
  }
  $g.Dispose()
  $arq = Join-Path $work "$key.png"; $bmp.Save($arq, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  $cache[$key] = $arq; return $arq
}

# ---------- 4. linha do tempo ----------
$seq = New-Object System.Collections.Generic.List[object]
for ($q = 0; $q -lt $nq; $q++) {
  $l = $linha[$q * $porQuadro + [int]($porQuadro / 2)]
  if ($l -ge 0) { $fala = $l; $ativo = $true } elseif ($l -le -100) { $fala = -100 - $l; $ativo = $false } else { $fala = 0; $ativo = $false }
  $r = $rms[$q] / $max
  $boca = if (-not $ativo -or $r -lt 0.07) { 0 } elseif ($r -lt 0.3) { 1 } else { 2 }
  $pisca = ($q % 52) -in 0, 1
  $img = Get-Quadro $fala $ativo $boca $pisca
  if ($seq.Count -and $seq[$seq.Count - 1].img -eq $img) { $seq[$seq.Count - 1].n++ } else { $seq.Add([pscustomobject]@{ img = $img; n = 1 }) }
}
$lista = Join-Path $work 'lista.txt'
$txt = ($seq | % { "file '$($_.img -replace '\\','/')'`nduration $([string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.####}', $_.n / $FPS))" }) -join "`n"
$txt += "`nfile '$($seq[$seq.Count - 1].img -replace '\\','/')'`n"
[IO.File]::WriteAllText($lista, $txt)
"quadros: $nq  imagens: $($cache.Count)  segundos: $([math]::Round($linha.Count / $RATE, 1))"

& $ffmpeg -y -loglevel error -f concat -safe 0 -i $lista -i $wav -vf 'fps=30,format=yuv420p' -c:v libx264 -profile:v high -crf 20 -c:a aac -b:a 160k -ar 48000 -shortest -movflags +faststart $saida
Get-Item $saida | % { "$($_.Name)  $([math]::Round($_.Length / 1KB)) KB" }
