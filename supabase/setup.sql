-- Run in your own Supabase project's SQL Editor. Re-running preserves existing rounds.
begin;
create schema if not exists quiz_private;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
revoke all on schema quiz_private from public, anon, authenticated;

create table if not exists quiz_private.settings (
  singleton boolean primary key default true check (singleton),
  organizer_hash text not null
);
create table if not exists quiz_private.admin_sessions (
  token uuid primary key default gen_random_uuid(),
  expires_at timestamptz not null default (clock_timestamp() + interval '8 hours')
);
create table if not exists quiz_private.login_attempts (
  attempted_at timestamptz not null default clock_timestamp()
);
create table if not exists quiz_private.rounds (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default clock_timestamp(),
  starts_at timestamptz,
  ends_at timestamptz,
  questions jsonb not null check (jsonb_array_length(questions) = 10),
  check ((starts_at is null and ends_at is null) or
         (starts_at is not null and ends_at = starts_at + interval '3 minutes'))
);
create table if not exists quiz_private.players (
  id uuid primary key default gen_random_uuid(),
  member_token uuid not null unique default gen_random_uuid(),
  round_id uuid not null references quiz_private.rounds(id),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  answers jsonb not null default '{}'::jsonb,
  joined_at timestamptz not null default clock_timestamp(),
  submitted_at timestamptz
);
-- Null preserves archived rounds' original timing; new rounds use question timers.
alter table quiz_private.rounds add column if not exists question_seconds integer;
alter table quiz_private.rounds alter column question_seconds set default 15;
update quiz_private.rounds set question_seconds = 15 where starts_at is null and question_seconds is null;
alter table quiz_private.rounds drop constraint if exists rounds_check;
alter table quiz_private.rounds drop constraint if exists rounds_timing_check;
alter table quiz_private.rounds add constraint rounds_timing_check check (
  (question_seconds is null or question_seconds = 15) and
  ((starts_at is null and ends_at is null) or
   (starts_at is not null and ends_at = starts_at +
     case when question_seconds is null then interval '3 minutes'
       else make_interval(secs => question_seconds * jsonb_array_length(questions)) end))
);
alter table quiz_private.players add column if not exists question_index integer not null default 0;
alter table quiz_private.players add column if not exists question_started_at timestamptz;
create unique index if not exists quiz_player_names on quiz_private.players(round_id, lower(name));
create index if not exists quiz_player_rounds on quiz_private.players(round_id);
create index if not exists quiz_round_order on quiz_private.rounds(created_at desc);
create table if not exists quiz_private.email_settings (
  singleton boolean primary key default true check (singleton),
  recipient text,
  enabled boolean not null default false
);
insert into quiz_private.email_settings(singleton) values (true) on conflict do nothing;
create table if not exists quiz_private.email_deliveries (
  round_id uuid primary key references quiz_private.rounds(id),
  recipient text not null,
  status text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed')),
  attempts integer not null default 0,
  claim_token uuid,
  first_attempt_at timestamptz,
  claimed_at timestamptz,
  next_attempt_at timestamptz not null default clock_timestamp(),
  sent_at timestamptz,
  message_id text,
  error text
);
alter table quiz_private.email_settings enable row level security;
alter table quiz_private.email_deliveries enable row level security;
alter table quiz_private.settings enable row level security;
alter table quiz_private.admin_sessions enable row level security;
alter table quiz_private.login_attempts enable row level security;
alter table quiz_private.rounds enable row level security;
alter table quiz_private.players enable row level security;
revoke all on all tables in schema quiz_private from public, anon, authenticated;

create or replace function public.quiz_set_organizer_password(p_password text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_password is null or char_length(p_password) < 16 or octet_length(p_password) > 72 then
    raise exception 'Choose a password with at least 16 characters and at most 72 bytes.';
  end if;
  insert into quiz_private.settings(singleton, organizer_hash)
  values (true, extensions.crypt(p_password, extensions.gen_salt('bf', 12)))
  on conflict (singleton) do update set organizer_hash = excluded.organizer_hash;
  delete from quiz_private.admin_sessions;
end;
$$;
revoke all on function public.quiz_set_organizer_password(text) from public, anon, authenticated;
grant execute on function public.quiz_set_organizer_password(text) to service_role;

create or replace function quiz_private.check_admin(p_token uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from quiz_private.admin_sessions where token = p_token and expires_at > clock_timestamp()) then
    raise exception 'Organizer session expired. Please sign in again.';
  end if;
end;
$$;
revoke all on function quiz_private.check_admin(uuid) from public, anon, authenticated;

create or replace function public.quiz_admin_login(p_password text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_hash text; v_token uuid;
begin
  perform pg_advisory_xact_lock(726310);
  delete from quiz_private.login_attempts where attempted_at < clock_timestamp() - interval '1 minute';
  if (select count(*) from quiz_private.login_attempts) >= 10 then
    return jsonb_build_object('error', 'Too many sign-in attempts. Try again in a minute.');
  end if;
  insert into quiz_private.login_attempts default values;
  select organizer_hash into v_hash from quiz_private.settings where singleton;
  if v_hash is null then
    return jsonb_build_object('error', 'The project owner must set the organizer password in the Supabase SQL Editor.');
  end if;
  if p_password is null or octet_length(p_password) > 72 or
     extensions.crypt(p_password, v_hash) is distinct from v_hash then
    return jsonb_build_object('error', 'That organizer password is not correct.');
  end if;
  delete from quiz_private.admin_sessions where expires_at <= clock_timestamp();
  insert into quiz_private.admin_sessions default values returning token into v_token;
  return jsonb_build_object('token', v_token);
end;
$$;

create or replace function public.quiz_admin_logout(p_admin_token uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from quiz_private.admin_sessions where token = p_admin_token;
end;
$$;

create or replace function public.quiz_admin_status(p_admin_token uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform quiz_private.check_admin(p_admin_token);
  return jsonb_build_object(
    'rounds', coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'createdAt', r.created_at, 'startsAt', r.starts_at, 'endsAt', r.ends_at,
      'joined', (select count(*) from quiz_private.players p where p.round_id = r.id)
    ) order by r.created_at desc) from quiz_private.rounds r), '[]'::jsonb),
    'usedIds', coalesce((select jsonb_agg(distinct q->>'id')
      from quiz_private.rounds r cross join lateral jsonb_array_elements(r.questions) q), '[]'::jsonb),
    'previousIds', coalesce((select jsonb_agg(q->>'id') from jsonb_array_elements(
      (select questions from quiz_private.rounds order by created_at desc limit 1)) q), '[]'::jsonb),
    'email', (select jsonb_build_object('recipient', recipient, 'enabled', enabled)
      from quiz_private.email_settings where singleton),
    'emailDelivery', (select jsonb_build_object('roundId', round_id, 'status', status, 'sentAt', sent_at, 'error', error)
      from quiz_private.email_deliveries where round_id = (select id from quiz_private.rounds order by created_at desc limit 1)),
    'serverNow', clock_timestamp()
  );
end;
$$;

create or replace function public.quiz_admin_create_round(p_admin_token uuid, p_questions jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_previous quiz_private.rounds; v_id uuid;
begin
  perform quiz_private.check_admin(p_admin_token);
  perform pg_advisory_xact_lock(726311);
  select * into v_previous from quiz_private.rounds order by created_at desc limit 1;
  if v_previous.ends_at > clock_timestamp() then
    raise exception 'The current round is running. Wait for its deadline.';
  end if;
  if jsonb_typeof(p_questions) is distinct from 'array' or jsonb_array_length(p_questions) <> 10 then
    raise exception 'Provide exactly ten questions.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_questions) q where
      jsonb_typeof(q->'id') is distinct from 'string' or (q->>'id') !~ '^q[0-9]+$' or
      jsonb_typeof(q->'prompt') is distinct from 'string' or char_length(q->>'prompt') not between 1 and 200 or
      jsonb_typeof(q->'category') is distinct from 'string' or
      jsonb_typeof(q->'explanation') is distinct from 'string' or
      jsonb_typeof(q->'options') is distinct from 'array' or
      jsonb_array_length(q->'options') <> 4 or
      jsonb_typeof(q->'answer') is distinct from 'number' or (q->>'answer') !~ '^[0-3]$'
  ) then raise exception 'A question has invalid fields.'; end if;
  if (select count(distinct q->>'id') from jsonb_array_elements(p_questions) q) <> 10 then
    raise exception 'Question IDs must be unique.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_questions) q,
      lateral jsonb_array_elements(q->'options') choice
    where jsonb_typeof(choice) <> 'string' or char_length(choice #>> '{}') not between 1 and 300
  ) then raise exception 'Answer choices must be short text.'; end if;
  if exists (
    select 1 from jsonb_array_elements(p_questions) q
    join jsonb_array_elements(coalesce(v_previous.questions, '[]'::jsonb)) old on old->>'id' = q->>'id'
  ) then raise exception 'A fresh round must replace all ten previous questions.'; end if;
  insert into quiz_private.rounds(questions) values (p_questions) returning id into v_id;
  return jsonb_build_object('id', v_id, 'serverNow', clock_timestamp());
end;
$$;

create or replace function public.quiz_admin_start_round(p_admin_token uuid, p_round_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_start timestamptz;
begin
  perform quiz_private.check_admin(p_admin_token);
  perform pg_advisory_xact_lock(726311);
  select * into v_round from quiz_private.rounds where id = p_round_id for update;
  if not found or p_round_id <> (select id from quiz_private.rounds order by created_at desc limit 1) then
    raise exception 'This is not the current lobby.';
  end if;
  if v_round.starts_at is not null then raise exception 'This round has already started.'; end if;
  if not exists (select 1 from quiz_private.players where round_id = p_round_id) then
    raise exception 'Ask at least one player to join the lobby before starting.';
  end if;
  v_start := clock_timestamp();
  update quiz_private.rounds set starts_at = v_start,
    ends_at = v_start + make_interval(secs => 15 * jsonb_array_length(questions)), question_seconds = 15 where id = p_round_id;
  update quiz_private.players set question_started_at = v_start where round_id = p_round_id;
  insert into quiz_private.email_deliveries(round_id, recipient)
    select p_round_id, recipient from quiz_private.email_settings where singleton and enabled and recipient is not null
    on conflict do nothing;
  return jsonb_build_object('startsAt', v_start, 'endsAt', v_start + interval '150 seconds', 'serverNow', clock_timestamp());
end;
$$;

create or replace function quiz_private.sync_player(p_member_token uuid)
returns quiz_private.players language plpgsql security definer set search_path = '' as $$
declare v_player quiz_private.players; v_round quiz_private.rounds; v_now timestamptz;
begin
  select * into v_player from quiz_private.players where member_token = p_member_token for update;
  if not found then return null; end if;
  select * into v_round from quiz_private.rounds where id = v_player.round_id;
  if v_round.starts_at is null or v_round.question_seconds is null or v_player.submitted_at is not null then
    return v_player;
  end if;
  v_now := clock_timestamp();
  v_player.question_started_at := coalesce(v_player.question_started_at, greatest(v_round.starts_at, v_player.joined_at));
  while v_player.question_index < jsonb_array_length(v_round.questions) and
    v_now >= least(v_player.question_started_at + make_interval(secs => v_round.question_seconds), v_round.ends_at) loop
    v_player.question_index := v_player.question_index + 1;
    v_player.question_started_at := v_player.question_started_at + make_interval(secs => v_round.question_seconds);
  end loop;
  update quiz_private.players set question_index = v_player.question_index,
    question_started_at = v_player.question_started_at where id = v_player.id;
  return v_player;
end;
$$;
revoke all on function quiz_private.sync_player(uuid) from public, anon, authenticated;

create or replace function public.quiz_get_round(p_member_token uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_player quiz_private.players; v_now timestamptz;
begin
  select * into v_round from quiz_private.rounds order by created_at desc limit 1;
  v_now := clock_timestamp();
  if not found then return jsonb_build_object('round', null, 'serverNow', v_now); end if;
  v_player := quiz_private.sync_player(p_member_token);
  if v_player.round_id is distinct from v_round.id then v_player := null; end if;
  v_now := clock_timestamp();
  return jsonb_build_object(
    'serverNow', v_now,
    'round', jsonb_build_object(
      'id', v_round.id, 'startsAt', v_round.starts_at, 'endsAt', v_round.ends_at, 'questionSeconds', v_round.question_seconds,
      'status', case when v_round.starts_at is null then 'lobby' when v_now < v_round.ends_at then 'active' else 'ended' end,
      'joined', (select count(*) from quiz_private.players where round_id = v_round.id), 'capacity', 27,
      'questions', case when v_round.starts_at is null then '[]'::jsonb else
        (select jsonb_agg(q - 'answer' - 'explanation' order by position)
         from jsonb_array_elements(v_round.questions) with ordinality as items(q, position)) end
    ),
    'player', case when v_player.id is null then null else jsonb_build_object(
      'id', v_player.id, 'name', v_player.name, 'answers', v_player.answers, 'submittedAt', v_player.submitted_at,
      'questionIndex', v_player.question_index,
      'questionEndsAt', least(v_player.question_started_at + make_interval(secs => v_round.question_seconds), v_round.ends_at)
    ) end
  );
end;
$$;

drop function if exists public.quiz_join_round(uuid, text, text);
create or replace function public.quiz_join_round(p_round_id uuid, p_name text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_player quiz_private.players;
begin
  select * into v_round from quiz_private.rounds where id = p_round_id for update;
  if not found or p_round_id <> (select id from quiz_private.rounds order by created_at desc limit 1) then
    raise exception 'A new lobby is available. Refresh the page.';
  end if;
  if v_round.ends_at <= clock_timestamp() then raise exception 'This round has ended. Thank you for joining us.'; end if;
  if char_length(btrim(p_name)) not between 1 and 40 or p_name is null then
    raise exception 'Choose a display name with 1 to 40 characters.';
  end if;
  if (select count(*) from quiz_private.players where round_id = p_round_id) >= 27 then
    raise exception 'All 27 places in this round are taken.';
  end if;
  insert into quiz_private.players(round_id, name, question_started_at)
    values (p_round_id, btrim(p_name), case when v_round.starts_at is not null then clock_timestamp() end) returning * into v_player;
  return jsonb_build_object('memberToken', v_player.member_token, 'name', v_player.name, 'serverNow', clock_timestamp());
exception when unique_violation then
  raise exception 'That display name is already in this round. Choose a distinct name.';
end;
$$;

create or replace function public.quiz_save_answer(p_member_token uuid, p_question_id text, p_choice integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_player quiz_private.players; v_round quiz_private.rounds;
begin
  v_player := quiz_private.sync_player(p_member_token);
  if v_player.id is null then raise exception 'Join the round before answering.'; end if;
  select * into v_round from quiz_private.rounds where id = v_player.round_id;
  if v_round.starts_at is null then raise exception 'Wait for the organizer to start.'; end if;
  if clock_timestamp() >= v_round.ends_at then raise exception 'Time is up. Answers are closed.'; end if;
  if v_player.submitted_at is not null then raise exception 'Your answers are already final.'; end if;
  if p_choice is null or p_choice not between 0 and 3 or not exists (
    select 1 from jsonb_array_elements(v_round.questions) q where q->>'id' = p_question_id
  ) then raise exception 'Invalid answer.'; end if;
  if v_round.question_seconds is not null and
     (v_player.question_index >= jsonb_array_length(v_round.questions) or
      v_round.questions->v_player.question_index->>'id' is distinct from p_question_id) then
    raise exception 'This question is locked. Continue with the current question.';
  end if;
  update quiz_private.players set answers = answers || jsonb_build_object(p_question_id, p_choice) where id = v_player.id;
  return jsonb_build_object('saved', true, 'serverNow', clock_timestamp());
end;
$$;

create or replace function public.quiz_next_question(p_member_token uuid, p_question_id text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_player quiz_private.players; v_round quiz_private.rounds; v_now timestamptz;
begin
  v_player := quiz_private.sync_player(p_member_token);
  if v_player.id is null then raise exception 'Join the round first.'; end if;
  select * into v_round from quiz_private.rounds where id = v_player.round_id;
  if v_round.starts_at is null then raise exception 'Wait for the organizer to start.'; end if;
  if v_round.question_seconds is null then raise exception 'This round does not use question timers.'; end if;
  v_now := clock_timestamp();
  if v_player.submitted_at is null and v_player.question_index < jsonb_array_length(v_round.questions) and
     v_round.questions->v_player.question_index->>'id' = p_question_id then
    if not (v_player.answers ? p_question_id) then raise exception 'Select an answer before continuing.'; end if;
    if v_player.question_index = jsonb_array_length(v_round.questions) - 1 then
      update quiz_private.players set submitted_at = v_now, question_index = question_index + 1 where id = v_player.id;
    else
      update quiz_private.players set question_index = question_index + 1, question_started_at = v_now where id = v_player.id;
    end if;
  end if;
  return public.quiz_get_round(p_member_token);
end;
$$;

create or replace function public.quiz_submit_round(p_member_token uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_player quiz_private.players; v_round quiz_private.rounds;
begin
  v_player := quiz_private.sync_player(p_member_token);
  if v_player.id is null then raise exception 'Join the round first.'; end if;
  select * into v_round from quiz_private.rounds where id = v_player.round_id;
  if v_round.starts_at is null then raise exception 'This round has not started.'; end if;
  if clock_timestamp() >= v_round.ends_at then raise exception 'Time is up. Saved answers are already counted.'; end if;
  if v_round.question_seconds is not null then
    if v_player.submitted_at is not null then
      return jsonb_build_object('submitted', true, 'endsAt', v_round.ends_at, 'serverNow', clock_timestamp());
    end if;
    if v_player.question_index <> jsonb_array_length(v_round.questions) - 1 or
       not (v_player.answers ? (v_round.questions->v_player.question_index->>'id')) then
      raise exception 'Finish the current questions before submitting.';
    end if;
  end if;
  update quiz_private.players set submitted_at = coalesce(submitted_at, clock_timestamp()) where id = v_player.id;
  return jsonb_build_object('submitted', true, 'endsAt', v_round.ends_at, 'serverNow', clock_timestamp());
end;
$$;

create or replace function public.quiz_round_status(p_round_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_now timestamptz;
begin
  select * into v_round from quiz_private.rounds where id = p_round_id;
  v_now := clock_timestamp();
  if not found then return jsonb_build_object('roundId', null, 'published', false, 'serverNow', v_now); end if;
  return jsonb_build_object('roundId', v_round.id, 'endsAt', v_round.ends_at,
    'published', coalesce(v_now >= v_round.ends_at, false), 'serverNow', v_now);
end;
$$;

create or replace function quiz_private.round_results(p_round_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_now timestamptz; v_rows jsonb;
begin
  if p_round_id is null then
    select * into v_round from quiz_private.rounds order by created_at desc limit 1;
  else select * into v_round from quiz_private.rounds where id = p_round_id; end if;
  v_now := clock_timestamp();
  if not found then return jsonb_build_object('published', false, 'roundId', null, 'serverNow', v_now); end if;
  if v_round.ends_at is null or v_now < v_round.ends_at then
    return jsonb_build_object('published', false, 'roundId', v_round.id, 'endsAt', v_round.ends_at,
      'joined', (select count(*) from quiz_private.players where round_id = v_round.id), 'serverNow', v_now);
  end if;
  select coalesce(jsonb_agg(to_jsonb(ranked) order by ranked.rank, ranked.name), '[]'::jsonb) into v_rows
  from (
    select dense_rank() over (order by scored.score desc, scored."elapsedMs") as rank,
      scored.*, ceil(scored."elapsedMs" / 1000.0)::integer as seconds
    from (
      select p.name,
        (select count(*) from jsonb_array_elements(v_round.questions) q
         where p.answers->>(q->>'id') = q->>'answer')::integer as score,
        10 as total,
        (select count(*) from jsonb_object_keys(p.answers))::integer as answered,
        p.submitted_at is not null as submitted,
        least(round(extract(epoch from (v_round.ends_at - v_round.starts_at)) * 1000), greatest(0, round(extract(epoch from
          (coalesce(p.submitted_at, v_round.ends_at) - v_round.starts_at)) * 1000)))::integer as "elapsedMs"
      from quiz_private.players p where p.round_id = v_round.id
    ) scored
  ) ranked;
  return jsonb_build_object('published', true, 'roundId', v_round.id, 'endsAt', v_round.ends_at,
    'serverNow', v_now, 'questionSeconds', v_round.question_seconds,
    'durationSeconds', extract(epoch from (v_round.ends_at - v_round.starts_at)), 'rows', v_rows);
end;
$$;
revoke all on function quiz_private.round_results(uuid) from public, anon, authenticated;

drop function if exists public.quiz_leaderboard(uuid);
create or replace function public.quiz_leaderboard(p_round_id uuid default null, p_admin_token uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform quiz_private.check_admin(p_admin_token);
  return quiz_private.round_results(p_round_id);
end;
$$;

create or replace function public.quiz_admin_set_email(p_admin_token uuid, p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds;
begin
  perform quiz_private.check_admin(p_admin_token);
  if p_email is null or char_length(btrim(p_email)) > 254 or
     btrim(p_email) !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$' then
    raise exception 'Enter a valid recipient email address.';
  end if;
  update quiz_private.email_settings set recipient = btrim(p_email) where singleton;
  select * into v_round from quiz_private.rounds order by created_at desc limit 1;
  if v_round.ends_at > clock_timestamp() then
    insert into quiz_private.email_deliveries(round_id, recipient)
      select v_round.id, recipient from quiz_private.email_settings where singleton and enabled
      on conflict (round_id) do update set recipient = excluded.recipient
        where quiz_private.email_deliveries.status = 'pending' and quiz_private.email_deliveries.attempts = 0;
  end if;
  return public.quiz_admin_status(p_admin_token);
end;
$$;

create or replace function public.quiz_admin_queue_email(p_admin_token uuid, p_round_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_settings quiz_private.email_settings;
begin
  perform quiz_private.check_admin(p_admin_token);
  select * into v_settings from quiz_private.email_settings where singleton;
  if not v_settings.enabled then raise exception 'Connect the email service before sending results.'; end if;
  if v_settings.recipient is null then raise exception 'Save a recipient email address first.'; end if;
  select * into v_round from quiz_private.rounds where id = p_round_id;
  if not found or v_round.ends_at is null or v_round.ends_at > clock_timestamp() then
    raise exception 'Email results are available only after the shared deadline.';
  end if;
  insert into quiz_private.email_deliveries(round_id, recipient)
    values (p_round_id, v_settings.recipient) on conflict do nothing;
  return jsonb_build_object('status', (select status from quiz_private.email_deliveries where round_id = p_round_id));
end;
$$;

create or replace function public.quiz_email_claim()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_job quiz_private.email_deliveries; v_round quiz_private.rounds;
begin
  if not exists (select 1 from quiz_private.email_settings where singleton and enabled) then return null; end if;
  update quiz_private.email_deliveries set status = 'failed', error = 'Delivery confirmation needs review in the email service.'
    where status in ('sending', 'pending') and first_attempt_at < clock_timestamp() - interval '20 minutes';
  select d.* into v_job from quiz_private.email_deliveries d
    join quiz_private.rounds r on r.id = d.round_id
    where r.ends_at <= clock_timestamp() and d.attempts < 3 and
      ((d.status = 'pending' and d.next_attempt_at <= clock_timestamp()) or
       (d.status = 'sending' and d.claimed_at < clock_timestamp() - interval '3 minutes'))
    order by r.ends_at limit 1 for update of d skip locked;
  if not found then return null; end if;
  update quiz_private.email_deliveries set status = 'sending', attempts = attempts + 1,
    claim_token = gen_random_uuid(), claimed_at = clock_timestamp(),
    first_attempt_at = coalesce(first_attempt_at, clock_timestamp()), error = null
    where round_id = v_job.round_id returning * into v_job;
  select * into v_round from quiz_private.rounds where id = v_job.round_id;
  return jsonb_build_object('roundId', v_job.round_id, 'claimToken', v_job.claim_token,
    'recipient', v_job.recipient, 'board', quiz_private.round_results(v_job.round_id),
    'questions', v_round.questions,
    'players', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'answers', answers))
      from quiz_private.players where round_id = v_job.round_id), '[]'::jsonb));
end;
$$;

create or replace function public.quiz_email_complete(p_round_id uuid, p_claim_token uuid,
  p_state text, p_message_id text default null, p_error text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_state not in ('sent', 'retry', 'failed') or p_state is null then raise exception 'Invalid email outcome.'; end if;
  update quiz_private.email_deliveries set
    status = case when p_state = 'retry' then case when attempts < 3 then 'pending' else 'failed' end else p_state end,
    next_attempt_at = clock_timestamp() + interval '2 minutes',
    sent_at = case when p_state = 'sent' then clock_timestamp() else null end,
    message_id = p_message_id, error = left(p_error, 300)
    where round_id = p_round_id and claim_token = p_claim_token and status = 'sending';
end;
$$;
revoke all on function public.quiz_email_claim() from public, anon, authenticated;
revoke all on function public.quiz_email_complete(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.quiz_email_claim(), public.quiz_email_complete(uuid, uuid, text, text, text) to service_role;
revoke all on function public.quiz_admin_set_email(uuid, text) from public, anon, authenticated;
revoke all on function public.quiz_admin_queue_email(uuid, uuid) from public;
grant execute on function public.quiz_admin_set_email(uuid, text) to service_role;
grant execute on function public.quiz_admin_queue_email(uuid, uuid) to anon, authenticated;

create or replace function public.quiz_my_result(p_member_token uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_round quiz_private.rounds; v_player quiz_private.players;
begin
  select * into v_player from quiz_private.players where member_token = p_member_token;
  if not found then raise exception 'This player was not found.'; end if;
  select * into v_round from quiz_private.rounds where id = v_player.round_id;
  if v_round.ends_at is null or clock_timestamp() < v_round.ends_at then
    raise exception 'Results are published after the shared timer ends.';
  end if;
  return jsonb_build_object('name', v_player.name, 'questions', v_round.questions,
    'answers', v_player.answers, 'serverNow', clock_timestamp());
end;
$$;

revoke all on function public.quiz_admin_login(text) from public;
revoke all on function public.quiz_admin_logout(uuid) from public;
revoke all on function public.quiz_admin_status(uuid) from public;
revoke all on function public.quiz_admin_create_round(uuid, jsonb) from public;
revoke all on function public.quiz_admin_start_round(uuid, uuid) from public;
revoke all on function public.quiz_get_round(uuid) from public;
revoke all on function public.quiz_join_round(uuid, text) from public;
revoke all on function public.quiz_save_answer(uuid, text, integer) from public;
revoke all on function public.quiz_next_question(uuid, text) from public;
revoke all on function public.quiz_submit_round(uuid) from public;
revoke all on function public.quiz_round_status(uuid) from public;
revoke all on function public.quiz_leaderboard(uuid, uuid) from public;
revoke all on function public.quiz_my_result(uuid) from public;
grant execute on function public.quiz_admin_login(text), public.quiz_admin_logout(uuid),
  public.quiz_admin_status(uuid), public.quiz_admin_create_round(uuid, jsonb),
  public.quiz_admin_start_round(uuid, uuid), public.quiz_get_round(uuid),
  public.quiz_join_round(uuid, text), public.quiz_save_answer(uuid, text, integer), public.quiz_next_question(uuid, text),
  public.quiz_submit_round(uuid), public.quiz_round_status(uuid),
  public.quiz_leaderboard(uuid, uuid), public.quiz_my_result(uuid)
  to anon, authenticated;
notify pgrst, 'reload schema';
commit;

-- Finally, run this separately with your own private password (do not commit it):
-- select public.quiz_set_organizer_password('YOUR-PRIVATE-PASSWORD-AT-LEAST-16-CHARACTERS');
