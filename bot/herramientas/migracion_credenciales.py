import json, urllib.request
BASE='https://akar-n8n.concesionariaakar.shop/api/v1'
def api(m,p,b=None):
    r=urllib.request.Request(BASE+p,method=m,data=json.dumps(b).encode() if b is not None else None,headers={'X-N8N-API-KEY':'x','Content-Type':'application/json'})
    with urllib.request.urlopen(r) as x: return json.loads(x.read() or b'{}')
NUEVAS={'baserowApi':'V1 · Baserow','openAiApi':'V1 · OpenAI','postgres':'V1 · CRM prueba','supabaseApi':'V1 · Supabase','whatsAppApi':'V1 · WhatsApp bot V1','whatsAppTriggerApi':'V1 · WhatsApp OAuth'}
creds={(c['type'],c['name']):c['id'] for c in api('GET','/credentials?limit=250')['data']}
OK_SETTINGS={'executionOrder','timezone','callerPolicy','saveExecutionProgress','saveManualExecutions','saveDataErrorExecution','saveDataSuccessExecution','executionTimeout','errorWorkflow','callerIds'}
for w in api('GET','/workflows?limit=250')['data']:
    if not w['name'].startswith('V1 · '): continue
    cambios=0; pendientes=set()
    for n in w['nodes']:
        for t,c in (n.get('credentials') or {}).items():
            if t not in NUEVAS: continue
            cid=creds.get((t,NUEVAS[t]))
            if not cid: pendientes.add(NUEVAS[t]); continue
            if c.get('id')!=cid: n['credentials'][t]={'id':cid,'name':NUEVAS[t]}; cambios+=1
    if cambios:
        api('PUT','/workflows/'+w['id'],{'name':w['name'],'nodes':w['nodes'],'connections':w['connections'],'settings':{k:v for k,v in w['settings'].items() if k in OK_SETTINGS}})
    print(w['name'],'| actualizados:',cambios,'| faltan:',sorted(pendientes))
