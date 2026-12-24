create extension if not exists pg_net with schema extensions;
create or replace function public.notify_send_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    url := 'https://boqtdvxjuxpwyrdajvvo.supabase.co/functions/v1/send-push',
    headers := jsonb_build_object('Content-Type','application/json'),
    body := jsonb_build_object('type','INSERT','table','messages','record', to_jsonb(new))
  );
  return new;
end $$;
drop trigger if exists messages_send_push on public.messages;
create trigger messages_send_push after insert on public.messages
for each row execute function public.notify_send_push();
