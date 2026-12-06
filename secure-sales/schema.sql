-- Additive read model. Not a replacement for existing application storage.
-- Apply only after a separately reviewed cutover and successful synthetic tests.
BEGIN;
CREATE TABLE public.adam_workspaces (
  id uuid PRIMARY KEY,
  label text NOT NULL CHECK (length(label) BETWEEN 1 AND 120)
);
CREATE TABLE public.adam_workspace_members (
  workspace_id uuid NOT NULL REFERENCES public.adam_workspaces(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  member_role text NOT NULL CHECK (member_role IN ('admin','staff','agent')),
  active boolean NOT NULL DEFAULT true,
  PRIMARY KEY(workspace_id,user_id)
);
CREATE TABLE public.adam_sales_cases (
  workspace_id uuid NOT NULL REFERENCES public.adam_workspaces(id) ON DELETE CASCADE,
  case_id text NOT NULL CHECK (length(case_id) BETWEEN 1 AND 128),
  company_name text NOT NULL CHECK (length(company_name) BETWEEN 1 AND 200),
  stage text NOT NULL CHECK (stage IN ('lead','qualified','sent','negotiation','won','lost','closed')),
  amount_cents bigint CHECK (amount_cents BETWEEN 0 AND 1000000000000),
  currency text NOT NULL DEFAULT 'EUR' CHECK (currency = 'EUR'),
  last_outbound date,
  last_relevant_inbound date,
  agreed_followup date,
  source_ref text NOT NULL CHECK (length(source_ref) BETWEEN 1 AND 256),
  observed_at timestamptz NOT NULL,
  PRIMARY KEY (workspace_id,case_id)
);
ALTER TABLE public.adam_workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.adam_workspace_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.adam_sales_cases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.adam_workspaces,public.adam_workspace_members,public.adam_sales_cases FROM PUBLIC,anon,authenticated;
GRANT SELECT ON TABLE public.adam_workspace_members,public.adam_sales_cases TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.adam_workspaces,public.adam_workspace_members,public.adam_sales_cases TO service_role;
CREATE POLICY adam_members_read_self ON public.adam_workspace_members FOR SELECT TO authenticated
 USING (active AND user_id=(SELECT auth.uid()) AND NOT COALESCE((SELECT auth.jwt())->>'is_anonymous'='true',false));
CREATE POLICY adam_cases_read_member ON public.adam_sales_cases FOR SELECT TO authenticated
 USING (EXISTS (SELECT 1 FROM public.adam_workspace_members m
 WHERE m.workspace_id=adam_sales_cases.workspace_id AND m.user_id=(SELECT auth.uid()) AND m.active
 AND m.member_role IN ('admin','staff','agent')
 AND NOT COALESCE((SELECT auth.jwt())->>'is_anonymous'='true',false)));
COMMIT;
