// Server-side only. Dedicated authenticated agent JWT, never a service role.
// The caller supplies a fresh token from its approved identity provider.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FIELDS="workspace_id,case_id,company_name,stage,amount_cents,currency,last_outbound,last_relevant_inbound,agreed_followup,source_ref,observed_at";
function agentClaims(token) {
  try {
    const parts=token.split(".");
    if(parts.length!==3) throw Error();
    const c=JSON.parse(Buffer.from(parts[1],"base64url").toString("utf8"));
    if(c.role!=="authenticated"||c.is_anonymous!==false||!UUID.test(c.sub)||!Number.isFinite(c.exp)||c.exp<=Date.now()/1000+30) throw Error();
    return c;
  } catch {throw new Error("Dedicated non-anonymous authenticated JWT required");}
}
export async function readSalesCases({projectUrl, publishableKey, accessToken, workspaceId, fetchImpl=fetch, pageSize=100, maxRows=5000}) {
  const base=new URL(projectUrl);
  if(base.protocol!=="https:"||!(/^[a-z0-9]+\.supabase\.co$/.test(base.hostname))||base.port||base.username||base.password||base.pathname!=="/"||base.search||base.hash) throw new Error("Invalid project URL");
  if(!UUID.test(workspaceId)||!Number.isInteger(pageSize)||pageSize<1||pageSize>500||!Number.isInteger(maxRows)||maxRows<1||maxRows>50000) throw new Error("Invalid read parameters");
  if(!/^sb_publishable_[A-Za-z0-9_-]+$/.test(publishableKey)) throw new Error("Publishable API key required");
  agentClaims(accessToken); // Local preflight only; Supabase verifies signature and RLS.
  const headers={apikey:publishableKey,Authorization:"Bearer "+accessToken,Accept:"application/json"};
  async function get(table, params) {
    const u=new URL("/rest/v1/"+table,base);
    u.search=new URLSearchParams(params);
    const res=await fetchImpl(u,{method:"GET",headers,redirect:"error",cache:"no-store",signal:AbortSignal.timeout(15000)});
    if(!res.ok) throw new Error("CRM source unavailable: HTTP "+res.status);
    const rows=await res.json();
    if(!Array.isArray(rows)) throw new Error("Unexpected CRM response");
    return rows;
  }
  async function membership() {
    const rows=await get("adam_workspace_members",{select:"workspace_id,user_id,member_role,active",workspace_id:"eq."+workspaceId,limit:"2"});
    if(rows.length!==1||rows[0].workspace_id!==workspaceId||rows[0].member_role!=="agent"||rows[0].active!==true||rows[0].user_id!==agentClaims(accessToken).sub) throw new Error("Agent membership not verified");
  }
  await membership();
  const out=[], seen=new Set();
  for(let offset=0;;) {
    const rows=await get("adam_sales_cases",{select:FIELDS,workspace_id:"eq."+workspaceId,order:"case_id.asc",limit:String(pageSize),offset:String(offset)});
    if(rows.length>pageSize) throw new Error("Invalid page size");
    for(const row of rows) {
      if(row.workspace_id!==workspaceId||typeof row.case_id!=="string"||seen.has(row.case_id)) throw new Error("CRM workspace or pagination integrity failure");
      seen.add(row.case_id);
      out.push(Object.fromEntries(FIELDS.split(",").map(k=>[k,row[k]])));
      if(out.length>maxRows) throw new Error("CRM result exceeds safe limit");
    }
    if(!rows.length) break;
    offset+=rows.length;
  }
  await membership();
  return {workspaceId,cases:out,consistency:"non-atomic; verify current evidence before action"};
}
