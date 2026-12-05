# CAPTAIN HALIM ACADEMY — staging security and workflow test plan

Run only in a disposable Supabase staging project with separate test accounts. Never use real student records for these tests.

## Test accounts

Create one account for each role and bootstrap the administrator using the trusted SQL procedure in the root README:

- `student_a`: verified phone account with a pending student application.
- `student_b`: student registration approved and enrolled in one track.
- `trainer_theory`: approved theory trainer assigned to a theory session.
- `trainer_practical`: approved practical trainer assigned to a practical session.
- `trainer_b`: approved trainer with no assignments.
- `admin_a`: academy administrator.

## Student boundary tests

1. Before registration approval, `student_a` can read the published catalog and their own profile/application only; `request_track` is rejected and direct selects from lessons, exams, and assignments return no rows.
2. After admin approves the student application, `student_a` calls `request_track` for one published track. The track request is pending and does not unlock chapters, lessons, exams, or assignments.
3. A second primary request while one is pending is rejected, including requests submitted concurrently.
4. Direct insert/update/delete attempts against `enrollments`, `lesson_progress`, `exam_attempts`, `certificates`, and `audit_log` cannot change privileged fields or manufacture progress/results.
5. After approval, only the approved track's published chapters, lessons, exams, assignments, and attachments are readable. Changing a URL, UUID, or REST query to another track does not bypass RLS.
6. A student cannot change their role, payment status, review decision, certificate, or another user's profile.
7. A student can update their own basic profile fields and request an additional track; the additional track remains locked until separately approved.
8. Upload a practical file to `<student-uuid>/<approved-track-uuid>/<filename>`. Verify that a path using another student's UUID or a different track UUID is rejected.

## Trainer boundary tests

1. Each trainer sees only students and content in tracks for which they have a matching theory/practical session or student assignment.
2. A trainer cannot read another track's submissions for the same student, or another student's profile/submissions.
3. A practical trainer can open a signed URL for a file in their assigned student's assigned track, but cannot sign URLs for other students/tracks.
4. Practical trainer evaluation can set feedback, a score from 0–100, and a valid evaluation status. A `graded` submission requires a score.
5. Theory trainers can read assigned students' submitted exam results but cannot read answer keys or evaluate practical submissions.
6. Attempts to change the student ID, assignment ID, evidence path, original notes, submission date, role, payment, or enrollment status are rejected.
6. Trainer actions appear in the admin audit log with the trainer as actor.

## Administrator workflow tests

1. Only `admin_a` can change track prices/publication, review applications, set payment status, create/publish chapters and lessons, manage exams/questions/assignments, assign trainers, edit roles, manage references, issue/revoke certificates, and inspect the audit log.
2. A track cannot be published until its configured chapter count is present and every chapter has at least one published lesson with explanation and safety content.
3. A lesson cannot be published until its chapter is published and the lesson has explanation and safety guidance.
4. An exam cannot be published without at least one question. The answer key is never exposed by the learner question RPC.
5. A practical assignment cannot be published without instructions.
6. A trainer cannot be assigned unless the selected account is a trainer, the selected learner is a student, and that learner has approval for the selected track.
7. Certificate issuance fails unless the learner is approved, all published lessons are complete, all published practical assignments are passed, and all published exams have a passing attempt.
8. A revoked certificate verifies as invalid. A random code returns no certificate details.

## Timed exam tests

1. A learner starts an exam; the server creates an attempt and returns its expiry.
2. Refreshing/reopening resumes the active attempt rather than creating a duplicate.
3. Submitting without an active attempt, after expiry, with an unknown question ID, or after the maximum number of attempts is rejected.
4. Scores and pass/fail are calculated server-side using the exam's configured pass mark.
5. Direct reads of `exam_questions.answer_key` as a student are denied.

## Evidence to record

Capture the result of each test, the exact policy/RPC error where applicable, and the Supabase project migration version. Do not mark the academy production-ready until all tests pass and the frontend build plus mobile/desktop smoke tests are complete.

## Phone registration and trainer specialisation tests

1. A new student registers with full name, international phone number, password, and SMS OTP. A `student_applications` row is created with `pending` status; the student cannot request a track until an administrator approves the registration.
2. A student cannot change `student_applications.status` to `approved`, set `reviewed_by`, or write an administrator note.
3. A new trainer registers with name, phone, password, SMS OTP, trainer specialisation (`theory` or `practical`), experience, and qualifications. A pending `trainer_applications` row is created; the account remains a student-role applicant and cannot access the trainer portal.
4. Admin approval atomically sets the trainer role and the exact trainer specialisation. Rejection leaves the account without trainer privileges.
5. A theory trainer cannot be assigned to a practical/workshop session; a practical trainer cannot be assigned to a theory session. The database rejects both attempts.
6. A suspended trainer cannot access assigned sessions, students, results, submissions, attendance, or trainer notes. A suspended administrator cannot access the admin console.
7. Multiple trainers can be assigned to a session. Removing the only active trainer from a published session is rejected until another trainer is assigned or the session is unpublished.

## Theory/practical session coordination tests

1. Run `generate_training_plan` for each of the three tracks. Confirm 14 foundation sessions, 26 professional sessions, and 14 management sessions (54 total), with one theory and one practical/workshop session per chapter.
2. Confirm each pair has reciprocal `paired_session_id` values and that theory/practical trainers can read the linked counterpart plan for coordination without gaining write access to it.
3. A trainer can save delivery notes and mark attendance only for sessions assigned to that trainer. A linked counterpart session is read-only unless separately assigned.
4. Theory trainers can read only the exam results for students in tracks assigned to them; they cannot read answer keys or grade practical submissions.
5. Practical trainers can read and evaluate practical submissions only for their assigned tracks; they cannot read theoretical answer keys or alter exam results.
6. A session cannot be published until its chapter is published, all Arabic teaching-plan fields are complete, a linked counterpart exists, and an active trainer of the correct specialisation is assigned.
7. Scheduled sessions appear in the student and trainer portals only after publication. Exported `.ics` calendar events preserve local schedule times and session durations.

## Arabic instructional visual tests

1. Confirm the curriculum seed registers 27 chapter-level Arabic diagrams, one for each chapter, and 54 lesson drafts (theory + practical) remain unpublished.
2. An administrator can publish or unpublish each diagram. A learner cannot read the visual metadata for an unapproved track or unpublished chapter.
3. Upload a private lesson visual. Confirm the storage object remains private and a signed URL is available only to an approved student in the correct track.
4. Confirm Arabic titles, alt text, descriptions, and the 4 instructional points in each SVG display correctly on mobile and desktop browsers.

## Administrator and account lifecycle safeguards

1. Admin role changes, trainer type changes, and account suspension are rejected for non-admin users even when attempted through direct REST requests.
2. The last active administrator cannot demote or suspend their own account; at least one active administrator must remain.
3. A trainer cannot be demoted, retyped, or suspended while they are the only active trainer on a published session. Reassign or unpublish the session first.
4. Audit records are created for authenticated registration, approval, scheduling, trainer delivery reports, attendance, account changes, and content publication without copying sensitive document contents into the audit log.
