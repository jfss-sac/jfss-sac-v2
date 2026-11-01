-- Published announcements stay up through Sunday of their posting week,
-- then come down at America/Toronto midnight (Monday 12:00 a.m.).
-- Example: posted Thursday 2026-10-22 comes down Monday 2026-10-26 at midnight.

create or replace function public.announcement_week_refresh_date(p_date date)
returns date
language sql
immutable
set search_path = ''
as $$
  -- ISO Monday=1 … Sunday=7. Always return the following Monday.
  select p_date + ((8 - extract(isodow from p_date))::integer);
$$;

comment on function public.announcement_week_refresh_date(date) is
  'Monday after the posting week (Mon–Sun). Announcements expire at that Toronto midnight.';

revoke all on function public.announcement_week_refresh_date(date)
from public;
grant execute on function public.announcement_week_refresh_date(date)
to anon, authenticated;


create or replace function public.review_announcement(
  p_announcement_id uuid,
  p_action text,
  p_review_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_admin_id uuid;
  v_action text;
  v_announcement public.announcements%rowtype;
  v_today date := public.toronto_local_date();
  v_published_at timestamptz;
  v_expire_date date;
begin
  perform public.refresh_announcement_lifecycle();

  v_admin_id := (select auth.uid());
  if v_admin_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if not public.can_mutate_reviews() then
    raise exception
      'Only SAC administrators and faculty advisors may review announcements'
      using errcode = '42501';
  end if;

  v_action := upper(btrim(p_action));
  if v_action = 'APPROVE' then
    v_action := 'PUBLISH';
  end if;

  select *
  into v_announcement
  from public.announcements
  where id = p_announcement_id
  for update;

  if not found then
    raise exception 'Announcement not found';
  end if;

  if v_action = 'UNDER_REVIEW' then
    if v_announcement.status <> 'SUBMITTED' then
      raise exception
        'Only submitted announcements may be marked under review';
    end if;

    update public.announcements
    set
      status = 'UNDER_REVIEW',
      reviewed_by = v_admin_id,
      reviewed_at = now()
    where id = p_announcement_id;

  elsif v_action = 'CHANGES_REQUESTED' then
    if v_announcement.status not in ('SUBMITTED', 'UNDER_REVIEW') then
      raise exception
        'This announcement cannot be returned for changes';
    end if;

    if nullif(btrim(p_review_notes), '') is null then
      raise exception
        'Review notes are required when requesting changes';
    end if;

    update public.announcements
    set
      status = 'CHANGES_REQUESTED',
      review_notes = btrim(p_review_notes),
      reviewed_by = v_admin_id,
      reviewed_at = now()
    where id = p_announcement_id;

  elsif v_action = 'REJECTED' then
    if v_announcement.status not in ('SUBMITTED', 'UNDER_REVIEW') then
      raise exception
        'This announcement cannot be rejected';
    end if;

    if nullif(btrim(p_review_notes), '') is null then
      raise exception
        'Review notes are required when rejecting an announcement';
    end if;

    update public.announcements
    set
      status = 'REJECTED',
      review_notes = btrim(p_review_notes),
      reviewed_by = v_admin_id,
      reviewed_at = now()
    where id = p_announcement_id;

  elsif v_action = 'PUBLISH' then
    if v_announcement.status not in ('SUBMITTED', 'UNDER_REVIEW') then
      raise exception
        'Only submitted or under-review announcements may be approved';
    end if;

    if v_announcement.scheduled_posting_date is null then
      raise exception
        'Announcement posting date is required before approval';
    end if;

    -- Today or overdue = publish now. Future dates go live at Toronto midnight.
    if v_announcement.scheduled_posting_date <= v_today then
      v_published_at := now();
    else
      v_published_at := public.toronto_midnight(
        v_announcement.scheduled_posting_date
      );
    end if;

    -- Through Sunday of the posting week, or this Sunday if approved late.
    v_expire_date := public.announcement_week_refresh_date(
      greatest(v_announcement.scheduled_posting_date, v_today)
    );

    update public.announcements
    set
      status = 'PUBLISHED',
      review_notes = nullif(btrim(coalesce(p_review_notes, '')), ''),
      reviewed_by = v_admin_id,
      reviewed_at = now(),
      published_at = v_published_at,
      expires_at = public.toronto_midnight(v_expire_date),
      archived_at = null
    where id = p_announcement_id;

    perform public.refresh_announcement_lifecycle();

  else
    raise exception 'Invalid announcement review action';
  end if;

  return p_announcement_id;
end;
$$;

revoke all on function public.review_announcement(uuid, text, text)
from public, anon;
grant execute on function public.review_announcement(uuid, text, text)
to authenticated;

-- Live posts come down at midnight after their posting week's Sunday.
update public.announcements
set expires_at = public.toronto_midnight(
  public.announcement_week_refresh_date(
    coalesce(
      scheduled_posting_date,
      public.toronto_local_date(published_at)
    )
  )
)
where status = 'PUBLISHED'
  and coalesce(
    scheduled_posting_date,
    public.toronto_local_date(published_at)
  ) is not null;

select public.refresh_announcement_lifecycle();
