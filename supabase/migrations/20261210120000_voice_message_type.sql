-- Voice messages on comments are uploaded as audio/mp4. The hosted bucket takes them already, but a bucket created
-- from these migrations did not, so a newly set up backend refused every voice message.
update storage.buckets set allowed_mime_types = array_append(allowed_mime_types, 'audio/mp4')
where id = 'storage-bucket' and not allowed_mime_types @> array['audio/mp4'];
