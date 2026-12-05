-- CAPTAIN HALIM ACADEMY — completion and hardening migration
-- Run AFTER schema.sql and security_patch.sql in Supabase SQL Editor.
-- This migration intentionally does not create an administrator account or embed secrets.

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin') $$;

create or replace function public.is_trainer_for(target_student uuid, target_track uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.trainer_assignments where trainer_id=auth.uid() and student_id=target_student and track_id=target_track) $$;

-- Profile fields and role protection.
alter table public.profiles add column if not exists avatar_path text;
alter table public.profiles add column if not exists updated_at timestamptz not null default now();
create or replace function public.guard_profile_update()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.id <> old.id then raise exception 'Profile identity cannot be changed'; end if;
  if new.role is distinct from old.role and not public.is_admin() then raise exception 'Only an administrator can change roles'; end if;
  if not public.is_admin() and (new.phone is distinct from old.phone or new.full_name_ar is distinct from old.full_name_ar or new.full_name_en is distinct from old.full_name_en or new.avatar_path is distinct from old.avatar_path) then
    -- Owners may edit their own contact/name fields only.
    if old.id <> auth.uid() then raise exception 'Not allowed'; end if;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists guard_profile_update_trigger on public.profiles;
create trigger guard_profile_update_trigger before update on public.profiles for each row execute function public.guard_profile_update();

-- Course authoring metadata, lesson resources and richer progress.
alter table public.lessons add column if not exists references_text_ar text;
alter table public.lessons add column if not exists references_text_en text;
alter table public.lessons add column if not exists estimated_minutes integer check (estimated_minutes is null or estimated_minutes between 1 and 1440);
alter table public.lessons add column if not exists updated_at timestamptz not null default now();
alter table public.chapters add column if not exists summary_ar text;
alter table public.chapters add column if not exists summary_en text;
alter table public.chapters add column if not exists updated_at timestamptz not null default now();
create table if not exists public.lesson_attachments (
  id uuid primary key default gen_random_uuid(), lesson_id uuid not null references public.lessons(id) on delete cascade,
  title_ar text not null, title_en text not null, storage_path text not null, mime_type text, file_size bigint,
  created_by uuid references public.profiles(id), created_at timestamptz not null default now()
);
create table if not exists public.lesson_notes (
  id uuid primary key default gen_random_uuid(), student_id uuid not null references public.profiles(id) on delete cascade,
  lesson_id uuid not null references public.lessons(id) on delete cascade, note text not null,
  updated_at timestamptz not null default now(), unique(student_id,lesson_id)
);
create table if not exists public.course_feedback (
  id uuid primary key default gen_random_uuid(), student_id uuid not null references public.profiles(id) on delete cascade,
  track_id uuid not null references public.learning_tracks(id), rating integer not null check(rating between 1 and 5),
  feedback text, created_at timestamptz not null default now(), unique(student_id,track_id)
);

-- Assessment metadata and attempts.
alter table public.exams add column if not exists description_ar text;
alter table public.exams add column if not exists description_en text;
alter table public.exams add column if not exists pass_mark numeric(5,2) not null default 60 check(pass_mark between 0 and 100);
alter table public.exams add column if not exists time_limit_minutes integer check(time_limit_minutes is null or time_limit_minutes between 1 and 600);
alter table public.exam_attempts add column if not exists attempt_number integer not null default 1;
alter table public.exam_attempts add column if not exists passed boolean generated always as (score >= 60) stored;
alter table public.exam_attempts add column if not exists max_score numeric(5,2) not null default 100;

-- More operational metadata.
alter table public.practical_assignments add column if not exists due_at timestamptz;
alter table public.practical_assignments add column if not exists rubric_ar text;
alter table public.practical_assignments add column if not exists rubric_en text;
alter table public.submissions add column if not exists updated_at timestamptz not null default now();
alter table public.submissions add column if not exists trainer_private_notes text;
alter table public.certificates add column if not exists certificate_number text unique;
alter table public.certificates add column if not exists revoked_at timestamptz;
alter table public.certificates add column if not exists issued_by uuid references public.profiles(id);
update public.certificates set certificate_number='CH-'||upper(substr(replace(id::text,'-',''),1,12)) where certificate_number is null;

-- Additional requests are explicitly separate from the student's approved primary track.
create unique index if not exists one_pending_additional_request on public.additional_track_requests(student_id) where status='pending';

-- Restrict learner direct writes to trusted RPC flows.
drop policy if exists "student manages own progress" on public.lesson_progress;
create policy "student reads own progress" on public.lesson_progress for select using(student_id=auth.uid() or public.is_admin() or exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=lesson_progress.student_id));
create policy "student writes own progress" on public.lesson_progress for insert with check(student_id=auth.uid() and exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_id and l.is_published and c.is_published and public.has_approved_track(c.track_id)));
create policy "student updates own progress" on public.lesson_progress for update using(student_id=auth.uid() and exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_id and public.has_approved_track(c.track_id))) with check(student_id=auth.uid());
create policy "admin manages lesson progress" on public.lesson_progress for all using(public.is_admin()) with check(public.is_admin());

-- Trainer can only review a submission for a student and track explicitly assigned to them.
drop policy if exists "trainer or admin evaluates" on public.submissions;
create policy "assigned trainer evaluates submissions" on public.submissions for update
using(public.is_admin() or exists(select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_trainer_for(submissions.student_id,a.track_id)))
with check(public.is_admin() or exists(select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_trainer_for(submissions.student_id,a.track_id)));

-- Trainers may read only assigned student profiles; admins can manage all.
drop policy if exists "profile read self or admin" on public.profiles;
create policy "profile self admin assigned trainer" on public.profiles for select
using(id=auth.uid() or public.is_admin() or exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=profiles.id));

-- Add RLS to newly-created tables.
alter table public.lesson_attachments enable row level security;
alter table public.lesson_notes enable row level security;
alter table public.course_feedback enable row level security;
create policy "lesson attachments visible with lesson" on public.lesson_attachments for select using(
 public.is_admin() or exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_id and l.is_published and c.is_published and public.has_approved_track(c.track_id))
);
create policy "admin manages lesson attachments" on public.lesson_attachments for all using(public.is_admin()) with check(public.is_admin());
create policy "student manages own lesson notes" on public.lesson_notes for all using(student_id=auth.uid() and (select role from public.profiles where id=auth.uid())='student' and exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_id and public.has_approved_track(c.track_id))) with check(student_id=auth.uid() and (select role from public.profiles where id=auth.uid())='student' and exists(select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=lesson_id and public.has_approved_track(c.track_id)));
create policy "student feedback own" on public.course_feedback for insert with check(student_id=auth.uid() and (select role from public.profiles where id=auth.uid())='student' and public.has_approved_track(track_id));
create policy "student reads own feedback admin" on public.course_feedback for select using(student_id=auth.uid() or public.is_admin());

-- Safe profile bootstrap trigger: never trusts client-supplied role.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 insert into public.profiles(id,full_name_ar,full_name_en,phone,role)
 values(new.id,coalesce(new.raw_user_meta_data->>'full_name_ar',new.raw_user_meta_data->>'full_name'),new.raw_user_meta_data->>'full_name_en',new.raw_user_meta_data->>'phone','student')
 on conflict(id) do nothing;
 return new;
end $$;

-- Prevent direct enrollment edits by students; request via controlled RPC.
drop policy if exists "student reads own enrollments" on public.enrollments;
create policy "enrollments visible to owner assigned trainer admin" on public.enrollments for select using(student_id=auth.uid() or public.is_admin() or public.is_trainer_for(student_id,track_id));
drop policy if exists "admin updates enrollments" on public.enrollments;
create policy "admin updates enrollments" on public.enrollments for update using(public.is_admin()) with check(public.is_admin());

create or replace function public.request_additional_track(target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_id uuid; primary_track uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select track_id into primary_track from public.enrollments where student_id=auth.uid() and status='approved' order by reviewed_at desc nulls last limit 1;
 if primary_track is null then raise exception 'An approved primary track is required first'; end if;
 if target_track=primary_track then raise exception 'This track is already approved'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then raise exception 'Track is not available'; end if;
 insert into public.additional_track_requests(student_id,track_id,status) values(auth.uid(),target_track,'pending') returning id into new_id;
 return new_id;
end $$;
revoke all on function public.request_additional_track(uuid) from public;
grant execute on function public.request_additional_track(uuid) to authenticated;

create or replace function public.review_additional_track(request_id uuid, decision public.application_status)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare req public.additional_track_requests;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if decision not in ('approved','rejected') then raise exception 'Invalid decision'; end if;
 select * into req from public.additional_track_requests where id=request_id for update;
 if req.id is null or req.status <> 'pending' then raise exception 'Request not found or already reviewed'; end if;
 update public.additional_track_requests set status=decision,reviewed_by=auth.uid(),reviewed_at=now() where id=request_id;
 if decision='approved' then
   insert into public.enrollments(student_id,track_id,status,payment_status,reviewed_by,reviewed_at)
   values(req.student_id,req.track_id,'approved','unpaid',auth.uid(),now()) on conflict(student_id,track_id) do update set status='approved',reviewed_by=auth.uid(),reviewed_at=now();
 end if;
end $$;
revoke all on function public.review_additional_track(uuid,public.application_status) from public;
grant execute on function public.review_additional_track(uuid,public.application_status) to authenticated;

-- Progress RPC checks the exact lesson and enrollment before marking complete.
create or replace function public.mark_lesson_complete(target_lesson uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare track_id_value uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select c.track_id into track_id_value from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=target_lesson and l.is_published and c.is_published;
 if track_id_value is null or not public.has_approved_track(track_id_value) then raise exception 'Lesson is not available'; end if;
 insert into public.lesson_progress(student_id,lesson_id,completed_at) values(auth.uid(),target_lesson,now()) on conflict(student_id,lesson_id) do update set completed_at=excluded.completed_at;
end $$;
revoke all on function public.mark_lesson_complete(uuid) from public;
grant execute on function public.mark_lesson_complete(uuid) to authenticated;

-- Certificate issue: only admin can issue, and only when all published lessons and required practical work are complete.
create or replace function public.issue_certificate(target_student uuid,target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_certificate uuid; total_lessons integer; done_lessons integer;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if not exists(select 1 from public.enrollments where student_id=target_student and track_id=target_track and status='approved') then raise exception 'Student is not approved for this track'; end if;
 select count(*) into total_lessons from public.lessons l join public.chapters c on c.id=l.chapter_id where c.track_id=target_track and c.is_published and l.is_published;
 select count(*) into done_lessons from public.lesson_progress p join public.lessons l on l.id=p.lesson_id join public.chapters c on c.id=l.chapter_id where p.student_id=target_student and c.track_id=target_track and c.is_published and l.is_published and p.completed_at is not null;
 if total_lessons=0 or total_lessons<>done_lessons then raise exception 'All published lessons must be completed'; end if;
 if exists(select 1 from public.practical_assignments a where a.track_id=target_track and a.is_published and not exists(select 1 from public.submissions s where s.assignment_id=a.id and s.student_id=target_student and s.status='graded' and coalesce(s.score,0)>=60)) then raise exception 'All required practical assignments must be passed'; end if;
 insert into public.certificates(student_id,track_id,issued_by) values(target_student,target_track,auth.uid()) returning id into new_certificate;
 return new_certificate;
end $$;
revoke all on function public.issue_certificate(uuid,uuid) from public;
grant execute on function public.issue_certificate(uuid,uuid) to authenticated;

-- Public verification reveals only certificate validity and display-safe fields.
create or replace function public.verify_certificate(code text)
returns table(is_valid boolean, certificate_number text, student_name_ar text, student_name_en text, track_title_ar text, track_title_en text, issued_at timestamptz)
language sql stable security definer set search_path=public,pg_temp as $$
 select (c.revoked_at is null),c.certificate_number,coalesce(p.full_name_ar,p.full_name_en,'Student'),coalesce(p.full_name_en,p.full_name_ar,'Student'),t.title_ar,t.title_en,c.issued_at
 from public.certificates c join public.profiles p on p.id=c.student_id join public.learning_tracks t on t.id=c.track_id
 where c.verification_code=code or c.certificate_number=code limit 1
$$;
revoke all on function public.verify_certificate(text) from public;
grant execute on function public.verify_certificate(text) to anon,authenticated;

-- Audit trigger for administrative changes to sensitive tables.
create or replace function public.write_admin_audit()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and (public.is_admin() or (select role from public.profiles where id=auth.uid())='trainer') then
   insert into public.audit_log(actor_id,action,target_table,target_id,details)
   values(auth.uid(),lower(tg_op),tg_table_name,coalesce(to_jsonb(new)->>'id',to_jsonb(old)->>'id'),jsonb_build_object('at',now()));
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
do $$ declare tab text; begin
 foreach tab in array array['learning_tracks','enrollments','chapters','lessons','exams','exam_questions','practical_assignments','trainer_assignments','certificates','submissions','additional_track_requests','profiles'] loop
  execute format('drop trigger if exists audit_%I on public.%I',tab,tab);
  execute format('create trigger audit_%I after insert or update or delete on public.%I for each row execute function public.write_admin_audit()',tab,tab);
 end loop;
end $$;

-- Audit log is readable only by administrators and never directly writable by clients.
drop policy if exists "admin reads audit log" on public.audit_log;
create policy "admin reads audit log" on public.audit_log for select using(public.is_admin());
create policy "no client audit writes" on public.audit_log for insert with check(false);

-- Private storage bucket. Existing bucket settings are normalized to private.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('academy-private','academy-private',false,52428800,array['image/jpeg','image/png','image/webp','application/pdf','video/mp4'])
on conflict(id) do update set public=false,file_size_limit=52428800,allowed_mime_types=excluded.allowed_mime_types;
create policy "student reads own private files" on storage.objects for select to authenticated
using(bucket_id='academy-private' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "student uploads own private files" on storage.objects for insert to authenticated
with check(bucket_id='academy-private' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "assigned trainers read student files" on storage.objects for select to authenticated
using(bucket_id='academy-private' and exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=((storage.foldername(name))[1])::uuid and ta.track_id=((storage.foldername(name))[2])::uuid));
create policy "admin accesses academy files" on storage.objects for all to authenticated
using(bucket_id='academy-private' and public.is_admin()) with check(bucket_id='academy-private' and public.is_admin());

-- Public catalog can be read only for published tracks. No anonymous writes.
-- Do not add a hard-coded admin. Bootstrap the first admin manually in SQL after creating the account:
-- update public.profiles set role='admin' where id=(select id from auth.users where email='YOUR_LOGIN_EMAIL');

-- Final write-path hardening: students cannot manufacture progress or alter submitted work.
drop policy if exists "student writes own progress" on public.lesson_progress;
drop policy if exists "student updates own progress" on public.lesson_progress;
create or replace function public.request_track(target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then raise exception 'Track is not available'; end if;
 if exists(select 1 from public.enrollments where student_id=auth.uid() and status in ('pending','approved')) then
  raise exception 'Only one primary track request is allowed. Contact the academy for an additional track.';
 end if;
 insert into public.enrollments(student_id,track_id,status,payment_status) values(auth.uid(),target_track,'pending','unpaid') on conflict(student_id,track_id) do update set status='pending',payment_status='unpaid',reviewed_by=null,reviewed_at=null,created_at=now() returning id into new_id;
 return new_id;
end $$;
revoke all on function public.request_track(uuid) from public;
grant execute on function public.request_track(uuid) to authenticated;

create or replace function public.guard_submission_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare target_track uuid;
begin
 if tg_op='INSERT' then
  select track_id into target_track from public.practical_assignments where id=new.assignment_id and is_published;
  if auth.uid() is null or new.student_id<>auth.uid() or target_track is null or not public.has_approved_track(target_track) then raise exception 'Submission is not allowed'; end if;
  if new.private_file_path is not null and split_part(new.private_file_path,'/',1)<>auth.uid()::text then raise exception 'File path must belong to the student'; end if;
  new.status:='submitted';new.score:=null;new.trainer_feedback:=null;new.trainer_private_notes:=null;new.reviewed_by:=null;new.submitted_at:=now();
  return new;
 end if;
 if public.is_admin() then return new; end if;
 select track_id into target_track from public.practical_assignments where id=old.assignment_id;
 if not public.is_trainer_for(old.student_id,target_track) then raise exception 'Assigned trainer access required'; end if;
 if new.student_id is distinct from old.student_id or new.assignment_id is distinct from old.assignment_id or new.private_file_path is distinct from old.private_file_path or new.notes is distinct from old.notes or new.submitted_at is distinct from old.submitted_at then
  raise exception 'Trainer cannot change submission ownership or original evidence';
 end if;
 if new.score is not null and (new.score<0 or new.score>100) then raise exception 'Score must be between 0 and 100'; end if;
 if new.status='graded' and new.score is null then raise exception 'A score is required before grading'; end if;
 new.updated_at:=now();
 return new;
end $$;
drop trigger if exists guard_submission_write_trigger on public.submissions;
create trigger guard_submission_write_trigger before insert or update on public.submissions for each row execute function public.guard_submission_write();

create or replace function public.guard_additional_track_request()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' or new.student_id<>auth.uid() or new.status<>'pending' then raise exception 'Invalid additional-track request'; end if;
 if not exists(select 1 from public.enrollments e where e.student_id=auth.uid() and e.track_id<>new.track_id and e.status='approved') then raise exception 'An approved primary track is required'; end if;
 if not exists(select 1 from public.learning_tracks where id=new.track_id and is_published) then raise exception 'Track is not available'; end if;
 return new;
end $$;
drop trigger if exists guard_additional_track_request_trigger on public.additional_track_requests;
create trigger guard_additional_track_request_trigger before insert on public.additional_track_requests for each row execute function public.guard_additional_track_request();

-- Ensure a lesson progress row can only be written by the trusted completion RPC or admin.
-- Storage object names for student uploads must follow: <student-uuid>/<track-uuid>/<filename>.

-- Exam rules: configurable attempt limits and the actual per-exam pass threshold.
alter table public.exams add column if not exists max_attempts integer not null default 3 check(max_attempts between 1 and 20);
alter table public.exam_attempts drop column if exists passed;
alter table public.exam_attempts add column passed boolean not null default false;
drop function if exists public.submit_exam(uuid,jsonb);
create or replace function public.submit_exam(target_exam uuid, submitted_answers jsonb)
returns table(attempt_id uuid, earned_score numeric, did_pass boolean, attempt_no integer)
language plpgsql security definer set search_path=public,pg_temp as $$
declare exam_track uuid; threshold numeric; allowed_attempts integer; total_count integer; correct_count integer; new_attempt uuid; next_attempt integer; final_score numeric;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if jsonb_typeof(coalesce(submitted_answers,'{}'::jsonb))<>'object' then raise exception 'Answers must be an object'; end if;
 select track_id,pass_mark,max_attempts into exam_track,threshold,allowed_attempts from public.exams where id=target_exam and is_published;
 if exam_track is null or not public.has_approved_track(exam_track) then raise exception 'Exam is not available for this account'; end if;
 select count(*) into next_attempt from public.exam_attempts where exam_id=target_exam and student_id=auth.uid();
 if next_attempt>=allowed_attempts then raise exception 'Maximum number of attempts reached'; end if;
 select count(*),count(*) filter(where submitted_answers->>(q.id::text)=q.answer_key->>'correct_option')
 into total_count,correct_count from public.exam_questions q where q.exam_id=target_exam;
 if total_count=0 then raise exception 'Exam has no questions'; end if;
 if exists(select 1 from jsonb_object_keys(coalesce(submitted_answers,'{}'::jsonb)) as keys(question_key) where not exists(select 1 from public.exam_questions q where q.exam_id=target_exam and q.id::text=keys.question_key)) then raise exception 'Answer contains an unknown question'; end if;
 final_score:=round((correct_count::numeric/total_count::numeric)*100,2);
 insert into public.exam_attempts(exam_id,student_id,answers,score,passed,attempt_number,max_score)
 values(target_exam,auth.uid(),coalesce(submitted_answers,'{}'::jsonb),final_score,final_score>=threshold,next_attempt+1,100)
 returning id,score,passed,attempt_number into new_attempt,earned_score,did_pass,attempt_no;
 attempt_id:=new_attempt;return next;
end $$;
revoke all on function public.submit_exam(uuid,jsonb) from public;
grant execute on function public.submit_exam(uuid,jsonb) to authenticated;

-- Seed the 27 chapter shells only; actual lesson titles and content remain unpublished drafts.
do $$ declare t record; i integer; begin
 for t in select id,code,chapter_count from public.learning_tracks loop
  for i in 1..t.chapter_count loop
   insert into public.chapters(track_id,title_ar,title_en,sort_order,is_published,summary_ar,summary_en)
   values(t.id,format('الفصل %s — قيد إعداد المحتوى',lpad(i::text,2,'0')),format('Chapter %s — Content in preparation',lpad(i::text,2,'0')),i,false,'لم يتم اعتماد المحتوى التعليمي لهذا الفصل بعد.','Educational content for this chapter has not yet been approved.')
   on conflict(track_id,sort_order) do nothing;
  end loop;
 end loop;
end $$;

-- Timed exam lifecycle. Attempts begin on the server, not when the browser renders questions.
alter table public.exam_attempts add column if not exists started_at timestamptz not null default now();
alter table public.exam_attempts alter column submitted_at drop not null;
create or replace function public.start_exam(target_exam uuid)
returns table(attempt_id uuid, attempt_no integer, expires_at timestamptz)
language plpgsql security definer set search_path=public,pg_temp as $$
declare track_value uuid; limit_value integer; time_value integer; used_count integer; new_id uuid; expiry timestamptz; existing_no integer; existing_started timestamptz;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 perform pg_advisory_xact_lock(hashtext(auth.uid()::text),hashtext(target_exam::text));
 select track_id,max_attempts,time_limit_minutes into track_value,limit_value,time_value from public.exams where id=target_exam and is_published;
 if track_value is null or not public.has_approved_track(track_value) then raise exception 'Exam is not available'; end if;
 select id,attempt_number,started_at into new_id,existing_no,existing_started from public.exam_attempts where exam_id=target_exam and student_id=auth.uid() and submitted_at is null and (time_value is null or started_at+make_interval(mins=>time_value)>now()) order by started_at desc limit 1;
 if new_id is not null then
  expiry:=case when time_value is null then null else existing_started+make_interval(mins=>time_value) end;
  return query select new_id,existing_no,expiry; return;
 end if;
 select count(*) into used_count from public.exam_attempts where exam_id=target_exam and student_id=auth.uid();
 if used_count>=limit_value then raise exception 'Maximum number of attempts reached'; end if;
 insert into public.exam_attempts(exam_id,student_id,answers,attempt_number,started_at,submitted_at)
 values(target_exam,auth.uid(),'{}'::jsonb,used_count+1,now(),null) returning id into new_id;
 expiry:=case when time_value is null then null else now()+make_interval(mins=>time_value) end;
 return query select new_id,used_count+1,expiry;
end $$;
revoke all on function public.start_exam(uuid) from public;
grant execute on function public.start_exam(uuid) to authenticated;

create or replace function public.submit_exam(target_exam uuid, submitted_answers jsonb)
returns table(attempt_id uuid, earned_score numeric, did_pass boolean, attempt_no integer)
language plpgsql security definer set search_path=public,pg_temp as $$
declare exam_track uuid; threshold numeric; allowed_attempts integer; time_value integer; total_count integer; correct_count integer; new_attempt uuid; next_attempt integer; final_score numeric; started timestamptz;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 if jsonb_typeof(coalesce(submitted_answers,'{}'::jsonb))<>'object' then raise exception 'Answers must be an object'; end if;
 select track_id,pass_mark,max_attempts,time_limit_minutes into exam_track,threshold,allowed_attempts,time_value from public.exams where id=target_exam and is_published;
 if exam_track is null or not public.has_approved_track(exam_track) then raise exception 'Exam is not available for this account'; end if;
 select id,attempt_number,started_at into new_attempt,next_attempt,started from public.exam_attempts where exam_id=target_exam and student_id=auth.uid() and submitted_at is null order by started_at desc limit 1 for update;
 if new_attempt is null then raise exception 'Start the exam before submitting answers'; end if;
 if time_value is not null and now()>started+make_interval(mins=>time_value) then raise exception 'Exam time has expired'; end if;
 select count(*),count(*) filter(where submitted_answers->>(q.id::text)=q.answer_key->>'correct_option') into total_count,correct_count from public.exam_questions q where q.exam_id=target_exam;
 if total_count=0 then raise exception 'Exam has no questions'; end if;
 if exists(select 1 from jsonb_object_keys(coalesce(submitted_answers,'{}'::jsonb)) as keys(question_key) where not exists(select 1 from public.exam_questions q where q.exam_id=target_exam and q.id::text=keys.question_key)) then raise exception 'Answer contains an unknown question'; end if;
 final_score:=round((correct_count::numeric/total_count::numeric)*100,2);
 update public.exam_attempts set answers=coalesce(submitted_answers,'{}'::jsonb),score=final_score,passed=final_score>=threshold,submitted_at=now(),max_score=100 where id=new_attempt;
 attempt_id:=new_attempt;earned_score:=final_score;did_pass:=final_score>=threshold;attempt_no:=next_attempt;return next;
end $$;
revoke all on function public.submit_exam(uuid,jsonb) from public;
grant execute on function public.submit_exam(uuid,jsonb) to authenticated;

-- Correct trainer visibility to be scoped by the assigned track, not merely by student identity.
drop policy if exists "submission owner trainer admin read" on public.submissions;
create policy "submission owner assigned trainer admin read" on public.submissions for select
using(student_id=auth.uid() or public.is_admin() or exists(
 select 1 from public.practical_assignments a where a.id=submissions.assignment_id and public.is_trainer_for(submissions.student_id,a.track_id)
));
drop policy if exists "approved track assignments visible" on public.practical_assignments;
create policy "approved track assignments visible" on public.practical_assignments for select
using(public.is_admin() or (is_published and public.has_approved_track(track_id)) or exists(select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.track_id=practical_assignments.track_id));
drop policy if exists "system inserts audit log" on public.audit_log;

-- Tighten the private file path to the exact student and track.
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
 if not public.is_trainer_for(old.student_id,target_track) then raise exception 'Assigned trainer access required'; end if;
 if new.student_id is distinct from old.student_id or new.assignment_id is distinct from old.assignment_id or new.private_file_path is distinct from old.private_file_path or new.notes is distinct from old.notes or new.submitted_at is distinct from old.submitted_at then raise exception 'Trainer cannot change submission ownership or original evidence'; end if;
 if new.score is not null and (new.score<0 or new.score>100) then raise exception 'Score must be between 0 and 100'; end if;
 if new.status='graded' and new.score is null then raise exception 'A score is required before grading'; end if;
 new.updated_at:=now();return new;
end $$;

-- Certificate requires a passing result in every published theory exam as well.
create or replace function public.issue_certificate(target_student uuid,target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_certificate uuid; total_lessons integer; done_lessons integer;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if not exists(select 1 from public.enrollments where student_id=target_student and track_id=target_track and status='approved') then raise exception 'Student is not approved for this track'; end if;
 select count(*) into total_lessons from public.lessons l join public.chapters c on c.id=l.chapter_id where c.track_id=target_track and c.is_published and l.is_published;
 select count(*) into done_lessons from public.lesson_progress p join public.lessons l on l.id=p.lesson_id join public.chapters c on c.id=l.chapter_id where p.student_id=target_student and c.track_id=target_track and c.is_published and l.is_published and p.completed_at is not null;
 if total_lessons=0 or total_lessons<>done_lessons then raise exception 'All published lessons must be completed'; end if;
 if exists(select 1 from public.practical_assignments a where a.track_id=target_track and a.is_published and not exists(select 1 from public.submissions s where s.assignment_id=a.id and s.student_id=target_student and s.status='graded' and coalesce(s.score,0)>=60)) then raise exception 'All required practical assignments must be passed'; end if;
 if exists(select 1 from public.exams e where e.track_id=target_track and e.is_published and not exists(select 1 from public.exam_attempts x where x.exam_id=e.id and x.student_id=target_student and x.passed=true)) then raise exception 'All published theory exams must be passed'; end if;
 insert into public.certificates(student_id,track_id,issued_by) values(target_student,target_track,auth.uid()) returning id into new_certificate;
 return new_certificate;
end $$;
revoke all on function public.issue_certificate(uuid,uuid) from public;
grant execute on function public.issue_certificate(uuid,uuid) to authenticated;

-- Admin uploads lesson assets under lessons/<lesson-uuid>/...; approved students may read only published lesson assets.
create policy "approved students read lesson assets" on storage.objects for select to authenticated
using(bucket_id='academy-private' and (storage.foldername(name))[1]='lessons' and exists(
 select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id
 where l.id=((storage.foldername(name))[2])::uuid and l.is_published and c.is_published and public.has_approved_track(c.track_id)
));

-- Keep chapter_count synchronized with actual chapter records.
create or replace function public.sync_track_chapter_count()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare affected_track uuid;
begin
 affected_track:=case when tg_op='DELETE' then old.track_id else new.track_id end;
 update public.learning_tracks set chapter_count=(select count(*) from public.chapters where track_id=affected_track) where id=affected_track;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
drop trigger if exists sync_track_chapter_count_trigger on public.chapters;
create trigger sync_track_chapter_count_trigger after insert or delete on public.chapters for each row execute function public.sync_track_chapter_count();

alter table public.certificates alter column certificate_number set default ('CH-'||upper(substr(encode(gen_random_bytes(8),'hex'),1,12)));

create or replace function public.guard_trainer_assignment()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if not exists(select 1 from public.profiles where id=new.trainer_id and role='trainer') then raise exception 'Selected account is not a trainer'; end if;
 if not exists(select 1 from public.profiles where id=new.student_id and role='student') then raise exception 'Selected account is not a student'; end if;
 if not exists(select 1 from public.enrollments where student_id=new.student_id and track_id=new.track_id and status='approved') then raise exception 'Student must be approved for the assigned track'; end if;
 return new;
end $$;
drop trigger if exists guard_trainer_assignment_trigger on public.trainer_assignments;
create trigger guard_trainer_assignment_trigger before insert or update on public.trainer_assignments for each row execute function public.guard_trainer_assignment();

-- Role checks on learner-only RPCs prevent trainers/admins from using learner actions.
create or replace function public.request_track(target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_id uuid;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then raise exception 'Track is not available'; end if;
 if exists(select 1 from public.enrollments where student_id=auth.uid() and status in ('pending','approved')) then raise exception 'Only one primary track request is allowed. Contact the academy for an additional track.'; end if;
 insert into public.enrollments(student_id,track_id,status,payment_status) values(auth.uid(),target_track,'pending','unpaid') on conflict(student_id,track_id) do update set status='pending',payment_status='unpaid',reviewed_by=null,reviewed_at=null,created_at=now() returning id into new_id;
 return new_id;
end $$;
revoke all on function public.request_track(uuid) from public;
grant execute on function public.request_track(uuid) to authenticated;

create or replace function public.request_additional_track(target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_id uuid; primary_track uuid;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 select track_id into primary_track from public.enrollments where student_id=auth.uid() and status='approved' order by reviewed_at desc nulls last limit 1;
 if primary_track is null then raise exception 'An approved primary track is required first'; end if;
 if exists(select 1 from public.enrollments where student_id=auth.uid() and track_id=target_track and status='approved') then raise exception 'This track is already approved'; end if;
 if not exists(select 1 from public.learning_tracks where id=target_track and is_published) then raise exception 'Track is not available'; end if;
 insert into public.additional_track_requests(student_id,track_id,status) values(auth.uid(),target_track,'pending') returning id into new_id;
 return new_id;
end $$;
revoke all on function public.request_additional_track(uuid) from public;
grant execute on function public.request_additional_track(uuid) to authenticated;

create or replace function public.mark_lesson_complete(target_lesson uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare track_id_value uuid;
begin
 if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' then raise exception 'Student account required'; end if;
 select c.track_id into track_id_value from public.lessons l join public.chapters c on c.id=l.chapter_id where l.id=target_lesson and l.is_published and c.is_published;
 if track_id_value is null or not public.has_approved_track(track_id_value) then raise exception 'Lesson is not available'; end if;
 insert into public.lesson_progress(student_id,lesson_id,completed_at) values(auth.uid(),target_lesson,now()) on conflict(student_id,lesson_id) do update set completed_at=excluded.completed_at;
end $$;
revoke all on function public.mark_lesson_complete(uuid) from public;
grant execute on function public.mark_lesson_complete(uuid) to authenticated;

create or replace function public.get_exam_questions(target_exam uuid)
returns table(question_id uuid,prompt_ar text,prompt_en text,options jsonb,sort_order integer)
language sql stable security definer set search_path=public,pg_temp as $$
 select q.id,q.prompt_ar,q.prompt_en,q.options,q.sort_order from public.exam_questions q join public.exams e on e.id=q.exam_id
 where q.exam_id=target_exam and e.is_published and public.has_approved_track(e.track_id)
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='student')
 and exists(select 1 from public.exam_attempts a where a.exam_id=target_exam and a.student_id=auth.uid() and a.submitted_at is null and (e.time_limit_minutes is null or a.started_at+make_interval(mins=>e.time_limit_minutes)>now()))
 order by q.sort_order
$$;
revoke all on function public.get_exam_questions(uuid) from public;
grant execute on function public.get_exam_questions(uuid) to authenticated;

-- Bind trainer evaluation attribution to the signed-in trainer.
create or replace function public.guard_submission_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare target_track uuid;
begin
 if tg_op='INSERT' then
  select track_id into target_track from public.practical_assignments where id=new.assignment_id and is_published;
  if auth.uid() is null or (select role from public.profiles where id=auth.uid())<>'student' or new.student_id<>auth.uid() or target_track is null or not public.has_approved_track(target_track) then raise exception 'Submission is not allowed'; end if;
  if new.private_file_path is not null and (split_part(new.private_file_path,'/',1)<>auth.uid()::text or split_part(new.private_file_path,'/',2)<>target_track::text) then raise exception 'File path must belong to the student and approved track'; end if;
  new.status:='submitted';new.score:=null;new.trainer_feedback:=null;new.trainer_private_notes:=null;new.reviewed_by:=null;new.submitted_at:=now();return new;
 end if;
 if public.is_admin() then return new; end if;
 select track_id into target_track from public.practical_assignments where id=old.assignment_id;
 if not public.is_trainer_for(old.student_id,target_track) then raise exception 'Assigned trainer access required'; end if;
 if new.student_id is distinct from old.student_id or new.assignment_id is distinct from old.assignment_id or new.private_file_path is distinct from old.private_file_path or new.notes is distinct from old.notes or new.submitted_at is distinct from old.submitted_at then raise exception 'Trainer cannot change submission ownership or original evidence'; end if;
 if new.score is not null and (new.score<0 or new.score>100) then raise exception 'Score must be between 0 and 100'; end if;
 if new.status='graded' and new.score is null then raise exception 'A score is required before grading'; end if;
 new.reviewed_by:=auth.uid();new.updated_at:=now();return new;
end $$;

-- Concurrency guards: one pending primary application per student and one live attempt per exam.
create unique index if not exists one_pending_primary_application_per_student on public.enrollments(student_id) where status='pending';
create unique index if not exists one_certificate_per_student_track on public.certificates(student_id,track_id);

-- Publication gates: incomplete courses and empty assessments cannot be exposed to learners.
create or replace function public.guard_track_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare total_chapters integer; ready_chapters integer;
begin
 if new.is_published and (tg_op='INSERT' or old.is_published is distinct from new.is_published) then
  select count(*),count(*) filter(where c.is_published and exists(select 1 from public.lessons l where l.chapter_id=c.id and l.is_published and coalesce(nullif(trim(l.body_ar),''),nullif(trim(l.body_en),'')) is not null)) into total_chapters,ready_chapters from public.chapters c where c.track_id=new.id;
  if total_chapters<>new.chapter_count or ready_chapters<>new.chapter_count then raise exception 'Every chapter must be published and contain at least one published lesson before publishing the track'; end if;
 end if;
 return new;
end $$;
drop trigger if exists guard_track_publish_trigger on public.learning_tracks;
create trigger guard_track_publish_trigger before insert or update of is_published on public.learning_tracks for each row execute function public.guard_track_publish();

create or replace function public.guard_lesson_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare chapter_is_published boolean;
begin
 if new.is_published then
  select is_published into chapter_is_published from public.chapters where id=new.chapter_id;
  if not coalesce(chapter_is_published,false) then raise exception 'Publish the chapter before publishing its lessons'; end if;
  if coalesce(nullif(trim(new.body_ar),''),nullif(trim(new.body_en),'')) is null then raise exception 'Lesson explanation is required before publishing'; end if;
  if coalesce(nullif(trim(new.safety_ar),''),nullif(trim(new.safety_en),'')) is null then raise exception 'Safety and sanitation guidance is required before publishing'; end if;
 end if;
 return new;
end $$;
drop trigger if exists guard_lesson_publish_trigger on public.lessons;
create trigger guard_lesson_publish_trigger before insert or update of is_published,chapter_id,body_ar,body_en,safety_ar,safety_en on public.lessons for each row execute function public.guard_lesson_publish();

create or replace function public.guard_exam_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.is_published and (select count(*) from public.exam_questions where exam_id=new.id)<1 then raise exception 'Add at least one question before publishing an exam'; end if;
 return new;
end $$;
drop trigger if exists guard_exam_publish_trigger on public.exams;
create trigger guard_exam_publish_trigger before insert or update of is_published on public.exams for each row execute function public.guard_exam_publish();

create or replace function public.guard_assignment_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.is_published and (coalesce(nullif(trim(new.instructions_ar),''),nullif(trim(new.instructions_en),'')) is null) then raise exception 'Assignment instructions are required before publishing'; end if;
 return new;
end $$;
drop trigger if exists guard_assignment_publish_trigger on public.practical_assignments;
create trigger guard_assignment_publish_trigger before insert or update of is_published on public.practical_assignments for each row execute function public.guard_assignment_publish();

create or replace function public.revoke_certificate(target_certificate uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 update public.certificates set revoked_at=coalesce(revoked_at,now()) where id=target_certificate;
 if not found then raise exception 'Certificate not found'; end if;
end $$;
revoke all on function public.revoke_certificate(uuid) from public;
grant execute on function public.revoke_certificate(uuid) to authenticated;

-- Prevent the academy from accidentally losing its final administrator.
create or replace function public.guard_profile_update()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.id<>old.id then raise exception 'Profile identity cannot be changed'; end if;
 if new.role is distinct from old.role and not public.is_admin() then raise exception 'Only an administrator can change roles'; end if;
 if old.role='admin' and new.role<>'admin' and (select count(*) from public.profiles where role='admin')<=1 then raise exception 'At least one administrator account must remain'; end if;
 if not public.is_admin() and (new.phone is distinct from old.phone or new.full_name_ar is distinct from old.full_name_ar or new.full_name_en is distinct from old.full_name_en or new.avatar_path is distinct from old.avatar_path) and old.id<>auth.uid() then raise exception 'Not allowed'; end if;
 new.updated_at:=now();return new;
end $$;

create or replace function public.write_admin_audit()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and (public.is_admin() or (tg_table_name='profiles' and to_jsonb(old)->>'role'='admin')) then
  insert into public.audit_log(actor_id,action,target_table,target_id,details)
  values(auth.uid(),lower(tg_op),tg_table_name,coalesce(to_jsonb(new)->>'id',to_jsonb(old)->>'id'),jsonb_build_object('at',now()));
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;

alter table public.practical_assignments add column if not exists pass_mark numeric(5,2) not null default 60 check(pass_mark between 0 and 100);
create or replace function public.issue_certificate(target_student uuid,target_track uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare new_certificate uuid; total_lessons integer; done_lessons integer;
begin
 if not public.is_admin() then raise exception 'Administrator access required'; end if;
 if not exists(select 1 from public.enrollments where student_id=target_student and track_id=target_track and status='approved') then raise exception 'Student is not approved for this track'; end if;
 select count(*) into total_lessons from public.lessons l join public.chapters c on c.id=l.chapter_id where c.track_id=target_track and c.is_published and l.is_published;
 select count(*) into done_lessons from public.lesson_progress p join public.lessons l on l.id=p.lesson_id join public.chapters c on c.id=l.chapter_id where p.student_id=target_student and c.track_id=target_track and c.is_published and l.is_published and p.completed_at is not null;
 if total_lessons=0 or total_lessons<>done_lessons then raise exception 'All published lessons must be completed'; end if;
 if exists(select 1 from public.practical_assignments a where a.track_id=target_track and a.is_published and not exists(select 1 from public.submissions s where s.assignment_id=a.id and s.student_id=target_student and s.status='graded' and coalesce(s.score,0)>=a.pass_mark)) then raise exception 'All required practical assignments must be passed'; end if;
 if exists(select 1 from public.exams e where e.track_id=target_track and e.is_published and not exists(select 1 from public.exam_attempts x where x.exam_id=e.id and x.student_id=target_student and x.passed=true)) then raise exception 'All published theory exams must be passed'; end if;
 insert into public.certificates(student_id,track_id,issued_by) values(target_student,target_track,auth.uid()) returning id into new_certificate;
 return new_certificate;
end $$;
revoke all on function public.issue_certificate(uuid,uuid) from public;
grant execute on function public.issue_certificate(uuid,uuid) to authenticated;

create or replace function public.guard_exam_question()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare correct_key text;
begin
 if coalesce(trim(new.prompt_ar),'')='' or coalesce(trim(new.prompt_en),'')='' then raise exception 'Question text is required in Arabic and English'; end if;
 if jsonb_typeof(new.options)<>'object' then raise exception 'Question options must be a JSON object'; end if;
 correct_key:=new.answer_key->>'correct_option';
 if correct_key is null or not (new.options ? correct_key) then raise exception 'Correct option key must exist in the options object'; end if;
 if new.sort_order<1 then raise exception 'Question order must be positive'; end if;
 return new;
end $$;
drop trigger if exists guard_exam_question_trigger on public.exam_questions;
create trigger guard_exam_question_trigger before insert or update on public.exam_questions for each row execute function public.guard_exam_question();

create or replace function public.guard_track_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare total_chapters integer; ready_chapters integer;
begin
 if new.is_published and (tg_op='INSERT' or old.is_published is distinct from new.is_published) then
  if new.price is null then raise exception 'Set the track price before publishing'; end if;
  select count(*),count(*) filter(where c.is_published and exists(select 1 from public.lessons l where l.chapter_id=c.id and l.is_published and coalesce(nullif(trim(l.body_ar),''),nullif(trim(l.body_en),'')) is not null)) into total_chapters,ready_chapters from public.chapters c where c.track_id=new.id;
  if total_chapters<>new.chapter_count or ready_chapters<>new.chapter_count then raise exception 'Every chapter must be published and contain at least one published lesson before publishing the track'; end if;
 end if;
 return new;
end $$;

create or replace function public.guard_exam_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.is_published then
  if not exists(select 1 from public.learning_tracks where id=new.track_id and is_published) then raise exception 'Publish the learning track before publishing its exam'; end if;
  if (select count(*) from public.exam_questions where exam_id=new.id)<1 then raise exception 'Add at least one question before publishing an exam'; end if;
 end if;
 return new;
end $$;

create or replace function public.guard_assignment_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.is_published then
  if not exists(select 1 from public.learning_tracks where id=new.track_id and is_published) then raise exception 'Publish the learning track before publishing its assignment'; end if;
  if coalesce(nullif(trim(new.instructions_ar),''),nullif(trim(new.instructions_en),'')) is null then raise exception 'Assignment instructions are required before publishing'; end if;
 end if;
 return new;
end $$;

-- Keep live tracks consistent when published curriculum is changed later.
create or replace function public.sync_track_chapter_count()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare affected_track uuid;
begin
 affected_track:=case when tg_op='DELETE' then old.track_id else new.track_id end;
 update public.learning_tracks
 set chapter_count=(select count(*) from public.chapters where track_id=affected_track),
     is_published=case when tg_op in ('INSERT','DELETE') or (tg_op='UPDATE' and old.is_published and not new.is_published) then false else is_published end
 where id=affected_track;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
drop trigger if exists sync_track_chapter_count_trigger on public.chapters;
create trigger sync_track_chapter_count_trigger after insert or delete or update of is_published on public.chapters for each row execute function public.sync_track_chapter_count();

create or replace function public.unpublish_track_if_chapter_empty()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare old_chapter uuid; new_chapter uuid; old_track uuid; new_track uuid;
begin
 if tg_op<>'INSERT' then old_chapter:=old.chapter_id;select track_id into old_track from public.chapters where id=old_chapter; end if;
 if tg_op<>'DELETE' then new_chapter:=new.chapter_id;select track_id into new_track from public.chapters where id=new_chapter; end if;
 if old_chapter is not null and old_track is not null and not exists(select 1 from public.lessons where chapter_id=old_chapter and is_published) then update public.learning_tracks set is_published=false where id=old_track; end if;
 if new_chapter is not null and new_track is not null and not exists(select 1 from public.lessons where chapter_id=new_chapter and is_published) then update public.learning_tracks set is_published=false where id=new_track; end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
drop trigger if exists unpublish_track_if_chapter_empty_trigger on public.lessons;
create trigger unpublish_track_if_chapter_empty_trigger after delete or update of chapter_id,is_published on public.lessons for each row execute function public.unpublish_track_if_chapter_empty();

create or replace function public.guard_track_price()
returns trigger language plpgsql as $$
begin
 if new.is_published and new.price is null then raise exception 'A published track must have a configured price'; end if;
 return new;
end $$;
drop trigger if exists guard_track_price_trigger on public.learning_tracks;
create trigger guard_track_price_trigger before insert or update of price,is_published on public.learning_tracks for each row execute function public.guard_track_price();

create or replace function public.guard_lesson_publish()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare chapter_is_published boolean;
begin
 if new.is_published then
  select is_published into chapter_is_published from public.chapters where id=new.chapter_id;
  if not coalesce(chapter_is_published,false) then raise exception 'Publish the chapter before publishing its lessons'; end if;
  if coalesce(nullif(trim(new.objectives_ar),''),nullif(trim(new.objectives_en),'')) is null then raise exception 'Learning objectives are required before publishing'; end if;
  if coalesce(nullif(trim(new.body_ar),''),nullif(trim(new.body_en),'')) is null then raise exception 'Lesson explanation is required before publishing'; end if;
  if coalesce(nullif(trim(new.tools_ar),''),nullif(trim(new.tools_en),'')) is null then raise exception 'Tools and products are required before publishing'; end if;
  if coalesce(nullif(trim(new.procedure_ar),''),nullif(trim(new.procedure_en),'')) is null then raise exception 'Practical steps are required before publishing'; end if;
  if coalesce(nullif(trim(new.safety_ar),''),nullif(trim(new.safety_en),'')) is null then raise exception 'Safety and sanitation guidance is required before publishing'; end if;
  if coalesce(nullif(trim(new.common_errors_ar),''),nullif(trim(new.common_errors_en),'')) is null then raise exception 'Common mistakes are required before publishing'; end if;
  if coalesce(nullif(trim(new.review_ar),''),nullif(trim(new.review_en),'')) is null then raise exception 'Review questions are required before publishing'; end if;
 end if;
 return new;
end $$;
