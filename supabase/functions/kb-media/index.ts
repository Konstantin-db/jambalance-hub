import {createClient} from 'npm:@supabase/supabase-js@2'
Deno.serve(async req=>{
 const headers={'Content-Type':'application/json','Cache-Control':'no-store'}
 try{
 const auth=req.headers.get('authorization')||''
 if(!auth.startsWith('Bearer '))throw Error()
 const {id,n}=await req.json()
 if(!Number.isSafeInteger(id)||!Number.isInteger(n))throw Error()
 const url=Deno.env.get('SUPABASE_URL')!
 const db=createClient(url,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:auth}}})
 const {data:{user}}=await db.auth.getUser(auth.slice(7))
 if(!user)throw Error()
 let ok=false
 for(const table of ['kb_docs','kb_work']){
 const {data}=await db.from(table).select('body').eq('id',id).maybeSingle()
 if(data?.body.blocks.some((b:{n:number})=>b.n===n)){ok=true;break}
 }
 if(!ok)throw Error()
 const admin=createClient(url,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
 const {data}=await admin.from('kb_sources').select('source,path').eq('n',n).single()
 if(!data)throw Error()
 const resp=await fetch('https://cloud-api.yandex.net/v1/disk/public/resources/download?'+new URLSearchParams({public_key:data.source,path:data.path}))
 const {href}=await resp.json()
 if(!href?.startsWith('https://'))throw Error()
 return Response.json({url:href},{headers})
 }catch{return new Response('{}',{status:403,headers})}
})