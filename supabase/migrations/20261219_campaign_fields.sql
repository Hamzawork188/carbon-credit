-- Campaign photo + location, and approved-only adoption progress support.
-- Additive only.

begin;

alter table public.plantation_campaigns
  add column if not exists photo_url text;
alter table public.plantation_campaigns
  add column if not exists location_text text not null default '';

-- Admin listing controls need frozen / removed states.
alter table public.marketplace_listings
  drop constraint if exists marketplace_listings_status_check;
alter table public.marketplace_listings
  add constraint marketplace_listings_status_check
  check (status in ('active', 'paused', 'sold_out', 'closed', 'frozen', 'removed'));

commit;
