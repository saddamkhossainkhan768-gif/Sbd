-- SBD v1.16.0: username বদলানো যাবে (আইডি লিংকের জন্য)।
-- অনন্য থাকবে (unique constraint), আকার যাচাই সার্ভারেও।
create or replace function public.guard_profile_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.created_at <> old.created_at then
    raise exception 'profile identity cannot be changed';
  end if;
  if new.username is null
     or new.username !~ '^[A-Za-z0-9_]{3,30}$' then
    raise exception 'invalid_username';
  end if;
  return new;
end $$;
