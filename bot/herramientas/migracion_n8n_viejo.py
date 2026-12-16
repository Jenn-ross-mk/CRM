import json, uuid, sys, urllib.request, os
BASE='https://akar-n8n.concesionariaakar.shop/api/v1'
MIG='/tmp/claude-0/s/476036729863/scratchpad/mig'
DRY = '--dry' in sys.argv

def api(method, path, body=None):
    req=urllib.request.Request(BASE+path, method=method, data=json.dumps(body).encode() if body is not None else None,
        headers={'X-N8N-API-KEY':'x','Content-Type':'application/json','Accept':'application/json'})
    with urllib.request.urlopen(req) as r: return json.loads(r.read() or b'{}')

# Versiones que entiende el n8n viejo (2.8.3), revisadas una por una contra el código de cada nodo
BAJAR = {
 'n8n-nodes-base.httpRequest': (4.5, 4.4),
 'n8n-nodes-base.postgres': (None, 2.6),
 'n8n-nodes-base.baserow': (1.1, 1),
 'n8n-nodes-base.set': (3.5, 3.4),
 'n8n-nodes-base.scheduleTrigger': (1.4, 1.3),
 'n8n-nodes-base.executeWorkflowTrigger': (1.3, 1.1),
 '@n8n/n8n-nodes-langchain.chatTrigger': (1.5, 1.4),
 '@n8n/n8n-nodes-langchain.memoryPostgresChat': (1.4, 1.3),
 '@n8n/n8n-nodes-langchain.openAi': (2.3, 2.1),
}
# Credenciales: las que ya existen en el n8n viejo se reutilizan; las propias del bot V1 se crean aparte
CRED = {
 'baserowApi': {'id':'ZtfLIfEiguJLoJ47','name':'Baserow account'},
 'openAiApi': {'id':'umANoMCj2FYcuz3X','name':'Open AI'},
}
NUEVAS = {'postgres':'V1 · CRM prueba','supabaseApi':'V1 · Supabase','whatsAppApi':'V1 · WhatsApp bot V1','whatsAppTriggerApi':'V1 · WhatsApp OAuth'}
existentes = {}
for c in api('GET','/credentials?limit=250')['data']: existentes[(c['type'],c['name'])]=c['id']

def adaptar(nodes):
    for n in nodes:
        t=n['type']
        if t in BAJAR:
            desde,hasta=BAJAR[t]
            if n['typeVersion']>hasta: n['typeVersion']=hasta
        if n.get('webhookId'): n['webhookId']=str(uuid.uuid4())
        for k in list((n.get('credentials') or {}).keys()):
            if k in CRED: n['credentials'][k]=dict(CRED[k])
            elif k in NUEVAS:
                nombre=NUEVAS[k]; cid=existentes.get((k,nombre))
                n['credentials'][k]={'id':cid,'name':nombre} if cid else {'name':nombre}
            else: raise SystemExit('credencial sin mapear: '+k)
    return nodes

PREF='V1 · '
todos = {w['name']:w['id'] for w in api('GET','/workflows?limit=250')['data']}
nuevos = {}
subs = ['02','04','05','08','10','meta']
for s in subs:
    d=json.load(open(f'{MIG}/{s}.json'))
    nombre=PREF+d['name']
    if nombre in todos: nuevos[d['src_id']]=(todos[nombre],nombre); print('ya existe',nombre); continue
    body={'name':nombre,'nodes':adaptar(d['nodes']),'connections':d['connections'],'settings':{'executionOrder':'v1'}}
    if DRY: print('crearía',nombre); nuevos[d['src_id']]=('NEW_'+s,nombre); continue
    r=api('POST','/workflows',body); nuevos[d['src_id']]=(r['id'],nombre); print('creado',nombre,r['id'])

w=json.load(open(f'{MIG}/botv1_raw.json'))['workflow']
for n in w['nodes']:
    if n['type'].endswith('toolWorkflow'):
        rl=n['parameters']['workflowId']; nid,nom=nuevos[rl['value']]
        rl.update({'value':nid,'cachedResultUrl':'/workflow/'+nid,'cachedResultName':nom})
nombre=PREF+'bot V1'
s=json.dumps(w)
for viejo in nuevos: assert viejo not in s, viejo
body={'name':nombre,'nodes':adaptar(w['nodes']),'connections':w['connections'],
      'settings':{'executionOrder':'v1','timezone':'America/Argentina/Buenos_Aires','callerPolicy':'workflowsFromSameOwner'}}
if nombre in todos: print('ya existe',nombre)
elif DRY: print('crearía',nombre, len(body['nodes']),'nodos')
else:
    r=api('POST','/workflows',body); print('creado',nombre,r['id'])
