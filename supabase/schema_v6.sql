-- SBD ধাপ ঘ: গ্রুপ চ্যাট
-- conversations-এ is_group/title/created_by, নতুন conversation_participants
-- টেবিল, আর participants-ভিত্তিক RLS। পুরোনো ১:১ চ্যাট (user_one/user_two)
-- আগের মতোই চলবে; গ্রুপে user_one/user_two null থাকে, যাতে পুরোনো
-- সংস্করণের অ্যাপে গ্রুপ ভুল করে ১:১ চ্যাট হিসেবে না দেখায়।

alter table public.conversations
  add column if not exists is_group boolean not null default false,
  add column if not exists title text,
  add column if not exists created_by uuid references public.profiles (id) on delete set null;

alter table public.conversations alter column user_one drop not null;
alter table public.conversations alter column user_two drop not null;

-- জোড়ার unique শর্ত শুধু ১:১ চ্যাটের জন্য।
drop index if exists public.conversations_pair_unique;
create unique index if not exists conversations_pair_unique
  on public.conversations (least(user_one, user_two), greatest(user_one, user_two))
  where not is_group;

create table if not exists public.conversation_participants (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_read_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
create index if not exists conversation_participants_user
  on public.conversation_participants (user_id);

-- পুরোনো ১:১ কথোপকথনের দুজনকে participants-এ তোলা হয়।
insert into public.conversation_participants (conversation_id, user_id)
select id, user_one from public.conversations where user_one is not null
on conflict do nothing;
insert into public.conversation_participants (conversation_id, user_id)
select id, user_two from public.conversations where user_two is not null
on conflict do nothing;

-- RLS recursion এড়াতে security definer helper।
create or replace function public.is_participant(conv_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.conversation_participants
    where conversation_id = conv_id and user_id = auth.uid()
  );
$$;

-- ১:১ কথোপকথন তৈরি হলেই দুজনকে participants-এ যোগ করা হয়
-- (পুরোনো সংস্করণের অ্যাপ participants জানে না, তাই trigger দরকার)।
create or replace function public.add_pair_participants()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if not new.is_group then
    if new.user_one is not null then
      insert into public.conversation_participants (conversation_id, user_id)
      values (new.id, new.user_one) on conflict do nothing;
    end if;
    if new.user_two is not null then
      insert into public.conversation_participants (conversation_id, user_id)
      values (new.id, new.user_two) on conflict do nothing;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists conversations_add_participants on public.conversations;
create trigger conversations_add_participants
  after insert on public.conversations
  for each row execute function public.add_pair_participants();

alter table public.conversation_participants enable row level security;

-- conversations RLS: participants অথবা পুরোনো জোড়ার একজন।
drop policy if exists "participants can view conversations" on public.conversations;
create policy "participants can view conversations"
  on public.conversations for select to authenticated
  using (public.is_participant(id) or auth.uid() in (user_one, user_two));
drop policy if exists "users can start conversations" on public.conversations;
create policy "users can start conversations"
  on public.conversations for insert to authenticated
  with check (auth.uid() = created_by or auth.uid() in (user_one, user_two));
drop policy if exists "participants can update conversations" on public.conversations;
create policy "participants can update conversations"
  on public.conversations for update to authenticated
  using (public.is_participant(id) or auth.uid() in (user_one, user_two))
  with check (public.is_participant(id) or auth.uid() in (user_one, user_two));
drop policy if exists "creator can delete conversations" on public.conversations;
create policy "creator can delete conversations"
  on public.conversations for delete to authenticated
  using (auth.uid() = created_by);

-- conversation_participants RLS
drop policy if exists "participants can view members" on public.conversation_participants;
create policy "participants can view members"
  on public.conversation_participants for select to authenticated
  using (user_id = auth.uid() or public.is_participant(conversation_id));
drop policy if exists "creator can add members" on public.conversation_participants;
create policy "creator can add members"
  on public.conversation_participants for insert to authenticated
  with check (
    user_id = auth.uid()
    or exists (
      select 1 from public.conversations c
      where c.id = conversation_id and c.created_by = auth.uid()
    )
  );
drop policy if exists "users can update own membership" on public.conversation_participants;
create policy "users can update own membership"
  on public.conversation_participants for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
drop policy if exists "users can leave or creator can remove" on public.conversation_participants;
create policy "users can leave or creator can remove"
  on public.conversation_participants for delete to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.conversations c
      where c.id = conversation_id and c.created_by = auth.uid()
    )
  );

-- messages RLS: participants অথবা পুরোনো জোড়ার একজন।
drop policy if exists "participants can view messages" on public.messages;
create policy "participants can view messages"
  on public.messages for select to authenticated
  using (
    public.is_participant(conversation_id)
    or exists (
      select 1 from public.conversations c
      where c.id = conversation_id and auth.uid() in (c.user_one, c.user_two)
    )
  );
drop policy if exists "participants can send messages" on public.messages;
create policy "participants can send messages"
  on public.messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and (
      public.is_participant(conversation_id)
      or exists (
        select 1 from public.conversations c
        where c.id = conversation_id and auth.uid() in (c.user_one, c.user_two)
      )
    )
  );
drop policy if exists "participants can mark messages read" on public.messages;
create policy "participants can mark messages read"
  on public.messages for update to authenticated
  using (
    sender_id <> auth.uid()
    and (
      public.is_participant(conversation_id)
      or exists (
        select 1 from public.conversations c
        where c.id = conversation_id and auth.uid() in (c.user_one, c.user_two)
      )
    )
  )
  with check (
    sender_id <> auth.uid()
    and (
      public.is_participant(conversation_id)
      or exists (
        select 1 from public.conversations c
        where c.id = conversation_id and auth.uid() in (c.user_one, c.user_two)
      )
    )
  );

-- Realtime: participants বদলও সঙ্গে সঙ্গে পাওয়া যাবে।
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'conversation_participants'
  ) then
    alter publication supabase_realtime add table public.conversation_participants;
  end if;
end $$;
