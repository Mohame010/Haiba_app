# Free preview mode

Apply the Supabase migrations in timestamp order. In a project where
`student_ai_daily_usage` is missing, first run
`supabase/migrations/202612120001_repair_quota_usage_tables.sql` in the SQL
Editor. Then apply `202612130001_subscription_trial_and_listening_fix.sql`
and `202612130002_free_preview_mode.sql`. Earlier quota RPC migrations
(`202612110003` and `202612110004`) must also be present; use the normal
migration runner when possible so none are skipped.

After the migrations, switch the public preview on from Supabase SQL Editor:

You can also edit the `free_preview_enabled` row in the Supabase Table Editor
for `public.app_settings`, changing its `value` to `{"enabled":true}`.

```sql
update public.app_settings
set value = '{"enabled": true}'::jsonb
where key = 'free_preview_enabled';
```

To return to the plan limits:

```sql
update public.app_settings
set value = '{"enabled": false}'::jsonb
where key = 'free_preview_enabled';
```

The setting defaults to `false`. When enabled, signed-in students get
unlimited AI, OCR, word explanations, images, library listening and access to
published novels, poetry, and podcasts without a payment prompt. The app
refreshes the setting within 30 seconds when a metered action runs. Reopening
the current screen also refreshes displayed labels.

Check the database state with:

```sql
select key, value from public.app_settings
where key = 'free_preview_enabled';

select to_regclass('public.student_ai_daily_usage') as ai_usage_table,
       to_regclass('public.student_ocr_usage') as ocr_usage_table,
       to_regprocedure('public.get_ai_daily_quota_status()') as ai_status_rpc,
       to_regprocedure('public.consume_ai_daily_quota(integer)') as ai_consume_rpc;
```
