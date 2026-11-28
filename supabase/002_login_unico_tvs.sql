-- =====================================================================
-- CT Price TV — 002: um login só para todas as TVs
-- Cada aparelho escolhe "qual TV ele é" dentro do player.
-- Rodar UMA vez no Supabase: Editor SQL > Nova consulta > colar > Executar
-- =====================================================================

-- O login de TV passa a enxergar todas as TVs, grupos e a programação;
-- o player filtra o que vale para a TV escolhida no aparelho.
drop policy if exists grupos_ler on public.grupos;
create policy grupos_ler on public.grupos for select to authenticated
  using (public.meu_papel() in ('admin','editor','tv'));

drop policy if exists tvs_ler on public.tvs;
create policy tvs_ler on public.tvs for select to authenticated
  using (public.meu_papel() in ('admin','editor','tv'));

drop policy if exists tvg_ler on public.tv_grupos;
create policy tvg_ler on public.tv_grupos for select to authenticated
  using (public.meu_papel() in ('admin','editor','tv'));

drop policy if exists prog_tv on public.programacao;
create policy prog_tv on public.programacao for select to authenticated
  using (public.meu_papel() = 'tv' and ativo);

drop policy if exists midias_tv on public.midias;
create policy midias_tv on public.midias for select to authenticated
  using (public.meu_papel() = 'tv');

-- Sinal de vida agora informa qual TV está falando
drop function if exists public.tv_ping(jsonb);
create or replace function public.tv_ping(p_tv_id uuid, p_info jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.meu_papel() not in ('tv','admin','editor') then return; end if;
  update public.tvs set visto_em = now(), info = coalesce(p_info, info) where id = p_tv_id;
end $$;
revoke execute on function public.tv_ping(uuid, jsonb) from anon;
grant execute on function public.tv_ping(uuid, jsonb) to authenticated;
