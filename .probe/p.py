import urllib.request,re
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 27_3 like Mac OS X) Jarvis/0.6'
def get(u):return urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':UA,'Accept-Language':'zh-TW'}),timeout=25).read().decode('utf8','replace')
for n,u,k in(('台北','https://service119.tfd.gov.tw/service119/accCase','執行狀況'),('台中','https://www.fire.taichung.gov.tw/caselist/index.asp?Parser=99,8,226','派遣分隊'),('彰化','https://www.chfd.gov.tw/RealInfo/index.aspx?Parser=99,3,29','派遣分隊')):
    b=get(u);b=re.sub(r'<script.*?</script>|<style.*?</style>','',b,flags=re.S);i=b.find(k);print('###',n,i,re.sub(r'\s+',' ',b[max(0,i-500):i+2300]))
    print('ajax',re.findall(r'(?:url|href)\s*[:=]\s*["\']([^"\']*(?:acc|case|Case|list)[^"\']*)',get(u))[:12])
h=get('https://e.ntpc.gov.tw/');js=re.findall(r'src="([^"]+\.js)"',h);print('### ntpc',js)
for j in js:
    if j.startswith('/') or j.startswith('.'):
        s=get('https://e.ntpc.gov.tw/'+j.lstrip('./'));print(len(s),sorted(set(re.findall(r'["\'`](/?[\w./-]*api[\w./-]*)["\'`]',s,re.I)))[:40])
