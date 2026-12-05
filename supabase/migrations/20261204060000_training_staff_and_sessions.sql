-- CAPTAIN HALIM ACADEMY: phone registration, trainer approval, split trainer roles,
-- linked theory/practice lecture plans, attendance and Arabic learning visuals.
-- Apply AFTER schema.sql, security_patch.sql and complete_platform.sql.

alter table public.profiles
  add column if not exists trainer_type text check (trainer_type in ('theory','practical')),
  add column if not exists account_state text not null default 'active' check (account_state in ('active','suspended'));
create unique index if not exists profiles_phone_unique on public.profiles(phone) where phone is not null and btrim(phone) <> '';

create table if not exists public.trainer_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  trainer_type text not null check (trainer_type in ('theory','practical')),
  experience_years integer check (experience_years between 0 and 60),
  qualifications_ar text,
  qualifications_en text,
  portfolio_url text,
  message_ar text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  admin_note text,
  created_at timestamptz not null default now(),
  unique(user_id)
);

-- A trainer can be linked to a student for either theory or practical delivery.
alter table public.trainer_assignments add column if not exists trainer_type text not null default 'practical'
  check (trainer_type in ('theory','practical'));
alter table public.trainer_assignments drop constraint if exists trainer_assignments_pkey;
alter table public.trainer_assignments add constraint trainer_assignments_pkey
  primary key(trainer_id,student_id,track_id,trainer_type);

create table if not exists public.training_sessions (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.learning_tracks(id) on delete cascade,
  chapter_id uuid references public.chapters(id) on delete set null,
  lesson_id uuid references public.lessons(id) on delete set null,
  session_number integer not null,
  session_type text not null check (session_type in ('theory','practical','workshop')),
  title_ar text not null,
  title_en text not null,
  objectives_ar text not null default '',
  lecture_content_ar text not null default '',
  trainer_method_ar text not null default '',
  practical_method_ar text not null default '',
  tools_ar text not null default '',
  safety_ar text not null default '',
  assessment_ar text not null default '',
  duration_minutes integer not null default 120 check(duration_minutes between 15 and 600),
  scheduled_at timestamptz,
  paired_session_id uuid references public.training_sessions(id) on delete set null,
  is_published boolean not null default false,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(track_id,session_number,session_type)
);

create table if not exists public.trainer_session_assignments (
  session_id uuid not null references public.training_sessions(id) on delete cascade,
  trainer_id uuid not null references public.profiles(id) on delete cascade,
  assigned_by uuid references public.profiles(id),
  assigned_at timestamptz not null default now(),
  primary key(session_id,trainer_id)
);

create table if not exists public.session_attendance (
  session_id uuid not null references public.training_sessions(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  attendance_status text not null default 'present' check(attendance_status in ('present','absent','late','excused')),
  trainer_note text,
  marked_by uuid references public.profiles(id),
  marked_at timestamptz not null default now(),
  primary key(session_id,student_id)
);

create table if not exists public.lesson_visuals (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.chapters(id) on delete cascade,
  lesson_id uuid references public.lessons(id) on delete cascade,
  title_ar text not null,
  description_ar text not null default '',
  alt_text_ar text not null,
  storage_path text,
  external_url text,
  visual_kind text not null default 'diagram' check(visual_kind in ('diagram','photo','infographic','step_sequence')),
  sort_order integer not null default 1,
  is_published boolean not null default false,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  check(storage_path is not null or external_url is not null)
);

create table if not exists public.trainer_session_notes (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.training_sessions(id) on delete cascade,
  trainer_id uuid not null references public.profiles(id) on delete cascade,
  preparation_ar text not null default '',
  delivery_report_ar text not null default '',
  follow_up_ar text not null default '',
  updated_at timestamptz not null default now(),
  unique(session_id,trainer_id)
);

alter table public.trainer_applications enable row level security;
alter table public.training_sessions enable row level security;
alter table public.trainer_session_assignments enable row level security;
alter table public.session_attendance enable row level security;
alter table public.lesson_visuals enable row level security;
alter table public.trainer_session_notes enable row level security;

create policy "trainer application owner and admin read" on public.trainer_applications
 for select using(user_id=auth.uid() or public.is_admin());
create policy "trainer application owner submit once" on public.trainer_applications
 for insert with check(user_id=auth.uid() and status='pending' and not public.is_admin());
create policy "admin reviews trainer applications" on public.trainer_applications
 for update using(public.is_admin()) with check(public.is_admin());

create policy "sessions visible to approved students assigned trainers admin" on public.training_sessions
 for select using(public.is_admin() or exists(select 1 from public.enrollments e where e.student_id=auth.uid() and e.track_id=training_sessions.track_id and e.status='approved') or exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=training_sessions.id and tsa.trainer_id=auth.uid()));
create policy "admin manages training sessions" on public.training_sessions
 for all using(public.is_admin()) with check(public.is_admin());

create policy "trainer session assignments visible scoped" on public.trainer_session_assignments
 for select using(public.is_admin() or trainer_id=auth.uid());
create policy "admin manages trainer session assignments" on public.trainer_session_assignments
 for all using(public.is_admin()) with check(public.is_admin());

create policy "attendance visible to student assigned trainer admin" on public.session_attendance
 for select using(public.is_admin() or student_id=auth.uid() or exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()));
create policy "assigned trainers mark attendance" on public.session_attendance
 for insert with check(exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()) and exists(select 1 from public.enrollments e join public.training_sessions s on s.track_id=e.track_id where s.id=session_attendance.session_id and e.student_id=session_attendance.student_id and e.status='approved'));
create policy "assigned trainers update attendance" on public.session_attendance
 for update using(exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid())) with check(exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()));

create policy "visuals visible with approved track" on public.lesson_visuals
 for select using(public.is_admin() or exists(select 1 from public.chapters c join public.enrollments e on e.track_id=c.track_id where c.id=lesson_visuals.chapter_id and e.student_id=auth.uid() and e.status='approved' and c.is_published));
create policy "admin manages lesson visuals" on public.lesson_visuals
 for all using(public.is_admin()) with check(public.is_admin());

create policy "trainer manages own session notes" on public.trainer_session_notes
 for all using(trainer_id=auth.uid() and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=trainer_session_notes.session_id and tsa.trainer_id=auth.uid()))
 with check(trainer_id=auth.uid() and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=trainer_session_notes.session_id and tsa.trainer_id=auth.uid()));
create policy "admin reads session notes" on public.trainer_session_notes
 for select using(public.is_admin());

-- Approval is atomic: only an administrator may approve, and the account becomes a trainer.
create or replace function public.review_trainer_application(application_id uuid, decision text, note text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare app public.trainer_applications%rowtype;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if decision not in ('approved','rejected') then raise exception 'Invalid decision'; end if;
 select * into app from public.trainer_applications where id=application_id for update;
 if app.id is null then raise exception 'Application not found'; end if;
 update public.trainer_applications set status=decision,reviewed_by=auth.uid(),reviewed_at=now(),admin_note=note where id=application_id;
 if decision='approved' then
   update public.profiles set role='trainer',trainer_type=app.trainer_type,account_state='active' where id=app.user_id;
 else
   update public.profiles set role='student',trainer_type=null where id=app.user_id;
 end if;
end $$;
revoke all on function public.review_trainer_application(uuid,text,text) from public;
grant execute on function public.review_trainer_application(uuid,text,text) to authenticated;

-- Revoke all sessions/role-changing client paths; roles remain admin controlled.
create or replace function public.guard_profile_update()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.id <> old.id then raise exception 'Profile identity cannot be changed'; end if;
 if new.role is distinct from old.role and not public.is_admin() then raise exception 'Only an administrator can change roles'; end if;
 if new.trainer_type is distinct from old.trainer_type and not public.is_admin() then raise exception 'Only an administrator can change trainer type'; end if;
 if new.account_state is distinct from old.account_state and not public.is_admin() then raise exception 'Only an administrator can change account state'; end if;
 if not public.is_admin() and new.phone is distinct from old.phone then raise exception 'Phone changes must be verified through Supabase Auth'; end if;
 if not public.is_admin() and (new.full_name_ar is distinct from old.full_name_ar or new.full_name_en is distinct from old.full_name_en or new.avatar_path is distinct from old.avatar_path) and old.id<>auth.uid() then raise exception 'Not allowed'; end if;
 new.updated_at:=now(); return new;
end $$;

-- Seed a 54-session draft plan: each chapter gets one theory and one practical/workshop session.
-- Session content is intentionally draft until instructors complete and review the Arabic teaching plan.
insert into public.training_sessions(track_id,chapter_id,session_number,session_type,title_ar,title_en,duration_minutes,is_published)
select c.track_id,c.id,(row_number() over(partition by c.track_id order by c.sort_order))*2-1,'theory',
 'المحاضرة النظرية: '||c.title_ar,'Theory: '||c.title_en,120,false from public.chapters c
on conflict(track_id,session_number,session_type) do nothing;
insert into public.training_sessions(track_id,chapter_id,session_number,session_type,title_ar,title_en,duration_minutes,is_published)
select c.track_id,c.id,(row_number() over(partition by c.track_id order by c.sort_order))*2,'practical',
 'المحاضرة العملية: '||c.title_ar,'Practical: '||c.title_en,180,false from public.chapters c
on conflict(track_id,session_number,session_type) do nothing;

comment on table public.training_sessions is 'Instructor-authored theory/practical session plans; all seeded rows remain drafts until reviewed.';
comment on table public.lesson_visuals is 'Arabic instructional diagrams/photos linked to each chapter and lesson.';

-- Every new learner registration requires explicit admin acceptance before track requests.
create table if not exists public.student_applications (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 reviewed_by uuid references public.profiles(id), reviewed_at timestamptz, admin_note text,
 created_at timestamptz not null default now(), unique(user_id)
);
alter table public.student_applications enable row level security;
create policy "student application owner and admin read" on public.student_applications for select using(user_id=auth.uid() or public.is_admin());
create policy "student application owner submit once" on public.student_applications for insert with check(user_id=auth.uid() and status='pending' and not public.is_admin());
create policy "admin reviews student applications" on public.student_applications for update using(public.is_admin()) with check(public.is_admin());

create or replace function public.review_student_application(application_id uuid, decision text, note text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if decision not in ('approved','rejected') then raise exception 'Invalid decision'; end if;
 update public.student_applications set status=decision,reviewed_by=auth.uid(),reviewed_at=now(),admin_note=note where id=application_id;
 if not found then raise exception 'Application not found'; end if;
end $$;
revoke all on function public.review_student_application(uuid,text,text) from public;
grant execute on function public.review_student_application(uuid,text,text) to authenticated;

create or replace function public.request_track(target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_id uuid;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 if not exists(select 1 from public.student_applications where user_id=auth.uid() and status='approved') then raise exception 'Your student registration must be approved by the academy first'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then raise exception 'Track is not available'; end if;
 if exists(select 1 from public.enrollments where student_id=auth.uid() and status in ('pending','approved')) then raise exception 'Only one primary track request is allowed. Contact the academy for an additional track.'; end if;
 insert into public.enrollments(student_id,track_id,status,payment_status) values(auth.uid(),target_track,'pending','unpaid') on conflict(student_id,track_id) do update set status='pending',payment_status='unpaid',reviewed_by=null,reviewed_at=null,created_at=now() returning id into new_id;
 return new_id;
end $$;
revoke all on function public.request_track(uuid) from public;
grant execute on function public.request_track(uuid) to authenticated;

create or replace function public.generate_training_plan(target_track uuid)
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare c record; n integer:=0; theory_id uuid; practical_id uuid; seq integer;
begin
 if auth.uid() is not null and not public.is_admin() then raise exception 'Administrator access required'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track) then raise exception 'Track not found'; end if;
 for c in select id,title_ar,title_en,sort_order from public.chapters where track_id=target_track order by sort_order loop
   seq:=c.sort_order*2-1;
   insert into public.training_sessions(track_id,chapter_id,session_number,session_type,title_ar,title_en,duration_minutes,is_published)
   values(target_track,c.id,seq,'theory','المحاضرة النظرية: '||c.title_ar,'Theory: '||c.title_en,120,false)
   on conflict(track_id,session_number,session_type) do update set chapter_id=excluded.chapter_id
   returning id into theory_id;
   insert into public.training_sessions(track_id,chapter_id,session_number,session_type,title_ar,title_en,duration_minutes,is_published)
   values(target_track,c.id,seq+1,'practical','المحاضرة العملية: '||c.title_ar,'Practical: '||c.title_en,180,false)
   on conflict(track_id,session_number,session_type) do update set chapter_id=excluded.chapter_id
   returning id into practical_id;
   update public.training_sessions set paired_session_id=practical_id where id=theory_id;
   update public.training_sessions set paired_session_id=theory_id where id=practical_id;
   n:=n+2;
 end loop;
 return n;
end $$;
revoke all on function public.generate_training_plan(uuid) from public;
grant execute on function public.generate_training_plan(uuid) to authenticated;

create or replace function public.is_trainer_for(target_student uuid, target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=target_student and ta.track_id=target_track)
 or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id join public.enrollments e on e.track_id=s.track_id where tsa.trainer_id=auth.uid() and e.student_id=target_student and e.status='approved' and s.track_id=target_track)
$$;

drop policy if exists "profile self admin assigned trainer" on public.profiles;
create policy "profile self admin assigned trainer" on public.profiles for select
using(id=auth.uid() or public.is_admin() or exists(select 1 from public.enrollments e where e.student_id=profiles.id and e.status='approved' and public.is_trainer_for(e.student_id,e.track_id)));

-- Allow a user to retry/update only their own still-pending application; no self-approval.
create policy "trainer may update own pending application" on public.trainer_applications
 for update using(user_id=auth.uid() and status='pending') with check(user_id=auth.uid() and status='pending');
create policy "student may update own pending application" on public.student_applications
 for update using(user_id=auth.uid() and status='pending') with check(user_id=auth.uid() and status='pending');

-- Trainer assignment must match the session type.
create or replace function public.guard_trainer_session_assignment()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare expected_type text; actual_type text;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 select session_type into expected_type from public.training_sessions where id=new.session_id;
 select trainer_type into actual_type from public.profiles where id=new.trainer_id and role='trainer' and account_state='active';
 if actual_type is null then raise exception 'Selected account is not an active trainer'; end if;
 if expected_type='theory' and actual_type<>'theory' then raise exception 'A theory session requires a theory trainer'; end if;
 if expected_type in ('practical','workshop') and actual_type<>'practical' then raise exception 'A practical session requires a practical trainer'; end if;
 new.assigned_by:=auth.uid();new.assigned_at:=now();return new;
end $$;
drop trigger if exists guard_trainer_session_assignment_trigger on public.trainer_session_assignments;
create trigger guard_trainer_session_assignment_trigger before insert or update on public.trainer_session_assignments for each row execute function public.guard_trainer_session_assignment();

-- Private chapter/lesson images are accessible only to approved learners of the linked track.
create policy "approved students read instructional visuals" on storage.objects for select to authenticated
using(bucket_id='academy-private' and (storage.foldername(name))[1]='visuals' and exists(
 select 1 from public.lesson_visuals v join public.chapters c on c.id=v.chapter_id join public.enrollments e on e.track_id=c.track_id
 where v.storage_path=name and v.is_published and c.is_published and e.student_id=auth.uid() and e.status='approved'
));

-- Suspended accounts cannot access the academy's protected data.
create or replace function public.is_active_account()
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.profiles where id=auth.uid() and account_state='active') $$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin' and account_state='active') $$;
create or replace function public.has_approved_track(target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select public.is_active_account() and exists(select 1 from public.enrollments e where e.student_id=auth.uid() and e.track_id=target_track and e.status='approved') $$;
create or replace function public.is_trainer_for(target_student uuid, target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select public.is_active_account() and (
  exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=target_student and ta.track_id=target_track)
  or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id join public.enrollments e on e.track_id=s.track_id where tsa.trainer_id=auth.uid() and e.student_id=target_student and e.status='approved' and s.track_id=target_track)
 )
$$;

drop policy if exists "sessions visible to approved students assigned trainers admin" on public.training_sessions;
create policy "sessions visible to approved students assigned trainers admin" on public.training_sessions
 for select using(public.is_admin() or (is_published and public.has_approved_track(track_id)) or exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=training_sessions.id and tsa.trainer_id=auth.uid() and public.is_active_account()));
drop policy if exists "visuals visible with approved track" on public.lesson_visuals;
create policy "visuals visible with approved track" on public.lesson_visuals for select using(public.is_admin() or (is_published and public.has_approved_track((select c.track_id from public.chapters c where c.id=lesson_visuals.chapter_id))));

create or replace function public.guard_trainer_assignment()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare expected_type text;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 select trainer_type into expected_type from public.profiles where id=new.trainer_id and role='trainer' and account_state='active';
 if expected_type is null then raise exception 'Selected account is not an active trainer'; end if;
 if new.trainer_type is distinct from expected_type then raise exception 'Trainer assignment type must match the trainer profile'; end if;
 if not exists(select 1 from public.profiles where id=new.student_id and role='student' and account_state='active') then raise exception 'Selected account is not an active student'; end if;
 if not exists(select 1 from public.enrollments where student_id=new.student_id and track_id=new.track_id and status='approved') then raise exception 'Student must be approved for the assigned track'; end if;
 return new;
end $$;

create or replace function public.get_trainer_exam_results()
returns table(student_id uuid,student_name_ar text,student_phone text,track_title_ar text,exam_title_ar text,score numeric,passed boolean,attempt_number integer,submitted_at timestamptz)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='trainer' and account_state='active') then raise exception 'Active trainer account required'; end if;
 return query
 select a.student_id,p.full_name_ar,p.phone,t.title_ar,e.title_ar,a.score,a.passed,a.attempt_number,a.submitted_at
 from public.exam_attempts a join public.exams e on e.id=a.exam_id join public.learning_tracks t on t.id=e.track_id join public.profiles p on p.id=a.student_id
 where a.submitted_at is not null and public.is_trainer_for(a.student_id,e.track_id)
 order by a.submitted_at desc;
end $$;
revoke all on function public.get_trainer_exam_results() from public;
grant execute on function public.get_trainer_exam_results() to authenticated;
create policy "admin manages session attendance" on public.session_attendance
 for all using(public.is_admin()) with check(public.is_admin());

drop policy if exists "attendance visible to student assigned trainer admin" on public.session_attendance;
create policy "attendance visible to student assigned trainer admin" on public.session_attendance
 for select using(public.is_admin() or (public.is_active_account() and (student_id=auth.uid() or (exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid())))));
drop policy if exists "assigned trainers mark attendance" on public.session_attendance;
create policy "assigned trainers mark attendance" on public.session_attendance
 for insert with check(public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()) and exists(select 1 from public.enrollments e join public.training_sessions s on s.track_id=e.track_id where s.id=session_attendance.session_id and e.student_id=session_attendance.student_id and e.status='approved'));
drop policy if exists "assigned trainers update attendance" on public.session_attendance;
create policy "assigned trainers update attendance" on public.session_attendance
 for update using(public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()))
 with check(public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=session_attendance.session_id and tsa.trainer_id=auth.uid()));
drop policy if exists "trainer manages own session notes" on public.trainer_session_notes;
create policy "trainer manages own session notes" on public.trainer_session_notes
 for all using(public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and trainer_id=auth.uid() and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=trainer_session_notes.session_id and tsa.trainer_id=auth.uid()))
 with check(public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer') and trainer_id=auth.uid() and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=trainer_session_notes.session_id and tsa.trainer_id=auth.uid()));

-- Extend the existing audit trail to every new operational table.
do $$
declare tbl text;
begin
 foreach tbl in array array['trainer_applications','student_applications','training_sessions','trainer_session_assignments','session_attendance','lesson_visuals','trainer_session_notes'] loop
  execute format('drop trigger if exists audit_%I on public.%I',tbl,tbl);
  execute format('create trigger audit_%I after insert or update or delete on public.%I for each row execute function public.write_admin_audit()',tbl,tbl);
 end loop;
end $$;

drop policy if exists "sessions visible to approved students assigned trainers admin" on public.training_sessions;
create policy "sessions visible to approved students assigned trainers admin" on public.training_sessions
 for select using(
  public.is_admin()
  or (is_published and public.has_approved_track(track_id))
  or (public.is_active_account() and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=training_sessions.id and tsa.trainer_id=auth.uid()))
  or (public.is_active_account() and exists(select 1 from public.training_sessions own join public.trainer_session_assignments tsa on tsa.session_id=own.id where tsa.trainer_id=auth.uid() and own.paired_session_id=training_sessions.id))
 );

create or replace function public.is_practical_trainer_for(target_student uuid,target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.trainer_type='practical') and (
  exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=target_student and ta.track_id=target_track and ta.trainer_type='practical')
  or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id join public.enrollments e on e.track_id=s.track_id where tsa.trainer_id=auth.uid() and e.student_id=target_student and e.status='approved' and s.track_id=target_track and s.session_type in ('practical','workshop'))
 )
$$;
create or replace function public.is_theory_trainer_for(target_student uuid,target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select public.is_active_account() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.trainer_type='theory') and (
  exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=target_student and ta.track_id=target_track and ta.trainer_type='theory')
  or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id join public.enrollments e on e.track_id=s.track_id where tsa.trainer_id=auth.uid() and e.student_id=target_student and e.status='approved' and s.track_id=target_track and s.session_type='theory')
 )
$$;

drop policy if exists "assigned trainer evaluates submissions" on public.submissions;
create policy "assigned practical trainer evaluates submissions" on public.submissions for update
using(public.is_admin() or exists(select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_practical_trainer_for(submissions.student_id,a.track_id)))
with check(public.is_admin() or exists(select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_practical_trainer_for(submissions.student_id,a.track_id)));

create or replace function public.guard_submission_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare target_track uuid;
begin
 if tg_op='INSERT' then
  select track_id into target_track from public.practical_assignments where id=new.assignment_id and is_published;
  if auth.uid() is null or new.student_id<>auth.uid() or target_track is null or not public.has_approved_track(target_track) then raise exception 'Submission is not allowed'; end if;
  if new.private_file_path is not null and (split_part(new.private_file_path,'/',1)<>auth.uid()::text or split_part(new.private_file_path,'/',2)<>target_track::text) then raise exception 'File path must belong to the student and approved track'; end if;
  new.status:='submitted';new.score:=null;new.trainer_feedback:=null;new.trainer_private_notes:=null;new.reviewed_by:=null;new.submitted_at:=now();return new;
 end if;
 if public.is_admin() then return new; end if;
 select track_id into target_track from public.practical_assignments where id=old.assignment_id;
 if not public.is_practical_trainer_for(old.student_id,target_track) then raise exception 'Assigned practical trainer access required'; end if;
 if new.student_id is distinct from old.student_id or new.assignment_id is distinct from old.assignment_id or new.private_file_path is distinct from old.private_file_path or new.notes is distinct from old.notes or new.submitted_at is distinct from old.submitted_at then raise exception 'Trainer cannot change submission ownership or original evidence'; end if;
 if new.score is not null and (new.score<0 or new.score>100) then raise exception 'Score must be between 0 and 100'; end if;
 if new.status='graded' and new.score is null then raise exception 'A score is required before grading'; end if;
 new.updated_at:=now();return new;
end $$;

drop function if exists public.get_trainer_exam_results();
create or replace function public.get_trainer_exam_results()
returns table(student_id uuid,student_name_ar text,student_phone text,track_title_ar text,exam_title_ar text,score numeric,passed boolean,attempt_number integer,submitted_at timestamptz)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='trainer' and trainer_type='theory' and account_state='active') then raise exception 'Active theory trainer account required'; end if;
 return query
 select a.student_id,p.full_name_ar,p.phone,t.title_ar,e.title_ar,a.score,a.passed,a.attempt_number,a.submitted_at
 from public.exam_attempts a join public.exams e on e.id=a.exam_id join public.learning_tracks t on t.id=e.track_id join public.profiles p on p.id=a.student_id
 where a.submitted_at is not null and public.is_theory_trainer_for(a.student_id,e.track_id)
 order by a.submitted_at desc;
end $$;
revoke all on function public.get_trainer_exam_results() from public;
grant execute on function public.get_trainer_exam_results() to authenticated;

drop policy if exists "submission owner assigned trainer admin read" on public.submissions;
create policy "submission owner practical trainer admin read" on public.submissions for select
using(student_id=auth.uid() or public.is_admin() or exists(select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_practical_trainer_for(submissions.student_id,a.track_id)));
drop policy if exists "approved track assignments visible" on public.practical_assignments;
create policy "approved track assignments visible" on public.practical_assignments for select
using(public.is_admin() or (is_published and public.has_approved_track(track_id))
 or exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.track_id=practical_assignments.track_id and ta.trainer_type='practical')
 or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id where tsa.trainer_id=auth.uid() and s.track_id=practical_assignments.track_id and s.session_type in ('practical','workshop') and public.is_active_account()));

create or replace function public.guard_training_session_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare paired_type text;
begin
 if new.is_published then
  if not public.is_admin() then raise exception 'Administrator access required to publish sessions'; end if;
  if coalesce(btrim(new.objectives_ar),'')='' or coalesce(btrim(new.lecture_content_ar),'')='' or coalesce(btrim(new.trainer_method_ar),'')='' or coalesce(btrim(new.practical_method_ar),'')='' or coalesce(btrim(new.tools_ar),'')='' or coalesce(btrim(new.safety_ar),'')='' or coalesce(btrim(new.assessment_ar),'')='' then raise exception 'Complete all Arabic teaching plan fields before publishing'; end if;
  if new.chapter_id is null or not exists(select 1 from public.chapters c where c.id=new.chapter_id and c.is_published) then raise exception 'Publish the linked chapter before publishing its session'; end if;
  if new.paired_session_id is null then raise exception 'A theory/practical counterpart session is required'; end if;
  select session_type into paired_type from public.training_sessions where id=new.paired_session_id;
  if paired_type is null or paired_type=new.session_type then raise exception 'The paired session must be the opposite training type'; end if;
  if new.session_type='theory' and not exists(select 1 from public.trainer_session_assignments tsa join public.profiles p on p.id=tsa.trainer_id where tsa.session_id=new.id and p.role='trainer' and p.trainer_type='theory' and p.account_state='active') then raise exception 'Assign an active theory trainer before publishing'; end if;
  if new.session_type in ('practical','workshop') and not exists(select 1 from public.trainer_session_assignments tsa join public.profiles p on p.id=tsa.trainer_id where tsa.session_id=new.id and p.role='trainer' and p.trainer_type='practical' and p.account_state='active') then raise exception 'Assign an active practical trainer before publishing'; end if;
 end if;
 return new;
end $$;
drop trigger if exists guard_training_session_publish_trigger on public.training_sessions;
create trigger guard_training_session_publish_trigger before insert or update on public.training_sessions for each row execute function public.guard_training_session_publish();

create or replace function public.guard_published_session_trainer_removal()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if exists(select 1 from public.training_sessions s where s.id=old.session_id and s.is_published)
 and not exists(select 1 from public.trainer_session_assignments tsa join public.profiles p on p.id=tsa.trainer_id where tsa.session_id=old.session_id and tsa.trainer_id<>old.trainer_id and p.role='trainer' and p.account_state='active') then
  raise exception 'Assign another active trainer or unpublish the session before removing its only trainer';
 end if;
 return old;
end $$;
drop trigger if exists guard_published_session_trainer_removal_trigger on public.trainer_session_assignments;
create trigger guard_published_session_trainer_removal_trigger before delete on public.trainer_session_assignments for each row execute function public.guard_published_session_trainer_removal();

create or replace function public.guard_session_attendance_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if public.is_admin() then return new; end if;
 if not public.is_active_account() or new.marked_by is distinct from auth.uid() then raise exception 'Active assigned trainer required'; end if;
 if not exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=new.session_id and tsa.trainer_id=auth.uid()) then raise exception 'Trainer is not assigned to this session'; end if;
 if not exists(select 1 from public.enrollments e join public.training_sessions s on s.track_id=e.track_id where s.id=new.session_id and e.student_id=new.student_id and e.status='approved') then raise exception 'Student is not enrolled in this session track'; end if;
 if tg_op='UPDATE' and (new.session_id is distinct from old.session_id or new.student_id is distinct from old.student_id) then raise exception 'Attendance identity cannot be changed'; end if;
 new.marked_at:=now();return new;
end $$;
drop trigger if exists guard_session_attendance_write_trigger on public.session_attendance;
create trigger guard_session_attendance_write_trigger before insert or update on public.session_attendance for each row execute function public.guard_session_attendance_write();

create or replace function public.guard_lesson_visual_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and not public.is_admin() then raise exception 'Administrator access required'; end if;
 if tg_op='INSERT' then new.created_by:=auth.uid(); end if;
 if coalesce(btrim(new.title_ar),'')='' or coalesce(btrim(new.alt_text_ar),'')='' or (new.storage_path is null and new.external_url is null) then raise exception 'Arabic title, alt text and visual source are required'; end if;
 return new;
end $$;
drop trigger if exists guard_lesson_visual_write_trigger on public.lesson_visuals;
create trigger guard_lesson_visual_write_trigger before insert or update on public.lesson_visuals for each row execute function public.guard_lesson_visual_write();

create or replace function public.is_trainer_for(target_student uuid,target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.account_state='active') and (
  exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=target_student and ta.track_id=target_track)
  or exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id join public.enrollments e on e.track_id=s.track_id where tsa.trainer_id=auth.uid() and e.student_id=target_student and e.status='approved' and s.track_id=target_track)
 )
$$;
drop policy if exists "sessions visible to approved students assigned trainers admin" on public.training_sessions;
create policy "sessions visible to approved students assigned trainers admin" on public.training_sessions
 for select using(
  public.is_admin()
  or (is_published and public.has_approved_track(track_id))
  or (exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.account_state='active') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=training_sessions.id and tsa.trainer_id=auth.uid()))
  or (exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.account_state='active') and exists(select 1 from public.training_sessions own join public.trainer_session_assignments tsa on tsa.session_id=own.id where tsa.trainer_id=auth.uid() and own.paired_session_id=training_sessions.id))
 );

drop policy if exists "student reads own progress" on public.lesson_progress;
create policy "student reads own progress" on public.lesson_progress for select
using(student_id=auth.uid() or public.is_admin() or exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_progress.lesson_id and public.is_trainer_for(lesson_progress.student_id,c.track_id)));
drop policy if exists "assigned trainers read student files" on storage.objects;
create policy "assigned practical trainers read student files" on storage.objects for select to authenticated
using(bucket_id='academy-private' and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$' and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$' and public.is_practical_trainer_for(((storage.foldername(name))[1])::uuid,((storage.foldername(name))[2])::uuid));

create or replace function public.guard_application_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or public.is_admin() then return new; end if;
 if new.user_id is distinct from old.user_id or new.status<>'pending' or new.reviewed_by is not null or new.reviewed_at is not null or new.admin_note is not null then raise exception 'Applicants cannot change review status or administrator fields'; end if;
 return new;
end $$;
drop trigger if exists guard_student_application_write_trigger on public.student_applications;
create trigger guard_student_application_write_trigger before update on public.student_applications for each row execute function public.guard_application_write();
drop trigger if exists guard_trainer_application_write_trigger on public.trainer_applications;
create trigger guard_trainer_application_write_trigger before update on public.trainer_applications for each row execute function public.guard_application_write();

create or replace function public.guard_profile_update()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.id<>old.id then raise exception 'Profile identity cannot be changed'; end if;
 if new.role is distinct from old.role and not public.is_admin() then raise exception 'Only an administrator can change roles'; end if;
 if new.trainer_type is distinct from old.trainer_type and not public.is_admin() then raise exception 'Only an administrator can change trainer type'; end if;
 if new.account_state is distinct from old.account_state and not public.is_admin() then raise exception 'Only an administrator can change account state'; end if;
 if not public.is_admin() and new.phone is distinct from old.phone then raise exception 'Phone changes must be verified through Supabase Auth'; end if;
 if not public.is_admin() and (new.full_name_ar is distinct from old.full_name_ar or new.full_name_en is distinct from old.full_name_en or new.avatar_path is distinct from old.avatar_path) and old.id<>auth.uid() then raise exception 'Not allowed'; end if;
 if old.role='admin' and (new.role<>'admin' or new.account_state='suspended') and (select count(*) from public.profiles where role='admin' and account_state='active')<=1 then raise exception 'At least one active administrator must remain'; end if;
 if old.role='trainer' and (new.role<>'trainer' or new.account_state='suspended' or new.trainer_type is distinct from old.trainer_type) then
  if exists(select 1 from public.trainer_session_assignments tsa join public.training_sessions s on s.id=tsa.session_id where tsa.trainer_id=old.id and s.is_published and not exists(select 1 from public.trainer_session_assignments other join public.profiles p on p.id=other.trainer_id where other.session_id=s.id and other.trainer_id<>old.id and p.role='trainer' and p.account_state='active' and p.trainer_type=case when s.session_type='theory' then 'theory' else 'practical' end)) then
   raise exception 'Reassign or unpublish this trainer’s published sessions before changing their role, type or account state';
  end if;
 end if;
 new.updated_at:=now();return new;
end $$;

create or replace function public.write_admin_audit()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare row_new jsonb; row_old jsonb; target text;
begin
 row_new:=case when tg_op='DELETE' then null else to_jsonb(new) end;
 row_old:=case when tg_op='INSERT' then null else to_jsonb(old) end;
 target:=coalesce(row_new->>'id',row_old->>'id',row_new->>'session_id',row_old->>'session_id',row_new->>'user_id',row_old->>'user_id',row_new->>'student_id',row_old->>'student_id');
 if auth.uid() is not null then
  insert into public.audit_log(actor_id,action,target_table,target_id,details)
  values(auth.uid(),lower(tg_op),tg_table_name,target,jsonb_build_object('at',now()));
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;

create or replace function public.is_paired_session_for_trainer(target_session uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.account_state='active')
 and exists(select 1 from public.training_sessions own join public.trainer_session_assignments tsa on tsa.session_id=own.id where tsa.trainer_id=auth.uid() and own.paired_session_id=target_session)
$$;
drop policy if exists "sessions visible to approved students assigned trainers admin" on public.training_sessions;
create policy "sessions visible to approved students assigned trainers admin" on public.training_sessions
 for select using(
  public.is_admin()
  or (is_published and public.has_approved_track(track_id))
  or (exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='trainer' and p.account_state='active') and exists(select 1 from public.trainer_session_assignments tsa where tsa.session_id=training_sessions.id and tsa.trainer_id=auth.uid()))
  or public.is_paired_session_for_trainer(training_sessions.id)
 );
