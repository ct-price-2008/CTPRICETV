-- =====================================================================
-- CT Price TV — 003: TVs sem login (player-1.14)
-- As TVs deixam de usar e-mail e senha (a sessão vencia de madrugada e a TV
-- caía na tela de login). Sem login, o banco libera SÓ LEITURA do que está
-- em exibição. A central continua com login.
-- Rodar UMA vez no Supabase: SQL Editor > New query > colar > Run
-- (pode rodar de novo sem problema)
-- =====================================================================

-- TVs ativas: só id, nome e local (nada de usuário, info ou "visto em")
grant select (id, nome, local, ativo) on public.tvs to anon;
drop policy if exists tvs_anon on public.tvs;
create policy tvs_anon on public.tvs for select to anon using (ativo);

-- Grupos de cada TV
grant select on public.tv_grupos to anon;
drop policy if exists tvg_anon on public.tv_grupos;
create policy tvg_anon on public.tv_grupos for select to anon using (true);

-- Configurações gerais (tempo padrão, cidade do clima)
grant select on public.config to anon;
drop policy if exists config_anon on public.config;
create policy config_anon on public.config for select to anon using (true);

-- Programação ativa
grant select on public.programacao to anon;
drop policy if exists prog_anon on public.programacao;
create policy prog_anon on public.programacao for select to anon using (ativo);

-- Mídias usadas na programação ativa
grant select on public.midias to anon;
drop policy if exists midias_anon on public.midias;
create policy midias_anon on public.midias for select to anon
  using (exists (select 1 from public.programacao p where p.midia_id = midias.id and p.ativo));

-- Arquivos (imagens e vídeos) só das mídias em exibição
create or replace function public.arquivo_em_exibicao(p_path text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.midias m join public.programacao p on p.midia_id = m.id
    where m.arquivo_path = p_path and p.ativo
  )
$$;
revoke all on function public.arquivo_em_exibicao(text) from public;
grant execute on function public.arquivo_em_exibicao(text) to anon, authenticated;

drop policy if exists midias_arq_anon on storage.objects;
create policy midias_arq_anon on storage.objects for select to anon
  using (bucket_id = 'midias' and public.arquivo_em_exibicao(name));

-- Sinal de vida da TV sem login: só atualiza "visto em" e as informações técnicas
-- (info limitada a 4 KB para ninguém conseguir encher o banco por aqui)
create or replace function public.tv_ping(p_tv_id uuid, p_info jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.tvs
     set visto_em = now(),
         info = case when p_info is not null and pg_column_size(p_info) <= 4096 then p_info else info end
   where id = p_tv_id and ativo;
end $$;
revoke all on function public.tv_ping(uuid, jsonb) from public;
grant execute on function public.tv_ping(uuid, jsonb) to anon, authenticated;

-- O antigo usuário das TVs (papel 'tv') não é mais necessário.
-- Ele pode ser apagado em Authentication > Users quando todas as TVs estiverem no player-1.14.
