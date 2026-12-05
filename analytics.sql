create table if not exists public.site_analytics (
  id bigint generated always as identity primary key,
  event_type text not null check (event_type in ('visitor','listing_view')),
  visitor_id text not null,
  listing_id text,
  created_at timestamptz not null default now()
);
create unique index if not exists site_analytics_unique_visitor
  on public.site_analytics (event_type, visitor_id) where event_type = 'visitor';
create unique index if not exists site_analytics_unique_listing_view
  on public.site_analytics (event_type, visitor_id, listing_id) where event_type = 'listing_view';
alter table public.site_analytics enable row level security;

create or replace function public.track_site_analytics(p_event_type text, p_visitor_id text, p_listing_id text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_event_type not in ('visitor','listing_view') or p_visitor_id is null or length(p_visitor_id) > 80 then
    raise exception 'Invalid analytics event';
  end if;
  if p_event_type = 'visitor' then
    insert into public.site_analytics(event_type, visitor_id)
    values ('visitor', p_visitor_id) on conflict do nothing;
  else
    if p_listing_id is null or length(p_listing_id) > 100 then
      raise exception 'Invalid listing id';
    end if;
    insert into public.site_analytics(event_type, visitor_id, listing_id)
    values ('listing_view', p_visitor_id, p_listing_id) on conflict do nothing;
  end if;
end;
$$;

create or replace function public.get_admin_site_analytics()
returns json language plpgsql security definer set search_path = public as $$
declare result json;
begin
  if (auth.jwt() ->> 'email') is distinct from 'aliblgn004@gmail.com' then
    raise exception 'Not authorized';
  end if;
  select json_build_object(
    'total_visitors', (select count(*) from public.site_analytics where event_type = 'visitor'),
    'total_listing_views', (select count(*) from public.site_analytics where event_type = 'listing_view'),
    'listing_views', coalesce((select json_object_agg(listing_id, view_count) from (
      select listing_id, count(*) as view_count
      from public.site_analytics where event_type = 'listing_view'
      group by listing_id
    ) v), '{}'::json)
  ) into result;
  return result;
end;
$$;

revoke all on function public.track_site_analytics(text,text,text) from public;
grant execute on function public.track_site_analytics(text,text,text) to anon, authenticated;
revoke all on function public.get_admin_site_analytics() from public;
grant execute on function public.get_admin_site_analytics() to authenticated;
