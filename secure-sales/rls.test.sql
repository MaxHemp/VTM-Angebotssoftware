\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. No production connection, credentials or fixtures.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT COALESCE(NULLIF(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT (auth.jwt()->>'sub')::uuid
$$;
GRANT USAGE ON SCHEMA auth TO authenticated,anon;
GRANT EXECUTE ON FUNCTION auth.uid(),auth.jwt() TO authenticated,anon;
\ir schema.sql
INSERT INTO auth.users VALUES
 ('00000000-0000-0000-0000-000000000001'),
 ('00000000-0000-0000-0000-000000000002'),
 ('00000000-0000-0000-0000-000000000003');
INSERT INTO public.adam_workspaces VALUES
 ('10000000-0000-0000-0000-000000000001','Synthetic A'),
 ('10000000-0000-0000-0000-000000000002','Synthetic B');
INSERT INTO public.adam_workspace_members VALUES
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','agent',true),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','staff',true),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','agent',false);
INSERT INTO public.adam_sales_cases(workspace_id,case_id,company_name,stage,source_ref,observed_at) VALUES
 ('10000000-0000-0000-0000-000000000001','A1','Demo A','sent','fixture:A1',now()),
 ('10000000-0000-0000-0000-000000000002','B1','Demo B','won','fixture:B1',now());
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM unnest(ARRAY['adam_workspaces','adam_workspace_members','adam_sales_cases']) t(tab)
 CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p(priv)
 WHERE has_table_privilege('anon','public.'||t.tab,p.priv)) THEN RAISE EXCEPTION 'anonymous privilege'; END IF;
 IF EXISTS (SELECT 1 FROM unnest(ARRAY['adam_workspaces','adam_workspace_members','adam_sales_cases']) t(tab)
 CROSS JOIN unnest(ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p(priv)
 WHERE has_table_privilege('authenticated','public.'||t.tab,p.priv)) THEN RAISE EXCEPTION 'authenticated write privilege'; END IF;
END $$;
SET ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000001","is_anonymous":false}',false);
DO $$ BEGIN
 IF (SELECT array_agg(case_id ORDER BY case_id) FROM public.adam_sales_cases) IS DISTINCT FROM ARRAY['A1'] THEN RAISE EXCEPTION 'agent tenant isolation'; END IF;
 IF (SELECT count(*) FROM public.adam_workspace_members) <> 1 THEN RAISE EXCEPTION 'membership exposure'; END IF;
 BEGIN
   UPDATE public.adam_sales_cases SET stage='won';
   RAISE EXCEPTION 'unexpected update success';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
   INSERT INTO public.adam_workspace_members VALUES ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','admin',true);
   RAISE EXCEPTION 'unexpected role escalation';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000002","is_anonymous":false}',false);
DO $$ BEGIN
 IF (SELECT array_agg(case_id ORDER BY case_id) FROM public.adam_sales_cases) IS DISTINCT FROM ARRAY['B1'] THEN RAISE EXCEPTION 'staff tenant isolation'; END IF;
END $$;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000003","is_anonymous":false,"user_metadata":{"role":"admin"}}',false);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.adam_sales_cases) THEN RAISE EXCEPTION 'inactive member or spoofed role'; END IF;
END $$;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000001","is_anonymous":true}',false);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.adam_sales_cases) THEN RAISE EXCEPTION 'anonymous auth user allowed'; END IF;
END $$;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000099","is_anonymous":false}',false);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.adam_sales_cases) THEN RAISE EXCEPTION 'unknown user allowed'; END IF;
END $$;
RESET ROLE;
UPDATE public.adam_workspace_members SET active=false WHERE user_id='00000000-0000-0000-0000-000000000001';
SET ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000001","is_anonymous":false}',false);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.adam_sales_cases) THEN RAISE EXCEPTION 'revocation ineffective'; END IF;
END $$;
RESET ROLE;
SELECT 'PASS: grants, workspace isolation, write denial, role escalation, anonymous auth, unknown and revoked users' AS result;
