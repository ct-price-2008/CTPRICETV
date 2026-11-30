param([string]$Saida, [string]$Header)
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Saida | Out-Null

$verdeEsc = [System.Drawing.Color]::FromArgb(3,54,27)
$verde    = [System.Drawing.Color]::FromArgb(10,110,53)
$verdeCl  = [System.Drawing.Color]::FromArgb(19,145,74)
$neon     = [System.Drawing.Color]::FromArgb(57,226,107)
$branco   = [System.Drawing.Color]::White

function Novo-Quadro($w, $h) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
  return @($bmp, $g)
}
function Fundo-Verde($g, $w, $h) {
  $r = New-Object System.Drawing.Rectangle 0, 0, $w, $h
  $b = New-Object System.Drawing.Drawing2D.LinearGradientBrush $r, $verdeCl, $verdeEsc, 35
  $g.FillRectangle($b, $r)
}
function Texto($g, $t, $tam, $cor, $x, $y, $peso = 'Bold', $w = 0) {
  $f = New-Object System.Drawing.Font 'Segoe UI', $tam, ([System.Drawing.FontStyle]::$peso), ([System.Drawing.GraphicsUnit]::Pixel)
  $b = New-Object System.Drawing.SolidBrush $cor
  if ($w -gt 0) { $g.DrawString($t, $f, $b, (New-Object System.Drawing.RectangleF $x, $y, $w, 2000)) } else { $g.DrawString($t, $f, $b, $x, $y) }
}
function Cabecalho($g, $w, $alt) {
  if (Test-Path $Header) {
    $img = [System.Drawing.Image]::FromFile($Header)
    $esc = $alt / $img.Height; $lw = [int]($img.Width * $esc)
    $g.DrawImage($img, 0, 0, [Math]::Max($lw, $w), $alt); $img.Dispose()
  }
}

# 1) Boas-vindas
$q = Novo-Quadro 1920 1080; $bmp = $q[0]; $g = $q[1]
Fundo-Verde $g 1920 1080; Cabecalho $g 1920 240
Texto $g 'SEJA BEM-VINDO' 44 $neon 140 360
Texto $g 'à CT Price Organização Contábil' 100 $branco 130 420 'Bold' 1660
Texto $g 'Contabilidade, fiscal, pessoal e consultoria para a sua empresa crescer com segurança.' 44 ([System.Drawing.Color]::FromArgb(225,255,255,255)) 140 620 'Regular' 1600
Texto $g 'Imagem de exemplo · 1920 × 1080' 28 ([System.Drawing.Color]::FromArgb(160,255,255,255)) 140 980 'Regular'
$bmp.Save("$Saida\01-boas-vindas-1920x1080.png", [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()

# 2) Comunicado (fundo claro)
$q = Novo-Quadro 1920 1080; $bmp = $q[0]; $g = $q[1]
$g.Clear([System.Drawing.Color]::FromArgb(243,245,248)); Cabecalho $g 1920 240
$card = New-Object System.Drawing.Rectangle 140, 320, 1640, 640
$g.FillRectangle((New-Object System.Drawing.SolidBrush $branco), $card)
$g.FillRectangle((New-Object System.Drawing.SolidBrush $verde), 140, 320, 18, 640)
Texto $g 'COMUNICADO' 40 $verde 220 370
Texto $g 'Reunião geral da equipe' 96 ([System.Drawing.Color]::FromArgb(20,32,43)) 210 430
Texto $g 'Sexta-feira, às 9h, na sala de reuniões do térreo. Presença de todos os setores.' 48 ([System.Drawing.Color]::FromArgb(91,103,118)) 220 600 'Regular' 1480
Texto $g 'Imagem de exemplo · 1920 × 1080' 28 ([System.Drawing.Color]::FromArgb(140,91,103,118)) 220 880 'Regular'
$bmp.Save("$Saida\02-comunicado-1920x1080.jpg", [System.Drawing.Imaging.ImageFormat]::Jpeg); $g.Dispose(); $bmp.Dispose()

# 3) Teste de nitidez (Full HD) e a mesma arte em baixa resolução
function Teste-Nitidez($w, $h, $arquivo) {
  $q = Novo-Quadro 1920 1080; $bmp = $q[0]; $g = $q[1]
  $g.Clear($branco)
  $preto = [System.Drawing.Color]::Black
  Texto $g "TESTE DE NITIDEZ · arquivo de $w × $h" 56 $verdeEsc 80 50
  # linhas finas de 1, 2 e 4 pixels (sem suavização, para ficarem nítidas)
  $g.SmoothingMode = 'None'; $g.PixelOffsetMode = 'None'
  $x = 80
  foreach ($esp in 1, 2, 4) {
    for ($i = 0; $i -lt 40; $i++) { $g.FillRectangle((New-Object System.Drawing.SolidBrush $preto), $x + $i * 2 * $esp, 180, $esp, 300) }
    Texto $g "linhas de $esp px" 30 $preto $x 495 'Regular'
    $x += 80 * $esp + 140
  }
  # tamanhos de texto
  $y = 580
  foreach ($t in 16, 20, 28, 40, 60) { Texto $g "Texto de $t px · CT Price Organização Contábil 0123456789" $t $preto 80 $y 'Regular'; $y += $t + 22 }
  # faixas de cor
  $cores = @($verdeEsc, $verde, $verdeCl, $neon, [System.Drawing.Color]::FromArgb(20,32,43), [System.Drawing.Color]::FromArgb(180,35,24), [System.Drawing.Color]::FromArgb(47,129,247))
  for ($i = 0; $i -lt $cores.Count; $i++) { $g.FillRectangle((New-Object System.Drawing.SolidBrush $cores[$i]), 1180 + ($i % 4) * 170, 180 + [Math]::Floor($i / 4) * 170, 150, 150) }
  $g.Dispose()
  if ($w -ne 1920) {
    $peq = New-Object System.Drawing.Bitmap $w, $h
    $g2 = [System.Drawing.Graphics]::FromImage($peq); $g2.InterpolationMode = 'HighQualityBicubic'
    $g2.DrawImage($bmp, 0, 0, $w, $h); $g2.Dispose(); $bmp.Dispose(); $bmp = $peq
  }
  $bmp.Save("$Saida\$arquivo", [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
Teste-Nitidez 1920 1080 '03-teste-nitidez-1920x1080.png'
Teste-Nitidez 960 540 '04-teste-nitidez-BAIXA-960x540.png'

# 5) Vertical (para ver as bordas)
$q = Novo-Quadro 1080 1920; $bmp = $q[0]; $g = $q[1]
Fundo-Verde $g 1080 1920
Texto $g 'IMAGEM VERTICAL' 52 $neon 90 300
Texto $g 'Formato de celular / story (1080 × 1920).' 80 $branco 80 380 'Bold' 920
Texto $g 'Na TV ela aparece no meio, com bordas dos lados. Para ocupar a tela toda, use 1920 × 1080 na horizontal.' 46 ([System.Drawing.Color]::FromArgb(225,255,255,255)) 90 900 'Regular' 900
$bmp.Save("$Saida\05-vertical-1080x1920.png", [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()

Get-ChildItem $Saida | Select-Object Name, @{n='KB';e={[int]($_.Length/1KB)}}
