-- The seven-day expiry migration archived live posts at posting date + 7.
-- Those auto-archives should record the Sunday-night removal time instead.

update public.announcements
set
  expires_at = public.toronto_midnight(
    public.announcement_week_refresh_date(scheduled_posting_date)
  ),
  archived_at = public.toronto_midnight(
    public.announcement_week_refresh_date(scheduled_posting_date)
  )
where status = 'ARCHIVED'
  and scheduled_posting_date is not null
  and archived_at = expires_at
  and expires_at = public.toronto_midnight(scheduled_posting_date + 7)
  and public.announcement_week_refresh_date(scheduled_posting_date)
    < scheduled_posting_date + 7;
