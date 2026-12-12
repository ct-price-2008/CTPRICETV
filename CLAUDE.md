# CT Price TV — instruções para o Claude

Sinalização digital das TVs da CT Price Organização Contábil (Campo Grande/MS). Responda e escreva sempre em **português do Brasil**.
Guia completo para humanos (links, contas, TV, próximos passos): `docs/CONTINUAR.md` — leia antes de começar.

## Arquitetura
- Site estático no **GitHub Pages** (repo público `dp4-hue/ctprice-tv`), publicado por `.github/workflows/publicar.yml` a cada push na `main` e a cada 30 min (cron).
  - O workflow copia `*.html`, `assets/`, `js/` para `_site`, grava `versao.json` com o `GITHUB_SHA`, troca `__BUILD__` em `tv.html` e roda `scripts/buscar-noticias.mjs` → `noticias.json` (RSS do g1 não tem CORS).
- **Supabase** (projeto `rrckjppinswghlwvavvj`): Postgres + RLS, Storage bucket privado `midias` (50 MB; png/jpeg/gif/webp/mp4/webm), Auth e-mail/senha, Realtime (`programacao`, `midias`, `config`, `tv_grupos`).
  - SQL em `supabase/` (001 a 005). Mudanças novas: arquivo `005_…sql`, e o usuário roda no SQL Editor.
  - `003_tvs_sem_login.sql`: papel `anon` lê só o que está em exibição (tvs id/nome/local/ativo, tv_grupos, config, programação ativa, mídias e arquivos dela) e chama `tv_ping`. Nada de escrita sem login.
  - Papéis em `perfis.papel`: `admin`, `editor`, `tv`. Funções: `meu_papel()`, `minha_tv_id()`, `meus_grupos()`, `tv_ping(p_tv_id, p_info)`.
  - Trigger `criar_exibicao_padrao`: toda mídia nova ganha uma linha em `programacao` com duração/validade padrão de `config` (regra de negócio importante para integrações).
  - `004_integracao_imagens.sql`: ferramentas externas disparam imagens com um token (`integracao_criar(nome)` gera, só o hash fica salvo). Fluxo anon: `integracao_iniciar(token, formato)` → upload em `midias/<caminho>` (policy só aceita caminho autorizado, 30 min, uso único) → `integracao_publicar(token, caminho, titulo, destino, duracao, validade, inicio)`. Destino: `todas`, `grupo:NOME`, `tv:NOME` ou nome. Guia para a ferramenta: `docs/INTEGRACAO_IMAGENS.txt`.
  - `005_login_senha_bi.sql`: **login da Central vem do BI CT Price › Login e Senha › Mídia CT Price** (sem aba Equipe; todos entram como `admin`). A lista (e-mail, nome, salt, hash `sha256(salt|senha)`) fica em `acesso_login_senha`, atualizada por `aplicar_login_senha(lista)` (SQL Editor) ou `login_senha_sync(token, lista)` (anon + token de `login_senha_sync_criar()`). Na entrada, a central chama `login_senha_entrar(email, senha)`, que confere o hash e cria/atualiza a conta no Auth; depois faz `signInWithPassword`. Quem sai da lista perde o papel.
- supabase-js UMD `@supabase/supabase-js@2.45.4` (jsdelivr). Chave publicável em `js/config.js`.

## Páginas
- `central.html` — admin (abas Conteúdo, Programação, TVs e grupos, Configurações; login pelo Login e Senha do BI). Segue o padrão visual CT Price (`assets/ctprice.css` copiado da skill **sem alterar**; `assets/ct-header.jpg`). Sem `alert`/`confirm`: usar botão de confirmação em dois cliques.
- `tv.html` — player. **Ao mudar o player, incremente `const VERSAO = 'player-1.x'`** (hoje 1.28).
  - **Sem login** desde 1.14 (`persistSession:false`; a sessão do antigo login `tv` vencia de madrugada e a TV caía na tela de login). A TV escolhida fica em `localStorage['ctprice-tv-id']` (link próprio, tela "Qual é esta TV?" ou OK 5 vezes).
  - Cache offline: IndexedDB (arquivos) + localStorage `ctprice-tv-cache-v2`.
  - Realtime + recarga a cada 2 min; checagem de versão a cada 5 min (compara `BUILD` com `versao.json`).
  - Telas: imagem, vídeo (com som; cai para mudo se bloqueado), aviso, post/vídeo (mídia `aviso` com `conteudo.link`: capa + mensagem + QR Code; capa do YouTube vem de i.ytimg.com, a do Instagram é a imagem enviada em `arquivo_path`; QR em `js/qrcode.js`), relógio, clima (Open-Meteo), notícias (`conteudo.fonte` geral/ms/economia/esportes, `conteudo.qtd` 1–3).
  - Horários sempre em `America/Campo_Grande` (`agoraCG()`, `fmtHora`).
  - Layout em `vh`/`vw`; testar em **960×539 com DPR 2** (é como a TV TCL renderiza). Use `justify-content: safe center`.
  - Link próprio de cada TV: `player.html?tv=<id>` grava a TV no aparelho e abre direto (a central mostra esse link na tabela TVs, com botão Copiar).
  - Demo sem login: `tv.html?demo=clima|noticias|relogio|aviso|post&fonte=ms&qtd=2` (post aceita `link`, `titulo`, `msg`, `capa`).
- `player.html` — Start URL do Fully Kiosk; redireciona para `tv.html?v=<timestamp>` para driblar o cache.
- `teste.html` — diagnóstico do navegador da TV.

## Rodar localmente
`npx http-server . -p 5173 -c-1` → http://localhost:5173 (o Supabase funciona de localhost).

## Regras
- Nunca pedir, gravar ou exibir a chave secreta/service_role do Supabase, senha do banco ou senhas de usuários; o usuário digita senhas ele mesmo.
- Repositório é **público**: nada de e-mails pessoais, senhas, certificados `.pfx` ou documentos de clientes.
- Commits em português, terminando com a linha `Co-Authored-By` indicada pelo ambiente. Publicar = `git push` na `main`, depois conferir `gh run list`.
