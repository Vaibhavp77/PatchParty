-- Run after setup.sql. Configure the private dispatch token separately.
begin;
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
create extension if not exists supabase_vault;

create or replace function public.quiz_configure_email_scheduler(p_function_url text, p_dispatch_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_secret uuid;
begin
  if p_function_url is null or p_function_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/send-results$' or
     p_dispatch_token is null or char_length(p_dispatch_token) < 32 then
    raise exception 'Provide the email function URL and a strong private dispatch token.';
  end if;
  select id into v_secret from vault.secrets where name = 'patchparty_results_dispatch_token';
  if v_secret is null then
    perform vault.create_secret(p_dispatch_token, 'patchparty_results_dispatch_token');
  else perform vault.update_secret(v_secret, p_dispatch_token); end if;
  select id into v_secret from vault.secrets where name = 'patchparty_results_function_url';
  if v_secret is null then
    perform vault.create_secret(p_function_url, 'patchparty_results_function_url');
  else perform vault.update_secret(v_secret, p_function_url); end if;
  perform cron.schedule('patchparty-results-email', '* * * * *', $command$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'patchparty_results_function_url'),
      headers := jsonb_build_object('Content-Type', 'application/json', 'X-Dispatch-Token',
        (select decrypted_secret from vault.decrypted_secrets where name = 'patchparty_results_dispatch_token')),
      body := '{}'::jsonb, timeout_milliseconds := 120000);
  $command$);
end;
$$;
revoke all on function public.quiz_configure_email_scheduler(text, text) from public, anon, authenticated;
grant execute on function public.quiz_configure_email_scheduler(text, text) to service_role;
commit;
