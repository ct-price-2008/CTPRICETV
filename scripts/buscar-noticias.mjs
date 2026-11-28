// Busca as manchetes do g1 (RSS) e grava noticias.json para o player das TVs.
// Roda no GitHub Actions a cada 30 minutos (ver .github/workflows/publicar.yml).
// Só guardamos título, link e data: na TV aparece a manchete com a fonte.
import { writeFile, readFile } from 'node:fs/promises';

const FONTES = {
  geral:    { nome: 'g1',                    url: 'https://g1.globo.com/rss/g1/' },
  ms:       { nome: 'g1 Mato Grosso do Sul', url: 'https://g1.globo.com/rss/g1/ms/mato-grosso-do-sul/' },
  economia: { nome: 'g1 Economia',           url: 'https://g1.globo.com/rss/g1/economia/' },
  esportes: { nome: 'ge',                    url: 'https://ge.globo.com/rss/ge/' }
};
const MAX = 20;
const saida = process.argv[2] || 'noticias.json';

const ent = s => s
  .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
  .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n)).replace(/&amp;/g, '&')
  .replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
const tag = (xml, t) => { const m = xml.match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)</${t}>`)); return m ? ent(m[1]) : ''; };

async function buscar(chave, f) {
  const r = await fetch(f.url, { headers: { 'User-Agent': 'Mozilla/5.0 (painel interno de TV)' } });
  if (!r.ok) throw new Error(`${chave}: HTTP ${r.status}`);
  const xml = await r.text();
  const itens = [...xml.matchAll(/<item>([\s\S]*?)<\/item>/g)].map(m => ({
    titulo: tag(m[1], 'title'),
    link: tag(m[1], 'link'),
    // foto da matéria (quando o feed traz), só https
    imagem: (() => {
      const u = (m[1].match(/<media:content[^>]*url="([^"]+)"/) || m[1].match(/<img[^>]*src=["']([^"']+)["']/) || [])[1];
      return u && u.startsWith('https://') ? u.replace(/&amp;/g, '&') : null;
    })(),
    data: (() => { const d = new Date(tag(m[1], 'pubDate')); return isNaN(d) ? null : d.toISOString(); })()
  })).filter(i => i.titulo).slice(0, MAX);
  if (!itens.length) throw new Error(`${chave}: feed vazio`);
  return { nome: f.nome, itens };
}

let anterior = {};
try { anterior = JSON.parse(await readFile(saida, 'utf8')); } catch {}

const out = { atualizado_em: new Date().toISOString(), fontes: {} };
for (const [k, f] of Object.entries(FONTES)) {
  try { out.fontes[k] = await buscar(k, f); console.log(`${k}: ${out.fontes[k].itens.length} manchetes`); }
  catch (e) { console.error('falhou', e.message); if (anterior.fontes?.[k]) out.fontes[k] = anterior.fontes[k]; }
}
out.fontes.brasil = out.fontes.geral; // nome antigo, para widgets já criados
await writeFile(saida, JSON.stringify(out, null, 1));
