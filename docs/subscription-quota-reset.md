# Reset a student's free quota

If `student_ai_daily_usage` does not exist yet, apply
`supabase/migrations/202612120001_repair_quota_usage_tables.sql` first and
ensure the AI quota RPC migrations have been applied.

Run this in the Supabase SQL Editor with a real student UUID. It clears only
the current AI and OCR day and the current ISO listening week. It does not
change subscriptions, payments, or another student's usage.

```sql
begin;

delete from public.student_ai_daily_usage
where student_id = 'REPLACE_WITH_STUDENT_UUID'::uuid
  and usage_date = current_date;

delete from public.student_ocr_usage
where student_id = 'REPLACE_WITH_STUDENT_UUID'::uuid
  and usage_date = current_date;

delete from public.student_novel_listening_usage
where student_id = 'REPLACE_WITH_STUDENT_UUID'::uuid
  and usage_date between
    current_date - extract(isodow from current_date)::integer + 1
    and current_date;

commit;
```

The student should reopen the affected screen to load the new quota. The
remaining limit then comes from the active plan or the free allowance.
