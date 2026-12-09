-- Discover maps: public read-only bucket for the ready-made A3 PDFs (downloaded on request by the app).
-- Files are added by the owner (dashboard or service key); no one can upload with the publishable key.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('discover', 'discover', true, 20971520, array['application/pdf', 'image/jpeg', 'application/json'])
on conflict (id) do nothing;
