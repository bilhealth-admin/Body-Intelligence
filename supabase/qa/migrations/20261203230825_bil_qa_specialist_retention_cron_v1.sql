-- Install only through the management connection to BIL isolated QA.
-- The D32 QA marker and its exact hosted migration are required together.
do $qa_scope$
begin
  if current_user <> 'postgres' or
     pg_catalog.to_regclass('private.bil_qa_launch_cohorts_v1') is null or
     not exists (
       select 1 from supabase_migrations.schema_migrations
       where version = '20261203224926' and name = 'bil_qa_launch_cohort_v1'
     ) or
     pg_catalog.to_regprocedure('bil_specialist_private.purge_expired_contents(integer)') is null then
    raise exception 'BIL isolated QA retention prerequisites missing';
  end if;
  if pg_catalog.has_function_privilege('service_role','bil_specialist_private.purge_expired_contents(integer)','EXECUTE')
     or pg_catalog.has_function_privilege('authenticated','bil_specialist_private.purge_expired_contents(integer)','EXECUTE')
     or pg_catalog.has_function_privilege('anon','bil_specialist_private.purge_expired_contents(integer)','EXECUTE') then
    raise exception 'unexpected specialist purge privilege';
  end if;
end
$qa_scope$;

create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;

do $desired_job$
begin
  if exists (
    select 1 from cron.job as j
    where j.jobname = 'bil-qa-specialist-retention-v1'
      and (j.username <> current_user
        or j.database <> pg_catalog.current_database()
        or j.schedule <> '*/15 * * * *'
        or j.command <> 'select bil_specialist_private.purge_expired_contents(64);')
  ) then
    raise exception 'different existing BIL QA retention job';
  end if;
end
$desired_job$;

select cron.schedule(
  'bil-qa-specialist-retention-v1',
  '*/15 * * * *',
  'select bil_specialist_private.purge_expired_contents(64);'
);
