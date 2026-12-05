-- =====================================================================
-- CT Price TV — 004: disparo automático de imagens por ferramentas externas
-- Uma ferramenta (com um token secreto) envia uma imagem e escolhe o grupo ou a TV.
-- A imagem entra na Biblioteca e na Programação sozinha (tempo e validade padrão).
--
-- Fluxo (tudo pela chave PÚBLICA do site + o token da ferramenta):
--   1) rpc integracao_iniciar(token, formato)      -> devolve o caminho autorizado
--   2) upload do arquivo para storage/midias/<caminho> (só esse caminho é aceito)
--   3) rpc integracao_publicar(token, caminho, titulo, destino, ...) -> entra no ar
--
-- Rodar UMA vez no Supabase: SQL Editor > New query > colar > Run
-- (pode rodar de novo sem problema)
-- Depois, para gerar o token de uma ferramenta (mostrado UMA vez só):
--   select public.integracao_criar('ferramenta-marcelo');
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- Autorizações de envio (cada uma vale 30 min e serve para UM arquivo)
create table if not exists public.integracao_envios (
  caminho        text primary key,
  integracao_id  uuid not null references public.integracoes(id) on delete cascade,
  expira_em      timestamptz not null,
  usado          boolean not null default false,
  criado_em      timestamptz not null default now()
);
alter table public.integracao_envios enable row level security;   -- sem políticas: só as funções abaixo mexem

-- ---------- apoio ----------
create or replace function public.integracao_por_token(p_token text)
returns public.integracoes language sql stable security definer set search_path = public, extensions as $$
  select * from public.integracoes
   where ativo and token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
$$;
revoke all on function public.integracao_por_token(text) from public, anon, authenticated;

-- destino: 'todas' | 'grupo:NOME' | 'tv:NOME' | NOME (grupo, senão TV) | uuid de grupo/TV | vazio (= destino padrão da integração)
create or replace function public.integracao_resolver_destino(p_destino text, p_integ public.integracoes,
  out grupo_id uuid, out tv_id uuid, out descricao text)
language plpgsql stable security definer set search_path = public as $$
declare d text := nullif(btrim(coalesce(p_destino, '')), ''); nome text;
begin
  if d is null then
    grupo_id := p_integ.destino_grupo_id; tv_id := p_integ.destino_tv_id;
  elsif lower(d) in ('todas', 'todas as tvs', '*') then
    grupo_id := null; tv_id := null;
  elsif lower(d) like 'grupo:%' then
    nome := btrim(substr(d, 7));
    select g.id into grupo_id from public.grupos g where lower(g.nome) = lower(nome) or g.id::text = nome limit 1;
    if grupo_id is null then raise exception 'Grupo não encontrado: %', nome using errcode = 'P0002'; end if;
  elsif lower(d) like 'tv:%' then
    nome := btrim(substr(d, 4));
    select t.id into tv_id from public.tvs t where t.ativo and (lower(t.nome) = lower(nome) or t.id::text = nome) limit 1;
    if tv_id is null then raise exception 'TV não encontrada: %', nome using errcode = 'P0002'; end if;
  else
    select g.id into grupo_id from public.grupos g where lower(g.nome) = lower(d) or g.id::text = d limit 1;
    if grupo_id is null then
      select t.id into tv_id from public.tvs t where t.ativo and (lower(t.nome) = lower(d) or t.id::text = d) limit 1;
    end if;
    if grupo_id is null and tv_id is null then raise exception 'Destino não encontrado: % (use o nome de um grupo ou de uma TV, ou "todas")', d using errcode = 'P0002'; end if;
  end if;
  descricao := case
    when grupo_id is not null then 'grupo ' || (select nome from public.grupos where id = grupo_id)
    when tv_id is not null then 'TV ' || (select nome from public.tvs where id = tv_id)
    else 'todas as TVs' end;
end $$;
revoke all on function public.integracao_resolver_destino(text, public.integracoes) from public, anon, authenticated;

-- ---------- 0) criar token de uma ferramenta (admin ou SQL Editor) ----------
create or replace function public.integracao_criar(p_nome text, p_destino text default null)
returns text language plpgsql volatile security definer set search_path = public, extensions as $$
declare tok text; integ public.integracoes; dest record;
begin
  if not (public.meu_papel() = 'admin' or current_user in ('postgres', 'supabase_admin')) then
    raise exception 'Só administradores podem criar integrações' using errcode = '42501';
  end if;
  tok := 'ctp_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.integracoes (nome, token_hash)
  values (btrim(p_nome), encode(extensions.digest(tok, 'sha256'), 'hex'))
  on conflict (nome) do update set token_hash = excluded.token_hash, ativo = true   -- recriar = novo token (o antigo deixa de valer)
  returning * into integ;
  if p_destino is not null then
    select * into dest from public.integracao_resolver_destino(p_destino, integ);
    update public.integracoes set destino_grupo_id = dest.grupo_id, destino_tv_id = dest.tv_id where id = integ.id;
  end if;
  return tok;   -- guarde agora: só o hash fica no banco
end $$;
revoke all on function public.integracao_criar(text, text) from public, anon;
grant execute on function public.integracao_criar(text, text) to authenticated;

-- ---------- lista de destinos possíveis (para a ferramenta mostrar/validar) ----------
create or replace function public.integracao_destinos(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare integ public.integracoes;
begin
  integ := public.integracao_por_token(p_token);
  if integ.id is null then raise exception 'Token inválido' using errcode = '28000'; end if;
  return jsonb_build_object(
    'grupos', coalesce((select jsonb_agg(g.nome order by g.nome) from public.grupos g), '[]'::jsonb),
    'tvs',    coalesce((select jsonb_agg(t.nome order by t.nome) from public.tvs t where t.ativo), '[]'::jsonb));
end $$;

-- ---------- 1) pedir autorização para enviar UM arquivo ----------
create or replace function public.integracao_iniciar(p_token text, p_formato text default 'png')
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare integ public.integracoes; ext text := lower(btrim(coalesce(p_formato, 'png'))); cam text;
begin
  integ := public.integracao_por_token(p_token);
  if integ.id is null then raise exception 'Token inválido' using errcode = '28000'; end if;
  if ext = 'jpeg' then ext := 'jpg'; end if;
  if ext not in ('png', 'jpg', 'webp') then raise exception 'Formato não aceito: % (use png, jpg ou webp)', ext; end if;
  -- limite simples contra abuso: até 60 autorizações por hora por ferramenta
  if (select count(*) from public.integracao_envios where integracao_id = integ.id and criado_em > now() - interval '1 hour') >= 60 then
    raise exception 'Muitos envios na última hora; tente mais tarde';
  end if;
  delete from public.integracao_envios where expira_em < now() - interval '1 day';
  cam := 'integracoes/' || regexp_replace(lower(integ.nome), '[^a-z0-9_-]+', '-', 'g') || '/'
         || to_char(now() at time zone 'America/Campo_Grande', 'YYYY-MM') || '/' || gen_random_uuid() || '.' || ext;
  insert into public.integracao_envios (caminho, integracao_id, expira_em) values (cam, integ.id, now() + interval '30 minutes');
  return jsonb_build_object('caminho', cam, 'bucket', 'midias', 'expira_em', now() + interval '30 minutes');
end $$;

-- o upload sem login só é aceito no caminho autorizado, ainda válido e não usado
create or replace function public.integracao_envio_valido(p_caminho text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.integracao_envios e
                  where e.caminho = p_caminho and not e.usado and e.expira_em > now())
$$;
revoke all on function public.integracao_envio_valido(text) from public;
grant execute on function public.integracao_envio_valido(text) to anon, authenticated;

drop policy if exists midias_arq_integracao on storage.objects;
create policy midias_arq_integracao on storage.objects for insert to anon
  with check (bucket_id = 'midias' and public.integracao_envio_valido(name));

-- ---------- 2) publicar: entra na Biblioteca e na Programação ----------
create or replace function public.integracao_publicar(
  p_token text, p_caminho text, p_titulo text, p_destino text default null,
  p_duracao_seg int default null, p_validade_dias int default null, p_inicio_em timestamptz default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare integ public.integracoes; env public.integracao_envios; dest record; mid uuid; prog uuid;
begin
  integ := public.integracao_por_token(p_token);
  if integ.id is null then raise exception 'Token inválido' using errcode = '28000'; end if;
  select * into env from public.integracao_envios where caminho = p_caminho and integracao_id = integ.id for update;
  if env.caminho is null then raise exception 'Caminho não autorizado para esta ferramenta'; end if;
  if env.usado then raise exception 'Esta imagem já foi publicada'; end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'midias' and o.name = p_caminho) then
    raise exception 'Arquivo ainda não foi enviado para %', p_caminho;
  end if;
  if p_duracao_seg is not null and (p_duracao_seg < 3 or p_duracao_seg > 600) then raise exception 'Duração deve ficar entre 3 e 600 segundos'; end if;
  if p_validade_dias is not null and (p_validade_dias < 1 or p_validade_dias > 365) then raise exception 'Validade deve ficar entre 1 e 365 dias'; end if;
  select * into dest from public.integracao_resolver_destino(p_destino, integ);

  insert into public.midias (titulo, tipo, arquivo_path, conteudo, duracao_seg, origem, criar_exibicao, destino_grupo_id, destino_tv_id, criado_por)
  values (left(coalesce(nullif(btrim(p_titulo), ''), 'Imagem de ' || integ.nome), 120), 'imagem', p_caminho,
          jsonb_build_object('integracao', integ.nome), p_duracao_seg, 'integracao:' || integ.nome, true,
          dest.grupo_id, dest.tv_id, null)
  returning id into mid;

  select id into prog from public.programacao where midia_id = mid order by criado_em desc limit 1;
  if prog is not null and (p_validade_dias is not null or p_inicio_em is not null) then
    update public.programacao
       set inicio_em = coalesce(p_inicio_em, inicio_em),
           fim_em    = case when p_validade_dias is not null then coalesce(p_inicio_em, now()) + make_interval(days => p_validade_dias) else fim_em end
     where id = prog;
  end if;
  update public.integracao_envios set usado = true where caminho = p_caminho;
  update public.integracoes set ultimo_uso = now() where id = integ.id;
  return jsonb_build_object('ok', true, 'midia_id', mid, 'programacao_id', prog, 'destino', dest.descricao);
end $$;

revoke all on function public.integracao_destinos(text), public.integracao_iniciar(text, text),
  public.integracao_publicar(text, text, text, text, int, int, timestamptz) from public;
grant execute on function public.integracao_destinos(text), public.integracao_iniciar(text, text),
  public.integracao_publicar(text, text, text, text, int, int, timestamptz) to anon, authenticated;
