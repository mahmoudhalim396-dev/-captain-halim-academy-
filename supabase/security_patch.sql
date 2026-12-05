-- ===== SECURITY / APPLICATION / EXAM RPC PATCH =====
-- Apply after schema.sql in the Supabase SQL editor.

-- Create a student profile automatically after email signup.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.profiles(id, full_name_ar, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name_ar', new.raw_user_meta_data->>'full_name', ''),
    'student'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Security-definer role predicate avoids recursive profile RLS checks.
create or replace function public.is_admin()
returns boolean language sql stable security definer
set search_path = public
as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin') $$;

create or replace function public.is_trainer_for(target_student uuid, target_track uuid)
returns boolean language sql stable security definer
set search_path = public
as $$
 select exists(select 1 from public.trainer_assignments
   where trainer_id=auth.uid() and student_id=target_student and track_id=target_track)
$$;

-- Ensure a profile owner cannot promote themselves by changing role.
create or replace function public.protect_profile_role()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role and not public.is_admin() then
    raise exception 'Only an administrator can change account roles';
  end if;
  return new;
end;
$$;
drop trigger if exists protect_profile_role_trigger on public.profiles;
create trigger protect_profile_role_trigger before update on public.profiles
for each row execute procedure public.protect_profile_role();

-- Replace role/profile policies with non-recursive policy definitions.
drop policy if exists "profile read self or admin" on public.profiles;
drop policy if exists "profile update self" on public.profiles;
create policy "profile read self or admin" on public.profiles for select
using (id=auth.uid() or public.is_admin());
create policy "profile update own basic fields" on public.profiles for update
using (id=auth.uid() or public.is_admin())
with check (id=auth.uid() or public.is_admin());

-- Remove direct student INSERT so the one-track-at-a-time rule cannot be bypassed.
drop policy if exists "student requests own enrollment" on public.enrollments;

-- Replace the enrollment update policy: only admins can approve/reject/change payment.
drop policy if exists "admin manages enrollments" on public.enrollments;
create policy "admin updates enrollments" on public.enrollments for update
using (public.is_admin()) with check (public.is_admin());

-- Student cannot request a second concurrent track until the previous application is resolved.
create or replace function public.request_track(target_track uuid)
returns uuid language plpgsql security definer
set search_path = public
as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then
    raise exception 'Track is not available';
  end if;
  if exists(select 1 from public.enrollments where student_id=auth.uid() and status='approved') then
    raise exception 'An approved track already exists. Ask the academy to review an additional-track request.';
  end if;
  insert into public.enrollments(student_id,track_id,status,payment_status)
  values(auth.uid(),target_track,'pending','unpaid')
  returning id into new_id;
  return new_id;
end;
$$;
revoke all on function public.request_track(uuid) from public;
grant execute on function public.request_track(uuid) to authenticated;

-- Learner-safe exam questions: answer_key is never returned.
create or replace function public.get_exam_questions(target_exam uuid)
returns table(question_id uuid, prompt_ar text, prompt_en text, options jsonb, sort_order integer)
language sql stable security definer
set search_path = public
as $$
  select q.id,q.prompt_ar,q.prompt_en,q.options,q.sort_order
  from public.exam_questions q
  join public.exams e on e.id=q.exam_id
  where q.exam_id=target_exam and e.is_published
    and public.has_approved_track(e.track_id)
  order by q.sort_order
$$;
revoke all on function public.get_exam_questions(uuid) from public;
grant execute on function public.get_exam_questions(uuid) to authenticated;

-- Server-side grading. The client submits question_id => selected option; score is computed here.
create or replace function public.submit_exam(target_exam uuid, submitted_answers jsonb)
returns table(attempt_id uuid, earned_score numeric)
language plpgsql security definer
set search_path = public
as $$
declare
  exam_track uuid;
  total_count integer;
  correct_count integer;
  new_attempt uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select track_id into exam_track from public.exams where id=target_exam and is_published;
  if exam_track is null or not public.has_approved_track(exam_track) then
    raise exception 'Exam is not available for this account';
  end if;
  select count(*), count(*) filter (
    where submitted_answers->>(q.id::text) = q.answer_key->>'correct_option'
  ) into total_count, correct_count
  from public.exam_questions q where q.exam_id=target_exam;
  if total_count=0 then raise exception 'Exam has no questions'; end if;
  insert into public.exam_attempts(exam_id,student_id,answers,score)
  values(target_exam,auth.uid(),coalesce(submitted_answers,'{}'::jsonb),
    round((correct_count::numeric/total_count::numeric)*100,2))
  returning id,score into new_attempt,earned_score;
  attempt_id := new_attempt;
  return next;
end;
$$;
revoke all on function public.submit_exam(uuid,jsonb) from public;
grant execute on function public.submit_exam(uuid,jsonb) to authenticated;

drop policy if exists "student creates own attempts" on public.exam_attempts;
-- Attempts can only be created through submit_exam RPC; learners cannot set their own score.
create policy "admin creates attempts" on public.exam_attempts for insert
with check (public.is_admin());

-- Admin-only management policies rewritten with safe predicate for critical tables.
drop policy if exists "admin manages tracks" on public.learning_tracks;
create policy "admin manages tracks" on public.learning_tracks for all
using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin manages chapters" on public.chapters;
create policy "admin manages chapters" on public.chapters for all
using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin manages lessons" on public.lessons;
create policy "admin manages lessons" on public.lessons for all
using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin manages exams" on public.exams;
create policy "admin manages exams" on public.exams for all
using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin manages questions" on public.exam_questions;
create policy "admin manages questions" on public.exam_questions for all
using (public.is_admin()) with check (public.is_admin());

-- Additional-track requests are separate from an approved enrollment.
create table if not exists public.additional_track_requests (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  track_id uuid not null references public.learning_tracks(id),
  status public.application_status not null default 'pending',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.additional_track_requests enable row level security;
create policy "student reads own extra requests" on public.additional_track_requests for select
using (student_id=auth.uid() or public.is_admin());
create policy "student requests extra track" on public.additional_track_requests for insert
with check (student_id=auth.uid() and status='pending');
create policy "admin reviews extra requests" on public.additional_track_requests for update
using (public.is_admin()) with check (public.is_admin());

-- Storage bucket setup should be private; create the bucket in Supabase Storage dashboard:
-- bucket name: academy-private
-- public: false
-- Use object policies that scope every object to auth.uid() or assigned trainer/admin.
