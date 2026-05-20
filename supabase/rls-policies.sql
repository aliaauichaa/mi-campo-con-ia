-- ═══════════════════════════════════════════════════════════════════════════
--  MI CAMPO CON IA — Políticas de seguridad RLS
--  Cada usuario solo ve SUS propios datos.
--  admin@example.com (admin) ve todos los datos.
--
--  CÓMO USAR:
--   1. Entra en https://app.supabase.com → tu proyecto → SQL Editor → New query
--   2. Pega TODO este archivo
--   3. Pulsa "Run" (o Ctrl+Enter)
--   4. Espera a que termine (10–30 segundos)
--   5. Al final verás un resumen con las políticas aplicadas
--
--  ES IDEMPOTENTE: puedes ejecutarlo varias veces sin problema.
-- ═══════════════════════════════════════════════════════════════════════════


-- ─── 0) LIMPIEZA: borrar funciones antiguas si quedan colgadas ──────────────
do $$
declare r record;
begin
  for r in
    select n.nspname as schema, p.proname as name,
           pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('is_admin','list_users','list_users_v2','admin_stats',
                        'get_user_info','get_users_info','search_users','get_finca_publica')
  loop
    execute format('drop function if exists %I.%I(%s) cascade', r.schema, r.name, r.args);
  end loop;
end $$;

drop view if exists public.admin_users cascade;


-- ─── 1) FUNCIÓN HELPER: ¿es el usuario actual admin? ───────────────────────
create function public.is_admin() returns boolean
language sql security definer stable
set search_path = public, auth
as $$
  select coalesce(
    (select email from auth.users where id = auth.uid()) = 'admin@example.com',
    false
  );
$$;

revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;


-- ─── 2) RLS BASE en TODAS las tablas con user_id ────────────────────────────
-- Aplica DOS políticas a cada tabla:
--   a) users_own_X    → cada usuario gestiona SUS datos (auth.uid() = user_id)
--   b) admin_all_X    → el admin gestiona TODOS los datos
do $$
declare t text;
begin
  foreach t in array array[
    'fincas','gastos','ventas','jornadas','jornaleros',
    'riegos','productos_finca','campanas','mc_stock',
    'grupos_chat','mc_sessions'
  ]
  loop
    if exists (select 1 from information_schema.tables where table_schema='public' and table_name=t) then
      -- Activar RLS
      execute format('alter table public.%I enable row level security', t);
      execute format('alter table public.%I force row level security', t);

      -- Política de usuario: solo SUS filas
      execute format('drop policy if exists "users_own_%I" on public.%I', t, t);
      execute format(
        'create policy "users_own_%I" on public.%I '
        'for all to authenticated '
        'using (auth.uid() = user_id) '
        'with check (auth.uid() = user_id)',
        t, t
      );

      -- Política de admin: TODAS las filas
      execute format('drop policy if exists "admin_all_%I" on public.%I', t, t);
      execute format(
        'create policy "admin_all_%I" on public.%I '
        'for all to authenticated '
        'using (public.is_admin()) '
        'with check (public.is_admin())',
        t, t
      );
    end if;
  end loop;
end $$;


-- ─── 3) TABLA mensajes — RLS especial (de_user / para_user / grupo_id) ─────
do $$
begin
  if exists (select 1 from information_schema.tables where table_schema='public' and table_name='mensajes') then
    execute 'alter table public.mensajes enable row level security';
    execute 'alter table public.mensajes force row level security';

    -- Enviar: solo si eres el emisor
    execute 'drop policy if exists "send_own_messages" on public.mensajes';
    execute 'create policy "send_own_messages" on public.mensajes
             for insert to authenticated
             with check (auth.uid() = de_user)';

    -- Leer: si eres emisor, receptor o el mensaje es de grupo
    execute 'drop policy if exists "read_my_messages" on public.mensajes';
    execute 'create policy "read_my_messages" on public.mensajes
             for select to authenticated
             using (
               auth.uid() = de_user
               or auth.uid() = para_user
               or grupo_id is not null
             )';

    -- Borrar: solo tus mensajes
    execute 'drop policy if exists "delete_own_messages" on public.mensajes';
    execute 'create policy "delete_own_messages" on public.mensajes
             for delete to authenticated
             using (auth.uid() = de_user)';

    -- Admin: todo
    execute 'drop policy if exists "admin_all_messages" on public.mensajes';
    execute 'create policy "admin_all_messages" on public.mensajes
             for all to authenticated
             using (public.is_admin())
             with check (public.is_admin())';
  end if;
end $$;


-- ─── 4) TABLA mc_fichajes — RLS por finca (sin user_id directo) ────────────
-- Cualquiera puede insertar un fichaje (escaneando el QR del campo).
-- El dueño de la finca lee/borra fichajes de SUS fincas.
do $$
begin
  if exists (select 1 from information_schema.tables where table_schema='public' and table_name='mc_fichajes') then
    execute 'alter table public.mc_fichajes enable row level security';
    execute 'alter table public.mc_fichajes force row level security';

    -- Insertar fichaje: anon o auth pueden (entran por QR sin login)
    execute 'drop policy if exists "anyone_insert_fichaje" on public.mc_fichajes';
    execute 'create policy "anyone_insert_fichaje" on public.mc_fichajes
             for insert to anon, authenticated
             with check (true)';

    -- Leer fichajes: solo el dueño de la finca o admin
    execute 'drop policy if exists "owner_read_fichajes" on public.mc_fichajes';
    execute 'create policy "owner_read_fichajes" on public.mc_fichajes
             for select to authenticated
             using (
               public.is_admin()
               or exists (
                 select 1 from public.fincas f
                 where f.id = finca_id and f.user_id = auth.uid()
               )
             )';

    -- Borrar fichajes: solo el dueño de la finca o admin
    execute 'drop policy if exists "owner_delete_fichajes" on public.mc_fichajes';
    execute 'create policy "owner_delete_fichajes" on public.mc_fichajes
             for delete to authenticated
             using (
               public.is_admin()
               or exists (
                 select 1 from public.fincas f
                 where f.id = finca_id and f.user_id = auth.uid()
               )
             )';
  end if;
end $$;


-- ─── 5) FUNCIONES PÚBLICAS para mensajería y admin ─────────────────────────

-- Buscar usuarios por email/nombre (cualquier usuario autenticado)
create function public.search_users(q text)
returns table(id uuid, email text, name text)
language sql security definer stable
set search_path = public, auth
as $$
  select u.id,
         u.email::text,
         coalesce(u.raw_user_meta_data->>'name', split_part(u.email,'@',1))::text as name
  from auth.users u
  where auth.uid() is not null
    and u.id != auth.uid()
    and u.email is not null
    and (
      q is null or q = '' or
      u.email ilike '%'||q||'%' or
      coalesce(u.raw_user_meta_data->>'name','') ilike '%'||q||'%'
    )
  order by u.email
  limit 30;
$$;
grant execute on function public.search_users(text) to authenticated;

-- Info de UN usuario por id
create function public.get_user_info(p_user_id uuid)
returns table(id uuid, email text, name text)
language sql security definer stable
set search_path = public, auth
as $$
  select u.id,
         u.email::text,
         coalesce(u.raw_user_meta_data->>'name', split_part(u.email,'@',1))::text as name
  from auth.users u
  where auth.uid() is not null and u.id = p_user_id;
$$;
grant execute on function public.get_user_info(uuid) to authenticated;

-- Info de VARIOS usuarios a la vez
create function public.get_users_info(p_user_ids uuid[])
returns table(id uuid, email text, name text)
language sql security definer stable
set search_path = public, auth
as $$
  select u.id,
         u.email::text,
         coalesce(u.raw_user_meta_data->>'name', split_part(u.email,'@',1))::text as name
  from auth.users u
  where auth.uid() is not null and u.id = any(p_user_ids);
$$;
grant execute on function public.get_users_info(uuid[]) to authenticated;

-- Listar TODOS los usuarios (solo admin) — para el panel de admin
create function public.list_users()
returns setof json
language plpgsql security definer stable
set search_path = public, auth
as $$
begin
  if not public.is_admin() then
    return;
  end if;
  return query
    select json_build_object(
      'id', u.id,
      'email', u.email,
      'created_at', u.created_at,
      'last_sign_in_at', u.last_sign_in_at,
      'name', u.raw_user_meta_data->>'name'
    )
    from auth.users u
    order by u.created_at desc;
end;
$$;
revoke all on function public.list_users() from public;
grant execute on function public.list_users() to authenticated;

-- Nombre público de una finca (sin login) — para página de fichaje por QR
create function public.get_finca_publica(p_finca_id uuid)
returns table(nombre text)
language sql security definer stable
set search_path = public
as $$
  select nombre from public.fincas where id = p_finca_id;
$$;
grant execute on function public.get_finca_publica(uuid) to anon, authenticated;


-- ─── 6) Refrescar caché de schema en PostgREST ─────────────────────────────
notify pgrst, 'reload schema';
notify pgrst;


-- ─── 7) VERIFICACIÓN ────────────────────────────────────────────────────────
-- Lista todas las políticas creadas. Si ves filas con users_own_* y admin_all_*
-- en cada tabla, ¡todo está correcto!
select schemaname, tablename, policyname, cmd
from pg_policies
where schemaname = 'public'
  and tablename in (
    'fincas','gastos','ventas','jornadas','jornaleros',
    'riegos','productos_finca','campanas','mc_stock',
    'grupos_chat','mc_sessions','mensajes','mc_fichajes'
  )
order by tablename, policyname;
