-- Add per-user category order for TaskFlow sidebar / mobile drawer reordering.
-- Safe to re-run. Does not change RLS. Existing rows keep working via DEFAULT 0
-- and the backfill below, which preserves the current created_at order per user.
--
-- Apply in the Supabase SQL Editor for project vjrxzxypctkecfzlwnjs.
-- Do not run this from the app.

alter table public.categories
  add column if not exists sort_order integer not null default 0;

-- Preserve the current created_at order independently for each user_id.
with ranked as (
  select
    id,
    (row_number() over (
      partition by user_id
      order by created_at nulls last, id
    ) - 1) as rn
  from public.categories
)
update public.categories c
set sort_order = ranked.rn
from ranked
where c.id = ranked.id;

create index if not exists categories_user_id_sort_order_idx
  on public.categories (user_id, sort_order);

-- New inserts (including older cached clients that omit sort_order) land at the
-- end of that user's list. RLS still applies: the function is SECURITY INVOKER.
create or replace function public.categories_assign_sort_order()
returns trigger
language plpgsql
as $$
begin
  if new.user_id is null then
    new.user_id := auth.uid();
  end if;
  select coalesce(max(sort_order), -1) + 1
    into new.sort_order
  from public.categories
  where user_id = new.user_id;
  return new;
end;
$$;

drop trigger if exists categories_assign_sort_order on public.categories;
create trigger categories_assign_sort_order
  before insert on public.categories
  for each row
  execute procedure public.categories_assign_sort_order();

-- Existing owner policies already restrict SELECT/INSERT/UPDATE/DELETE to
-- auth.uid() = user_id. Reordering uses UPDATE, so no new policy is required.
-- Confirm RLS remains enabled:
--   alter table public.categories enable row level security;
