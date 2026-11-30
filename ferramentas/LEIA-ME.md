# Ferramentas de teste (Windows)

Scripts PowerShell que geram os arquivos de exemplo usados para testar as TVs. Salve-os como **UTF-8 com BOM** se editar (senão os acentos quebram no PowerShell 5.1).

- `gerar-exemplos.ps1 -Saida <pasta> -Header assets\ct-header.jpg` — imagens 1920x1080 (boas-vindas, comunicado, teste de nitidez), uma baixa resolução (960x540) e uma vertical, para ver os avisos de qualidade na central.
- `video-pessoas.ps1` — vídeo com duas apresentadoras desenhadas falando (precisa do FFmpeg: `winget install Gyan.FFmpeg`).

Outros vídeos usados nos testes:
- Vídeo de contagem regressiva com bipes (20 s) feito direto com FFmpeg.
- Vídeo de pessoas reais do Pexels (uso gratuito): https://www.pexels.com/pt-br/video/negocio-empresa-colegas-companheiros-8643706/ com narração da voz Maria.
