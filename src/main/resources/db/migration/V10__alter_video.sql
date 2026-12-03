alter table videos
    add column status_updated_at timestamp default now();