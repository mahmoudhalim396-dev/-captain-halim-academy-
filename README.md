# CAPTAIN HALIM ACADEMY

Arabic-first bilingual academy platform for men's barbering, advanced barbering techniques, and salon management. Built with React, TypeScript, Vite, Supabase Auth/Postgres/Storage, and Cloudflare Pages.

## Platform modules

- Public academy site with Arabic RTL and English LTR.
- Three independent learning tracks: Foundation (7 chapters), Professional (13 chapters), and Professional Management (7 chapters). Chapter shells are seeded as unpublished placeholders; no unapproved lesson content or prices are invented.
- Student portal: profile details, enrollment status, approved-track-only lessons, lesson progress, timed exams, practical submissions, additional-track requests, and internal certificates.
- Phone-first registration for students and trainer applicants (name + international phone + password + SMS verification); the database creates a pending application and never trusts a client-selected role.
- Separate theory and practical trainer types; multiple trainers can be assigned to sessions, with type-matching enforced in the database.
- Trainer portal: assigned lecture plans, linked theory/practical sessions, delivery reports, assigned student roster, and practical submission grading.
- Admin control center: accept/reject student registrations and trainer applications, approve track enrollment separately, suspend accounts, set trainer specialisation, manage sessions and schedules, and control all content and publication.
- A 54-session proposed training structure: Stage 1 = 14 sessions, Stage 2 = 26, Stage 3 = 14. Each chapter pairs a theory session with a practical session/workshop. Admins can schedule sessions and export an `.ics` calendar file for Google Calendar.
- 27 Arabic instructional vector diagrams (one per chapter), with per-lesson visual uploads and Arabic descriptions. Diagrams are drafts until the academic supervisor publishes them.
- Arabic curriculum framework with 27 chapters, objectives, teaching approach, practical delivery method, assessment criteria, visual brief for each chapter, and 54 unpublished lesson drafts.
- Password reset and recovery flow.
- Public certificate validation by certificate number or verification code.
- Supabase RLS, role checks, server-side RPCs for enrollment/progress/exams/certificates, private Storage, and audit triggers.

## Run locally

Requirements: Node.js 20+ and npm.

```bash
cp .env.example .env
npm install
npm run typecheck
npm run build
npm run dev
```

Set these values in `.env` after creating your Supabase project:

- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_ANON_KEY`

Never put a Supabase service-role key, database password, or private API token in frontend variables.

## Supabase setup — fresh project only

Run these files in this exact order in the Supabase SQL Editor:

1. `supabase/schema.sql`
2. `supabase/security_patch.sql`
3. `supabase/seed.sql`
4. `supabase/complete_platform.sql`
5. `supabase/migrations/20261204060000_training_staff_and_sessions.sql`
6. `curriculum/curriculum_seed_ar.sql`
7. `curriculum/lesson_content_seed_ar.sql`

`complete_platform.sql` creates the 27 chapter records and the private `academy-private` Storage bucket. The additional migration creates trainer applications, phone-based student registration approvals, theory/practical trainer roles, 54 linked session slots, attendance, session notes, and protected chapter visuals. `curriculum_seed_ar.sql` supplies the Arabic chapter titles and summaries and registers 27 unpublished instructional diagrams. `lesson_content_seed_ar.sql` creates 54 detailed Arabic theory/practical lesson drafts, all unpublished until reviewed. The 54-session matrix and instructor timing guide are in `curriculum/lecture_matrix_ar.md` and `curriculum/academy_curriculum_ar.md`. The staging test checklist is in `supabase/tests/STAGING_TEST_PLAN.md`. It also hardens role checks, trainer scope, submissions, timed exams, certificate rules, and audit logging. Run it once on a fresh project after the preceding scripts; review and test the SQL against a non-production project before using real learner data.

### First administrator bootstrap

1. Enable phone authentication and SMS delivery, then create the intended owner account through the normal signup flow and verify the SMS code.
2. In Supabase Dashboard → SQL Editor, identify the exact account UUID using the owner's international phone number:

```sql
select id, phone from auth.users where phone = '+20XXXXXXXXXX';
```

3. Replace the placeholder UUID with the verified account ID and run this as the trusted project owner in SQL Editor:

```sql
alter table public.profiles disable trigger guard_profile_update_trigger;
alter table public.profiles disable trigger protect_profile_role_trigger;
update public.profiles set role = 'admin' where id = 'VERIFIED-USER-UUID';
alter table public.profiles enable trigger guard_profile_update_trigger;
alter table public.profiles enable trigger protect_profile_role_trigger;
```

Do not expose service-role credentials or create an in-app self-promotion endpoint. The application never creates an administrator automatically.

### Auth configuration

- Enable Phone authentication with password and SMS OTP; configure an SMS provider before enabling public registration.
- Set the production Site URL and allowed redirect URLs to the Cloudflare Pages domain.
- Configure SMS templates and phone OTP expiry/rate limits. The application accepts Egyptian local mobile format (010xxxxxxxx) and normalizes it to international E.164 (+2010xxxxxxxx).
- Gmail is not used for student identity or OTP because the requested registration flow is name + phone. If email notices are later required, add an optional verified email field and a server-side email provider; never expose Gmail credentials in the browser.
- Canva-created chapter/lesson images can be uploaded from the admin curriculum editor. The included 27 Arabic SVG teaching diagrams are the initial chapter visual set.
- Admin dashboard access requires an authenticated account whose database role is `admin`; do not use a shared hard-coded PIN. Use a strong unique password and secure the owner's phone account.
- Student registration approval and learning-track approval are separate steps. Trainers remain applicants until an administrator approves their application and assigns theory/practical specialisation.
- Keep the `academy-private` bucket private. The migration installs scoped object policies.
- Review the RLS policies in a staging project with student, trainer, and admin test accounts before accepting actual enrollments.

### Content policy

Track records start unpublished with no price. The 27 chapter shells are also unpublished. Admins must author, review, and explicitly publish chapters, lessons, exams, and assignments. The academy's certificates are internal academy certificates only; no government or university accreditation is claimed. Add only references that have been independently verified.

## Deploy to Cloudflare Pages

### Git-connected deployment

1. Connect this GitHub repository in Cloudflare Dashboard → Workers & Pages → Create → Pages → Connect to Git.
2. Choose Vite, branch `main`, build command `npm install && npm run build`, output directory `dist`.
3. Add `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` as Cloudflare Pages environment variables for Production and Preview as appropriate.
4. Set the matching production URL and redirect URL in Supabase Auth.

### Optional GitHub Actions deployment

The workflow `.github/workflows/deploy.yml` deploys on pushes to `main`. Add repository Actions secrets:

- `CLOUDFLARE_API_TOKEN` (Cloudflare Pages edit permission)
- `CLOUDFLARE_ACCOUNT_ID`
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_ANON_KEY`

The workflow uses `npm install` because this source bundle does not include a generated lockfile. Do not commit `.env`, private credentials, service-role keys, or tokens.

## Current delivery status

This is a source project prepared for GitHub and Cloudflare Pages, not a live hosted academy. The 54 lecture slots are a proposed delivery plan and the 27 chapter illustrations are Arabic vector teaching diagrams; detailed chapter lesson text still requires instructor review and completion in the admin editor. No Supabase project, production credentials, administrator account, domain, or real learner data are included. Dependency installation timed out in the current build environment, so a complete TypeScript build and live RLS integration test have not yet been verified. Run the commands above and perform staging tests before production use.
