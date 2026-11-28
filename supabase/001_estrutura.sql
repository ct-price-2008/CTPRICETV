-- =====================================================================
-- CT Price TV — estrutura do banco (Supabase)
-- Rodar UMA vez no Supabase: SQL Editor > New query > colar > Run
-- =====================================================================

-- ---------- Perfis (quem é quem) ------------------------------------
-- papel: admin  = gerencia tudo (TVs, grupos, usuários)
--        editor = sobe conteúdo e agenda
--        tv     = conta de uma TV, só lê a própria programação
--        null   = sem acesso (padrão para qualquer conta nova)
create table if not exists public.perfis (
  id         uuid primary key references auth.users(id) on delete cascade,
  email      text,
  nome       text,
  papel      text check (papel in ('admin','editor','tv')),
  criado_em  timestamptz not null default now()
);

create or replace function public.criar_perfil()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.perfis (id, email, nome)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome', split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists trg_criar_perfil on auth.users;
create trigger trg_criar_perfil after insert on auth.users
  for each row execute function public.criar_perfil();

-- Perfis de usuários que já existiam antes deste script
insert into public.perfis (id, email, nome)
select id, email, split_part(email,'@',1) from auth.users
on conflict (id) do nothing;

-- ---------- Grupos e TVs --------------------------------------------
create table if not exists public.grupos (
  id         uuid primary key default gen_random_uuid(),
  nome       text not null unique,
  criado_em  timestamptz not null default now()
);

create table if not exists public.tvs (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null unique,          -- ex.: RECEPCAO-01
  local       text,
  usuario_id  uuid unique references auth.users(id) on delete set null,  -- login da TV
  ativo       boolean not null default true,
  visto_em    timestamptz,                    -- último sinal de vida da TV
  info        jsonb,                          -- resolução, versão do player etc.
  criado_em   timestamptz not null default now()
);

create table if not exists public.tv_grupos (
  tv_id     uuid not null references public.tvs(id) on delete cascade,
  grupo_id  uuid not null references public.grupos(id) on delete cascade,
  primary key (tv_id, grupo_id)
);

-- ---------- Configurações gerais (linha única) ----------------------
create table if not exists public.config (
  id                  int primary key default 1 check (id = 1),
  duracao_padrao_seg  int  not null default 10,   -- tempo de tela padrão de uma imagem
  validade_dias       int  not null default 7,    -- validade padrão de uma exibição
  clima_cidade        text not null default 'Campo Grande/MS',
  clima_lat           numeric not null default -20.4697,
  clima_lon           numeric not null default -54.6201,
  atualizado_em       timestamptz not null default now()
);
insert into public.config (id) values (1) on conflict (id) do nothing;

-- ---------- Mídias (o conteúdo em si) -------------------------------
create table if not exists public.midias (
  id                uuid primary key default gen_random_uuid(),
  titulo            text not null,
  tipo              text not null check (tipo in ('imagem','video','aviso','clima','noticias','relogio','pagina')),
  arquivo_path      text,          -- caminho no storage (imagem/vídeo)
  conteudo          jsonb,         -- texto de aviso, opções do widget etc.
  duracao_seg       int,           -- null = padrão (imagem) ou duração do próprio vídeo
  origem            text not null default 'manual',   -- 'manual' ou 'integracao:<nome>'
  -- "automático": ao cadastrar a mídia já cria a exibição com os padrões
  criar_exibicao    boolean not null default true,
  destino_grupo_id  uuid references public.grupos(id) on delete set null,
  destino_tv_id     uuid references public.tvs(id) on delete set null,
  criado_por        uuid default auth.uid() references public.perfis(id) on delete set null,
  criado_em         timestamptz not null default now()
);

-- ---------- Programação (o que passa, onde e quando) ----------------
-- Sem grupo e sem TV = passa em TODAS as TVs.
create table if not exists public.programacao (
  id             uuid primary key default gen_random_uuid(),
  midia_id       uuid not null references public.midias(id) on delete cascade,
  grupo_id       uuid references public.grupos(id) on delete cascade,
  tv_id          uuid references public.tvs(id) on delete cascade,
  ordem          int not null default 0,
  duracao_seg    int,                                   -- sobrescreve a duração da mídia
  dias_semana    smallint[] not null default '{0,1,2,3,4,5,6}',  -- 0 = domingo
  hora_inicio    time,
  hora_fim       time,
  inicio_em      timestamptz not null default now(),
  fim_em         timestamptz,                           -- validade
  prioridade     smallint not null default 0,           -- 1 = urgente (fura a fila)
  ativo          boolean not null default true,
  criado_por     uuid default auth.uid() references public.perfis(id) on delete set null,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now(),
  constraint um_alvo check (grupo_id is null or tv_id is null)
);
create index if not exists idx_prog_midia on public.programacao(midia_id);
create index if not exists idx_prog_grupo on public.programacao(grupo_id);
create index if not exists idx_prog_tv    on public.programacao(tv_id);

create or replace function public.tocar_atualizado_em()
returns trigger language plpgsql as $$
begin new.atualizado_em := now(); return new; end $$;

drop trigger if exists trg_prog_atualizado on public.programacao;
create trigger trg_prog_atualizado before update on public.programacao
  for each row execute function public.tocar_atualizado_em();

-- Exibição automática com tempo e validade padrão
create or replace function public.criar_exibicao_padrao()
returns trigger language plpgsql security definer set search_path = public as $$
declare c public.config;
begin
  if not new.criar_exibicao then return new; end if;
  select * into c from public.config where id = 1;
  insert into public.programacao (midia_id, grupo_id, tv_id, duracao_seg, fim_em, criado_por)
  values (
    new.id, new.destino_grupo_id, new.destino_tv_id,
    case when new.tipo = 'video' then new.duracao_seg else coalesce(new.duracao_seg, c.duracao_padrao_seg) end,
    now() + make_interval(days => c.validade_dias),
    new.criado_por
  );
  return new;
end $$;

drop trigger if exists trg_exibicao_padrao on public.midias;
create trigger trg_exibicao_padrao after insert on public.midias
  for each row execute function public.criar_exibicao_padrao();

-- ---------- Integrações (ferramentas que postam sozinhas) -----------
create table if not exists public.integracoes (
  id          uuid primary key default gen_random_uuid(),
  nome        text not null unique,      -- ex.: painel-resultados, agenda-salas
  token_hash  text not null,             -- só o hash; o token fica com a ferramenta
  ativo       boolean not null default true,
  destino_grupo_id uuid references public.grupos(id) on delete set null,
  destino_tv_id    uuid references public.tvs(id) on delete set null,
  ultimo_uso  timestamptz,
  criado_em   timestamptz not null default now()
);

-- ---------- Funções de apoio às regras de acesso --------------------
create or replace function public.meu_papel()
returns text language sql stable security definer set search_path = public as $$
  select papel from public.perfis where id = auth.uid()
$$;

create or replace function public.minha_tv_id()
returns uuid language sql stable security definer set search_path = public as $$
  select id from public.tvs where usuario_id = auth.uid() and ativo
$$;

create or replace function public.meus_grupos()
returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(grupo_id), '{}') from public.tv_grupos where tv_id = public.minha_tv_id()
$$;

-- A TV avisa que está viva (sem poder mexer em mais nada da tabela)
create or replace function public.tv_ping(p_info jsonb default null)
returns void language sql security definer set search_path = public as $$
  update public.tvs set visto_em = now(), info = coalesce(p_info, info)
  where usuario_id = auth.uid()
$$;

-- ---------- Regras de acesso (RLS) ----------------------------------
alter table public.perfis      enable row level security;
alter table public.grupos      enable row level security;
alter table public.tvs         enable row level security;
alter table public.tv_grupos   enable row level security;
alter table public.config      enable row level security;
alter table public.midias      enable row level security;
alter table public.programacao enable row level security;
alter table public.integracoes enable row level security;

-- perfis
drop policy if exists perfis_ler on public.perfis;
create policy perfis_ler on public.perfis for select to authenticated
  using (id = auth.uid() or public.meu_papel() in ('admin','editor'));
drop policy if exists perfis_admin on public.perfis;
create policy perfis_admin on public.perfis for update to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- grupos
drop policy if exists grupos_ler on public.grupos;
create policy grupos_ler on public.grupos for select to authenticated
  using (public.meu_papel() in ('admin','editor') or id = any(public.meus_grupos()));
drop policy if exists grupos_admin on public.grupos;
create policy grupos_admin on public.grupos for all to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- tvs
drop policy if exists tvs_ler on public.tvs;
create policy tvs_ler on public.tvs for select to authenticated
  using (public.meu_papel() in ('admin','editor') or usuario_id = auth.uid());
drop policy if exists tvs_admin on public.tvs;
create policy tvs_admin on public.tvs for all to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- tv_grupos
drop policy if exists tvg_ler on public.tv_grupos;
create policy tvg_ler on public.tv_grupos for select to authenticated
  using (public.meu_papel() in ('admin','editor') or tv_id = public.minha_tv_id());
drop policy if exists tvg_admin on public.tv_grupos;
create policy tvg_admin on public.tv_grupos for all to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- config
drop policy if exists config_ler on public.config;
create policy config_ler on public.config for select to authenticated
  using (public.meu_papel() is not null);
drop policy if exists config_admin on public.config;
create policy config_admin on public.config for update to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- programacao: equipe vê/edita tudo; TV vê só o que é dela
drop policy if exists prog_equipe on public.programacao;
create policy prog_equipe on public.programacao for all to authenticated
  using (public.meu_papel() in ('admin','editor')) with check (public.meu_papel() in ('admin','editor'));
drop policy if exists prog_tv on public.programacao;
create policy prog_tv on public.programacao for select to authenticated
  using (
    public.meu_papel() = 'tv' and ativo and (
      (grupo_id is null and tv_id is null)
      or tv_id = public.minha_tv_id()
      or grupo_id = any(public.meus_grupos())
    )
  );

-- midias: equipe vê/edita tudo; TV vê só as mídias da sua programação
drop policy if exists midias_equipe on public.midias;
create policy midias_equipe on public.midias for all to authenticated
  using (public.meu_papel() in ('admin','editor')) with check (public.meu_papel() in ('admin','editor'));
drop policy if exists midias_tv on public.midias;
create policy midias_tv on public.midias for select to authenticated
  using (public.meu_papel() = 'tv' and exists (select 1 from public.programacao p where p.midia_id = midias.id));

-- integracoes: só admin
drop policy if exists integ_admin on public.integracoes;
create policy integ_admin on public.integracoes for all to authenticated
  using (public.meu_papel() = 'admin') with check (public.meu_papel() = 'admin');

-- ---------- Permissões da API ---------------------------------------
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on function public.meu_papel(), public.minha_tv_id(), public.meus_grupos(), public.tv_ping(jsonb) to authenticated;
revoke execute on function public.tv_ping(jsonb) from anon;

-- ---------- Arquivos (imagens e vídeos) -----------------------------
-- Bucket privado: só a equipe e as TVs logadas conseguem ler.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('midias', 'midias', false, 52428800,
        array['image/png','image/jpeg','image/gif','image/webp','video/mp4','video/webm'])
on conflict (id) do nothing;

drop policy if exists midias_arq_ler on storage.objects;
create policy midias_arq_ler on storage.objects for select to authenticated
  using (bucket_id = 'midias' and public.meu_papel() is not null);
drop policy if exists midias_arq_enviar on storage.objects;
create policy midias_arq_enviar on storage.objects for insert to authenticated
  with check (bucket_id = 'midias' and public.meu_papel() in ('admin','editor'));
drop policy if exists midias_arq_alterar on storage.objects;
create policy midias_arq_alterar on storage.objects for update to authenticated
  using (bucket_id = 'midias' and public.meu_papel() in ('admin','editor'));
drop policy if exists midias_arq_apagar on storage.objects;
create policy midias_arq_apagar on storage.objects for delete to authenticated
  using (bucket_id = 'midias' and public.meu_papel() in ('admin','editor'));

-- ---------- Tempo real (TV atualiza sozinha) ------------------------
do $$
begin
  begin alter publication supabase_realtime add table public.programacao; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.midias;      exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.config;      exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.tv_grupos;   exception when duplicate_object then null; end;
end $$;

-- ---------- Dados iniciais ------------------------------------------
insert into public.grupos (nome) values ('Recepção') on conflict (nome) do nothing;
