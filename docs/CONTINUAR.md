# CT Price TV — guia para continuar o projeto

Este é o backup do projeto: o que foi feito, onde está cada coisa e como continuar em outro computador.
**Todo o código está neste repositório.** Senhas e chaves secretas **não** ficam aqui (o repositório é público).

Última atualização: 30/11/2026 · player-1.7

---

## 1. Links

| O quê | Endereço |
|---|---|
| Site (página inicial) | https://dp4-hue.github.io/ctprice-tv/ |
| **Central** (equipe sobe conteúdo) | https://dp4-hue.github.io/ctprice-tv/central.html |
| **Player** (endereço para a TV) | https://dp4-hue.github.io/ctprice-tv/player.html |
| Página de teste da TV | https://dp4-hue.github.io/ctprice-tv/teste.html |
| Demonstração sem login | https://dp4-hue.github.io/ctprice-tv/tv.html?demo=clima (ou `noticias`, `relogio`, `aviso`) |
| Repositório (código) | https://github.com/dp4-hue/ctprice-tv |
| Publicações (GitHub Actions) | https://github.com/dp4-hue/ctprice-tv/actions |
| Painel do Supabase | https://supabase.com/dashboard/project/rrckjppinswghlwvavvj |
| Supabase · SQL | https://supabase.com/dashboard/project/rrckjppinswghlwvavvj/sql |
| Supabase · Usuários (login) | https://supabase.com/dashboard/project/rrckjppinswghlwvavvj/auth/users |
| Supabase · Arquivos | https://supabase.com/dashboard/project/rrckjppinswghlwvavvj/storage/buckets |

## 2. Contas e acessos

| Conta | Para quê | Onde fica a senha |
|---|---|---|
| GitHub **dp4-hue** | Dono do repositório e da publicação do site | com você |
| Supabase (projeto `rrckjppinswghlwvavvj`, região América) | Banco de dados, arquivos, logins | com você |
| Usuário **admin** da central | Você entra na central com ele | com você (Supabase › Authentication) |
| ~~Usuário **TV** (papel `tv`)~~ | Não é mais usado: desde o player-1.14 as TVs funcionam sem login | pode apagar em Authentication › Users |

- A **chave publicável** do Supabase (`sb_publishable_…`) está em `js/config.js`. Ela é pública de propósito; quem protege os dados são as regras de acesso (RLS) do banco.
- A **chave secreta / service_role** e a **senha do banco** nunca vão para o código nem para o chat.
- Criar usuário novo: Supabase › Authentication › Users › *Add user* (marque *Auto Confirm*). Depois, na central, aba **Equipe**, escolha o papel (admin ou editor). Para TV, o papel é `tv` (ajuste no SQL: `update perfis set papel='tv' where email='…';`).

## 3. Como continuar no computador do trabalho

1. Instale as ferramentas (PowerShell):
   ```powershell
   winget install --id Git.Git -e
   winget install --id GitHub.cli -e
   winget install --id OpenJS.NodeJS.LTS -e
   winget install --id Gyan.FFmpeg -e
   ```
   (FFmpeg só é necessário para gerar vídeos de teste.)
2. Feche e abra o terminal, entre no GitHub com a conta **dp4-hue**:
   ```powershell
   gh auth login
   ```
3. Baixe o projeto:
   ```powershell
   gh repo clone dp4-hue/ctprice-tv C:\ctprice-tv
   ```
4. Abra o Claude Code na pasta `C:\ctprice-tv`. Ele lê o arquivo `CLAUDE.md` e já sabe tudo do projeto.
   Instale também a skill **padrao-ferramentas-ct-price** (layout da CT Price).
5. Para ver as páginas no computador: `npx http-server C:\ctprice-tv -p 5173 -c-1` e abra http://localhost:5173.
6. Configure o Git com a sua identidade antes do primeiro commit:
   ```powershell
   git config --global user.name "dp4-hue"
   git config --global user.email "356327152+dp4-hue@users.noreply.github.com"
   ```

**Publicar mudança = enviar para a branch `main`** (`git push`). O GitHub Actions publica o site em 1–2 minutos e as TVs se atualizam sozinhas em até 5 minutos.

## 4. Como o sistema funciona

```
 Central (navegador)  ──►  Supabase (banco + arquivos + login + tempo real)  ◄──  Player nas TVs
                                                                                    ▲
 GitHub Actions a cada 30 min ── notícias do g1 ──► noticias.json no site ──────────┘
 Open-Meteo (clima) ─────────────────────────────────────────────────────────────────┘
```

- **Hospedagem:** GitHub Pages (`.github/workflows/publicar.yml`). O mesmo fluxo grava `versao.json` e busca as notícias a cada 30 minutos.
- **Banco:** os scripts `supabase/001_estrutura.sql`, `002_login_unico_tvs.sql` e `003_tvs_sem_login.sql` **já foram rodados**. Mudanças novas no banco: criar `004_….sql` e rodar no SQL Editor do Supabase.
- **Exibição automática:** ao subir uma mídia, o banco cria sozinho uma exibição com o tempo padrão (10 s; vídeo usa a própria duração) e validade padrão (7 dias). Isso vale também para integrações futuras.
- **Programação nova:** chega à TV em segundos (tempo real); se falhar, a TV confere a cada 2 minutos.
- **Sem internet:** a TV continua com o último conteúdo (cache no aparelho).
- **Atualização do player:** a TV compara a versão a cada 5 minutos e recarrega sozinha.
- **Notícias:** temas Geral, MS, Economia e Esportes (g1/ge), 1 a 3 cartões com foto por tela.
- **Clima e relógio:** Campo Grande/MS, fuso `America/Campo_Grande`.

## 5. A TV (TCL Google TV 50", app Fully Kiosk Browser)

- **Start URL:** `https://dp4-hue.github.io/ctprice-tv/player.html`
- Ligados: *Autoplay Videos*, *Launch on Boot*, *Keep Screen On*, *Use Wide Viewport*, *Load Overview Mode*. Barras de ferramentas desligadas. *Cache Mode*: Default.
- A TV desenha 960×539 em 2x = **1920×1078 reais**. Imagens ideais: **1920×1080**.
- **Link de acesso de cada TV:** na central, aba TVs e grupos, coluna *Link de acesso* (botão Copiar). Use esse link como Start URL e a TV já abre como ela mesma, sem escolher pelo controle.
- Escolher qual TV é: apertar **OK 5 vezes** no controle (ou abrir `tv.html?trocar`). Sair da conta: `tv.html?sair`.
- A versão do player aparece no canto inferior direito ao abrir e na central (aba TVs e grupos, coluna Tela).
- Testado e funcionando: imagens, vídeos com som, clima, relógio, notícias, programação em tempo real.

## 6. Arquivos de exemplo

As imagens e vídeos de teste ficaram no computador de casa (`C:\Thiago\imagens-exemplo-tv`). Os scripts que os geram estão em `ferramentas/` (Windows + PowerShell; ajuste os caminhos no topo de cada script).

## 7. Próximos passos (ainda não feitos)

1. **Agenda das salas de reunião** na TV (a ferramenta de salas já existe; documentação dela está no computador de casa, pasta Downloads: `CT-Price_Agenda-Salas-Reuniao_Documentacao-Processo-e-Site.md` e `agenda-salas-ctprice-pacote.zip`).
2. **Painéis e ferramentas internas enviando imagens** (PNG/JPEG) direto para as TVs, usando a tabela `integracoes` (já criada no banco, falta a função de recebimento).
3. **Agenda do gestor** (provavelmente Google Agenda).
4. **Logins da equipe** (3–4 pessoas, papel editor).
5. Mais TVs (licença Fully Plus, se precisar de controle remoto do aparelho).
6. Opcional: trocar `node-version: 20` para `24` no workflow (só aviso de descontinuação).
