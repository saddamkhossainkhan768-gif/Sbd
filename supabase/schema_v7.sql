drop policy if exists "participants can view conversations" on public.conversations;
create policy "participants can view conversations" on public.conversations
for select to authenticated
using (is_participant(id) or auth.uid() = user_one or auth.uid() = user_two or auth.uid() = created_by);
