-- CAPTAIN HALIM ACADEMY — initial security-oriented schema
-- Review and test in a fresh Supabase project before production use.
create extension if not exists pgcrypto;

create type public.app_role as enum ('student','trainer','admin');
create type public.application_status as enum ('pending','approved','rejected');
create type public.payment_status as enum ('unpaid','paid','waived');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name_ar text,
  full_name_en text,
  phone text,
  role public.app_role not null default 'student',
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name_ar, full_name_en, phone)
  values (new.id, new.raw_user_meta_data ->> 'full_name_ar', new.raw_user_meta_data ->> 'full_name_en', new.raw_user_meta_data ->> 'phone');
  return new;
end;
$$;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

create table public.learning_tracks (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  title_ar text not null,
  title_en text not null,
  description_ar text,
  description_en text,
  chapter_count integer not null check (chapter_count > 0),
  price numeric(10,2) check (price is null or price >= 0),
  is_published boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.enrollments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  track_id uuid not null references public.learning_tracks(id),
  status public.application_status not null default 'pending',
  payment_status public.payment_status not null default 'unpaid',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique(student_id, track_id)
);

create table public.chapters (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.learning_tracks(id) on delete cascade,
  title_ar text not null,
  title_en text not null,
  sort_order integer not null,
  is_published boolean not null default false,
  unique(track_id, sort_order)
);

create table public.lessons (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.chapters(id) on delete cascade,
  title_ar text not null,
  title_en text not null,
  objectives_ar text,
  objectives_en text,
  body_ar text,
  body_en text,
  tools_ar text,
  tools_en text,
  procedure_ar text,
  procedure_en text,
  safety_ar text,
  safety_en text,
  common_errors_ar text,
  common_errors_en text,
  review_ar text,
  review_en text,
  sort_order integer not null,
  is_published boolean not null default false
);

create table public.trainer_assignments (
  trainer_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  track_id uuid not null references public.learning_tracks(id),
  primary key(trainer_id, student_id, track_id)
);

create table public.lesson_progress (
  student_id uuid not null references public.profiles(id) on delete cascade,
  lesson_id uuid not null references public.lessons(id) on delete cascade,
  completed_at timestamptz,
  primary key(student_id, lesson_id)
);

create table public.practical_assignments (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.learning_tracks(id),
  title_ar text not null,
  title_en text not null,
  instructions_ar text,
  instructions_en text,
  is_published boolean not null default false
);

create table public.submissions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.practical_assignments(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  private_file_path text,
  notes text,
  status text not null default 'submitted' check (status in ('submitted','revision_requested','graded')),
  score numeric(5,2),
  trainer_feedback text,
  reviewed_by uuid references public.profiles(id),
  submitted_at timestamptz not null default now()
);

create table public.exams (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.learning_tracks(id),
  title_ar text not null,
  title_en text not null,
  is_published boolean not null default false
);

create table public.exam_questions (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exams(id) on delete cascade,
  prompt_ar text not null,
  prompt_en text not null,
  options jsonb not null,
  answer_key jsonb not null,
  sort_order integer not null
);

create table public.exam_attempts (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exams(id),
  student_id uuid not null references public.profiles(id),
  answers jsonb not null default '{}'::jsonb,
  score numeric(5,2),
  submitted_at timestamptz not null default now()
);

create table public.references_library (
  id uuid primary key default gen_random_uuid(),
  title_ar text not null,
  title_en text not null,
  author text,
  publisher text,
  publication_year integer,
  url text,
  notes_ar text,
  notes_en text,
  verified boolean not null default false
);

create table public.certificates (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id),
  track_id uuid not null references public.learning_tracks(id),
  verification_code text unique not null default encode(gen_random_bytes(12),'hex'),
  issued_at timestamptz not null default now()
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id),
  action text not null,
  target_table text,
  target_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.current_role()
returns public.app_role language sql stable security definer
set search_path = public
as $$ select role from public.profiles where id = auth.uid() $$;

create or replace function public.has_approved_track(target_track uuid)
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.enrollments e
    where e.student_id = auth.uid()
      and e.track_id = target_track
      and e.status = 'approved'
  )
$$;

alter table public.profiles enable row level security;
alter table public.learning_tracks enable row level security;
alter table public.enrollments enable row level security;
alter table public.chapters enable row level security;
alter table public.lessons enable row level security;
alter table public.trainer_assignments enable row level security;
alter table public.lesson_progress enable row level security;
alter table public.practical_assignments enable row level security;
alter table public.submissions enable row level security;
alter table public.exams enable row level security;
alter table public.exam_questions enable row level security;
alter table public.exam_attempts enable row level security;
alter table public.references_library enable row level security;
alter table public.certificates enable row level security;
alter table public.audit_log enable row level security;

-- Profiles: users may read/update their own non-role fields; role changes are admin-only.
create policy "profile read self or admin" on public.profiles for select
using (id = auth.uid() or public.current_role() = 'admin');
create policy "profile update self" on public.profiles for update
using (id = auth.uid()) with check (id = auth.uid() and role = public.current_role());

create policy "published tracks public" on public.learning_tracks for select
using (is_published or public.current_role() = 'admin');
create policy "admin manages tracks" on public.learning_tracks for all
using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

create policy "student sees own enrollments" on public.enrollments for select
using (student_id = auth.uid() or public.current_role() = 'admin' or exists (
  select 1 from public.trainer_assignments ta
  where ta.trainer_id = auth.uid() and ta.student_id = enrollments.student_id and ta.track_id = enrollments.track_id
));
create policy "student requests own enrollment" on public.enrollments for insert
with check (student_id = auth.uid() and status = 'pending' and payment_status = 'unpaid');
create policy "admin manages enrollments" on public.enrollments for update
using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

create policy "chapters visible by approved track" on public.chapters for select
using ((is_published and public.has_approved_track(track_id)) or public.current_role() = 'admin');
create policy "admin manages chapters" on public.chapters for all
using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

create policy "lessons visible by approved track" on public.lessons for select
using (
  public.current_role() = 'admin' or (
    is_published and exists (
      select 1 from public.chapters c where c.id = lessons.chapter_id
      and public.has_approved_track(c.track_id)
    )
  )
);
create policy "admin manages lessons" on public.lessons for all
using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

create policy "trainer sees assigned trainees" on public.trainer_assignments for select
using (trainer_id = auth.uid() or public.current_role() = 'admin');
create policy "admin manages trainer assignments" on public.trainer_assignments for all
using (public.current_role() = 'admin') with check (public.current_role() = 'admin');

create policy "student manages own progress" on public.lesson_progress for all
using (student_id = auth.uid() and exists (
  select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id
  where l.id=lesson_progress.lesson_id and public.has_approved_track(c.track_id)
))
with check (student_id = auth.uid() and exists (
  select 1 from public.lessons l join public.chapters c on c.id=l.chapter_id
  where l.id=lesson_progress.lesson_id and public.has_approved_track(c.track_id)
));
create policy "admin reads progress" on public.lesson_progress for select using (public.current_role()='admin');

create policy "approved track assignments visible" on public.practical_assignments for select
using (public.current_role()='admin' or (is_published and public.has_approved_track(track_id)));
create policy "admin manages practical assignments" on public.practical_assignments for all
using (public.current_role()='admin') with check (public.current_role()='admin');

create policy "submission owner trainer admin read" on public.submissions for select
using (student_id=auth.uid() or public.current_role()='admin' or exists (
  select 1 from public.trainer_assignments ta
  where ta.trainer_id=auth.uid() and ta.student_id=submissions.student_id
));
create policy "student submits own work" on public.submissions for insert
with check (student_id=auth.uid() and exists (
  select 1 from public.practical_assignments a
  where a.id=submissions.assignment_id and public.has_approved_track(a.track_id)
));
create policy "trainer or admin evaluates" on public.submissions for update
using (public.current_role()='admin' or exists (
  select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=submissions.student_id
))
with check (public.current_role()='admin' or exists (
  select 1 from public.trainer_assignments ta where ta.trainer_id=auth.uid() and ta.student_id=submissions.student_id
));

create policy "approved exams visible" on public.exams for select
using (public.current_role()='admin' or (is_published and public.has_approved_track(track_id)));
create policy "admin manages exams" on public.exams for all
using (public.current_role()='admin') with check (public.current_role()='admin');
-- Do not expose answer_key to learners. In production, replace direct question reads with a safe
-- view/RPC that returns prompts/options only; score attempts server-side with a SECURITY DEFINER RPC.
create policy "admin only question bank" on public.exam_questions for select
using (public.current_role()='admin');
create policy "admin manages questions" on public.exam_questions for all
using (public.current_role()='admin') with check (public.current_role()='admin');
create policy "student sees own attempts" on public.exam_attempts for select
using (student_id=auth.uid() or public.current_role()='admin');
create policy "student creates own attempts" on public.exam_attempts for insert
with check (student_id=auth.uid() and exists (
  select 1 from public.exams e where e.id=exam_attempts.exam_id and public.has_approved_track(e.track_id) and e.is_published
));

create policy "verified library visible" on public.references_library for select
using (verified or public.current_role()='admin');
create policy "admin manages library" on public.references_library for all
using (public.current_role()='admin') with check (public.current_role()='admin');

create policy "student sees own certificates" on public.certificates for select
using (student_id=auth.uid() or public.current_role()='admin');
create policy "admin manages certificates" on public.certificates for all
using (public.current_role()='admin') with check (public.current_role()='admin');

create policy "admin reads audit log" on public.audit_log for select
using (public.current_role()='admin');
create policy "system inserts audit log" on public.audit_log for insert
with check (actor_id=auth.uid() and public.current_role() in ('admin','trainer'));
