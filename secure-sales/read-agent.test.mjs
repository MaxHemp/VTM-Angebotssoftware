import test from "node:test";
import assert from "node:assert/strict";
import {readSalesCases} from "./read-agent.mjs";
const ws="10000000-0000-0000-0000-000000000001", user="00000000-0000-0000-0000-000000000001";
const token=(overrides={})=>"e30."+Buffer.from(JSON.stringify({role:"authenticated",is_anonymous:false,sub:user,exp:Date.now()/1000+3600,...overrides})).toString("base64url")+".fixture";
const member={workspace_id:ws,user_id:user,member_role:"agent",active:true};
const row={workspace_id:ws,case_id:"A",company_name:"Synthetic A",private_field:"never return"};
const response=(rows,status=200)=>new Response(JSON.stringify(rows),{status,headers:{"Content-Type":"application/json"}});
function fixture(overrides={}) {
 const calls=[];
 const opts={projectUrl:"https://fixture.supabase.co",publishableKey:"sb_publishable_fixture",accessToken:token(),workspaceId:ws,
 fetchImpl:async(url,init)=>{calls.push({url,init});return response(url.pathname.endsWith("members")?[member]:url.searchParams.get("offset")==="0"?[row]:[]);},...overrides};
 return {calls,opts};
}
test("read only, scoped, explicit fields",async()=>{
 const {calls,opts}=fixture();const result=await readSalesCases(opts);
 assert.equal(result.cases.length,1);assert.equal(result.cases[0].case_id,"A");assert.ok(!("private_field" in result.cases[0]));
 assert.ok(calls.every(c=>c.init.method==="GET"&&c.init.redirect==="error"&&c.url.searchParams.get("workspace_id")==="eq."+ws));
 assert.equal(calls.length,4);
});
test("reject non-Supabase origin, secret keys, expired or privileged JWTs",async()=>{
 for(const bad of [{projectUrl:"https://evil.example"},{publishableKey:"sb_secret_fixture"},{accessToken:token({role:"service_role"})},{accessToken:token({is_anonymous:true})},{accessToken:token({exp:0})}]) {
 const {calls,opts}=fixture(bad);await assert.rejects(readSalesCases(opts));assert.equal(calls.length,0);
 }
});
test("reject inactive or staff membership",async()=>{
 for(const m of [{...member,active:false},{...member,member_role:"staff"},{...member,user_id:ws}]) {
 const {opts}=fixture({fetchImpl:async()=>response([m])});await assert.rejects(readSalesCases(opts),/membership/);
 }
});
test("reject cross-workspace result",async()=>{
 const {opts}=fixture({fetchImpl:async u=>response(u.pathname.endsWith("members")?[member]:[{...row,workspace_id:user}])});await assert.rejects(readSalesCases(opts),/integrity/);
});
test("reject duplicates and propagate source error",async()=>{
 const {opts}=fixture({fetchImpl:async u=>response(u.pathname.endsWith("members")?[member]:[row,row])});await assert.rejects(readSalesCases(opts),/integrity/);
 const a=fixture({fetchImpl:async()=>response({},403)});await assert.rejects(readSalesCases(a.opts),/403/);
});
test("recheck membership before returning",async()=>{
 let n=0;const {opts}=fixture({fetchImpl:async u=>response(u.pathname.endsWith("members")?(++n===1?[member]:[]):[])});await assert.rejects(readSalesCases(opts),/membership/);
});
test("bounded results",async()=>{
 const {opts}=fixture({maxRows:1,fetchImpl:async u=>response(u.pathname.endsWith("members")?[member]:[row,{...row,case_id:"B"}])});await assert.rejects(readSalesCases(opts),/limit/);
});
