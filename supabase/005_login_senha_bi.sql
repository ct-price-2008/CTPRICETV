-- =====================================================================
-- CT Price TV — 005: login da Central pelo "Login e Senha" do BI CT Price
-- Rodar UMA vez no Supabase: SQL Editor > New query > colar > Run
--
-- Quem entra na Central é quem está cadastrado em
-- BI › Login e Senha › Mídia CT Price, com a mesma senha de lá.
-- Todos entram com o mesmo nível (admin). A aba Equipe deixa de existir.
--
-- Como funciona:
--  1. Uma tarefa automática copia a lista do Login e Senha (e-mail, nome,
--     salt e hash SHA-256 da senha — nunca a senha em si) para
--     public.acesso_login_senha, chamando public.login_senha_sync(token, lista).
--  2. Na tela de entrada, a Central chama public.login_senha_entrar(e-mail, senha).
--     A função confere a senha contra o hash do Login e Senha e, se bater,
--     cria/atualiza a conta no Supabase Auth com essa senha e papel admin.
--     Em seguida a Central faz o login normal (signInWithPassword).
--  3. Quem sai do Login e Senha perde o papel na próxima sincronização
--     (e a sessão aberta deixa de ler/gravar, porque as regras olham o papel).
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------- Lista vinda do Login e Senha ----------------------------
create table if not exists public.acesso_login_senha (
  email          text primary key,          -- sempre minúsculo
  nome           text,
  salt           text not null,
  hash           text not null,             -- sha256(salt || '|' || senha), hex
  atualizado_em  timestamptz not null default now()
);
alter table public.acesso_login_senha enable row level security;
-- sem policies: só as funções abaixo (security definer) leem/gravam
revoke all on public.acesso_login_senha from anon, authenticated;

-- ---------- Token da tarefa de sincronização -----------------------
create table if not exists public.login_senha_sync_token (
  id           int primary key default 1 check (id = 1),
  token_hash   text not null,
  ultimo_uso   timestamptz,
  ultimo_total int,
  criado_em    timestamptz not null default now()
);
alter table public.login_senha_sync_token enable row level security;
revoke all on public.login_senha_sync_token from anon, authenticated;

-- ---------- Tentativas de entrada (trava contra chute de senha) ----
create table if not exists public.login_senha_tentativas (
  email  text not null,
  em     timestamptz not null default now()
);
create index if not exists login_senha_tent_idx on public.login_senha_tentativas (email, em);
alter table public.login_senha_tentativas enable row level security;
revoke all on public.login_senha_tentativas from anon, authenticated;

-- Gera (ou troca) o token da sincronização. Rodar no SQL Editor:
--   select public.login_senha_sync_criar();
-- O valor aparece uma única vez; só o hash fica salvo.
create or replace function public.login_senha_sync_criar()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare t text := encode(gen_random_bytes(24), 'hex');
begin
  insert into public.login_senha_sync_token (id, token_hash) values (1, encode(digest(t, 'sha256'), 'hex'))
  on conflict (id) do update set token_hash = excluded.token_hash, criado_em = now(), ultimo_uso = null;
  return t;
end $$;
revoke all on function public.login_senha_sync_criar() from public, anon, authenticated;

-- Aplica a lista do Login e Senha (substitui a anterior).
-- p_usuarios: [{"email":"...","nome":"...","salt":"...","hash":"..."}, ...]
create or replace function public.aplicar_login_senha(p_usuarios jsonb)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if jsonb_typeof(p_usuarios) <> 'array' then raise exception 'lista inválida'; end if;

  create temp table _lista on commit drop as
  select distinct on (lower(trim(u->>'email')))
         lower(trim(u->>'email')) as email, nullif(trim(u->>'nome'), '') as nome,
         u->>'salt' as salt, lower(u->>'hash') as hash
  from jsonb_array_elements(p_usuarios) u
  where coalesce(trim(u->>'email'), '') <> '' and coalesce(u->>'salt', '') <> ''
    and coalesce(u->>'hash', '') ~ '^[0-9a-fA-F]{64}$';

  delete from public.acesso_login_senha a where not exists (select 1 from _lista l where l.email = a.email);
  insert into public.acesso_login_senha (email, nome, salt, hash, atualizado_em)
  select email, nome, salt, hash, now() from _lista
  on conflict (email) do update set nome = excluded.nome, salt = excluded.salt, hash = excluded.hash,
    atualizado_em = case when acesso_login_senha.hash is distinct from excluded.hash
                           or acesso_login_senha.salt is distinct from excluded.salt
                         then now() else acesso_login_senha.atualizado_em end;

  -- quem saiu do Login e Senha perde o acesso à Central (contas de TV ficam como estão)
  update public.perfis p set papel = null
  where p.papel in ('admin','editor')
    and not exists (select 1 from public.acesso_login_senha a where a.email = lower(p.email));
  -- quem está na lista e já tem conta fica admin (mesmo nível para todos)
  update public.perfis p set papel = 'admin', nome = coalesce(a.nome, p.nome)
  from public.acesso_login_senha a
  where a.email = lower(p.email) and p.papel is distinct from 'tv';

  select count(*) into n from public.acesso_login_senha;
  return n;
end $$;
revoke all on function public.aplicar_login_senha(jsonb) from public, anon, authenticated;

-- Porta de entrada da tarefa automática (chamada com a chave publicável + token)
create or replace function public.login_senha_sync(p_token text, p_usuarios jsonb)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not exists (select 1 from public.login_senha_sync_token
                 where token_hash = encode(digest(coalesce(p_token,''), 'sha256'), 'hex')) then
    raise exception 'token inválido';
  end if;
  n := public.aplicar_login_senha(p_usuarios);
  update public.login_senha_sync_token set ultimo_uso = now(), ultimo_total = n where id = 1;
  return n;
end $$;
revoke all on function public.login_senha_sync(text, jsonb) from public;
grant execute on function public.login_senha_sync(text, jsonb) to anon, authenticated;

-- Confere e-mail/senha contra o Login e Senha e prepara a conta do Supabase Auth.
-- Retorna 'ok', 'sem_acesso', 'senha' ou 'bloqueado'.
create or replace function public.login_senha_entrar(p_email text, p_senha text)
returns text language plpgsql security definer set search_path = public, extensions, auth as $$
declare
  e   text := lower(trim(coalesce(p_email, '')));
  a   public.acesso_login_senha;
  uid uuid;
begin
  delete from public.login_senha_tentativas where em < now() - interval '1 day';
  if (select count(*) from public.login_senha_tentativas where email = e and em > now() - interval '15 minutes') >= 8 then
    return 'bloqueado';
  end if;

  select * into a from public.acesso_login_senha where email = e;
  if not found then
    insert into public.login_senha_tentativas (email) values (e);
    return 'sem_acesso';
  end if;
  if encode(digest(a.salt || '|' || coalesce(p_senha, ''), 'sha256'), 'hex') <> a.hash then
    insert into public.login_senha_tentativas (email) values (e);
    return 'senha';
  end if;
  delete from public.login_senha_tentativas where email = e;

  select id into uid from auth.users where lower(email) = e limit 1;
  if uid is null then
    uid := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                            confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', e,
            crypt(p_senha, gen_salt('bf')), now(),
            '{"provider":"email","providers":["email"]}'::jsonb,
            jsonb_build_object('nome', coalesce(a.nome, split_part(e, '@', 1))), now(), now(),
            '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), uid, uid::text, 'email',
            jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true), now(), now(), now());
  else
    update auth.users set encrypted_password = crypt(p_senha, gen_salt('bf')),
                          email_confirmed_at = coalesce(email_confirmed_at, now()),
                          banned_until = null, updated_at = now()
    where id = uid;
  end if;

  insert into public.perfis (id, email, nome, papel)
  values (uid, e, coalesce(a.nome, split_part(e, '@', 1)), 'admin')
  on conflict (id) do update set papel = 'admin', email = excluded.email,
    nome = coalesce(a.nome, public.perfis.nome);
  return 'ok';
end $$;
revoke all on function public.login_senha_entrar(text, text) from public;
grant execute on function public.login_senha_entrar(text, text) to anon, authenticated;
