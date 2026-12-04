-- Run this entire script in Supabase Dashboard > SQL Editor.
-- Public visitors can read published note metadata and files.
-- Only a signed-in user whose app_metadata.role is "admin" can manage notes/files.

create table if not exists public.study_notes (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 2 and 140),
  subject text not null,
  description text not null default '',
  file_path text not null,
  file_name text not null,
  file_size bigint not null default 0,
  mime_type text not null,
  is_published boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists study_notes_subject_idx on public.study_notes(subject);
create index if not exists study_notes_published_created_idx on public.study_notes(is_published, created_at desc);

create or replace function public.set_study_notes_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end;
$$;
drop trigger if exists study_notes_updated_at on public.study_notes;
create trigger study_notes_updated_at before update on public.study_notes
for each row execute function public.set_study_notes_updated_at();

alter table public.study_notes enable row level security;
drop policy if exists "Anyone can read published notes" on public.study_notes;
create policy "Anyone can read published notes" on public.study_notes
for select using (is_published = true or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins can insert notes" on public.study_notes;
create policy "Admins can insert notes" on public.study_notes
for insert to authenticated with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins can update notes" on public.study_notes;
create policy "Admins can update notes" on public.study_notes
for update to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin')
with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins can delete notes" on public.study_notes;
create policy "Admins can delete notes" on public.study_notes
for delete to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('study-notes', 'study-notes', true, 26214400,
  array['application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/msword','application/vnd.openxmlformats-officedocument.presentationml.presentation','application/vnd.ms-powerpoint'])
on conflict (id) do update set public = true, file_size_limit = 26214400,
  allowed_mime_types = excluded.allowed_mime_types;

-- Public downloads from this public bucket are enabled by the bucket's public setting.
-- Writes remain admin-only.
drop policy if exists "Admins can upload study notes" on storage.objects;
create policy "Admins can upload study notes" on storage.objects
for insert to authenticated with check (bucket_id = 'study-notes' and (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins can update study notes files" on storage.objects;
create policy "Admins can update study notes files" on storage.objects
for update to authenticated using (bucket_id = 'study-notes' and (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin')
with check (bucket_id = 'study-notes' and (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins can delete study notes files" on storage.objects;
create policy "Admins can delete study notes files" on storage.objects
for delete to authenticated using (bucket_id = 'study-notes' and (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

-- After creating your admin user under Authentication > Users, run this once,
-- replacing the email with the exact admin email you created:
-- update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"admin"}'::jsonb
-- where email = 'YOUR-ADMIN-EMAIL';
-- Then sign out and sign back in so the refreshed JWT contains the admin role.
