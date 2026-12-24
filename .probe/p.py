import urllib.request,ssl,re,json
from urllib.parse import urlparse
from concurrent.futures import ThreadPoolExecutor
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 27_3 like Mac OS X) Jarvis/0.6'
DTS=dict(高雄='119dts.fdkc.gov.tw',台南='119dts.tncfd.gov.tw',屏東='ptloc119.ptfire.gov.tw',澎湖='119dts.phfd.gov.tw',宜蘭='nfa119.e-land.gov.tw',新竹市='119.hcfd.gov.tw',台東='dt.ttfd.gov.tw',基隆='klc-dt.klfd.klcg.gov.tw',雲林='119.ylfire.gov.tw',苗栗='119mlfire.mlfd.gov.tw')
U={k:f'https://{h}/DTS/caselist/html' for k,h in DTS.items()}
U.update(新北='https://e.ntpc.gov.tw/',台北='https://service119.tfd.gov.tw/service119/accCase',台中='https://www.fire.taichung.gov.tw/caselist/index.asp?Parser=99,8,226',彰化='https://www.chfd.gov.tw/RealInfo/index.aspx?Parser=99,3,29',南投='https://www.ntfd.gov.tw/index.php?act=caselist',桃園='https://www.tyfd.gov.tw/cht/index.php?act=caselist',嘉義縣='https://cycfb.cyhg.gov.tw/DisasterPrevent.aspx?n=5F10482409025004&sms=ED4E0CDDC2EA92E6',
 pbs='https://rtr.pbs.gov.tw/NMP103_PbsWS/resources/roadData/opendata',pbs2='https://od.moi.gov.tw/MOI/v1/pbs',ncdr='https://alerts.ncdr.nat.gov.tw/JSONAtomFeed.ashx',ncdr_active='https://alerts.ncdr.nat.gov.tw/JSONAtomFeeds.ashx',
 gsearch='https://news.google.com/rss/search?q=%E6%A1%83%E5%9C%92%20(%E6%BF%83%E7%85%99%20OR%20%E7%81%AB%E8%AD%A6)%20when%3A1d&hl=zh-TW&gl=TW&ceid=TW:zh-Hant',
 meteo='https://api.open-meteo.com/v1/forecast?latitude=24.99&longitude=121.30&minutely_15=precipitation,snowfall&hourly=precipitation,precipitation_probability,snowfall&forecast_days=3&forecast_minutely_15=8&timezone=auto&timeformat=unixtime')
def get(u,n=None):
    r=urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':UA,'Accept-Language':'zh-TW'}),timeout=20);return r.status,r.read().decode('utf8','replace')
def f(kv):
    k,u=kv;o=f'### {k} {u[:75]}\n';p=urlparse(u)
    try: s,r=get(f'{p.scheme}://{p.netloc}/robots.txt'); o+='robots: '+(re.sub(r'\s+',' ',r)[:160] if 'gent' in r else f'none({s})')+'\n'
    except Exception as e:o+=f'robots: {type(e).__name__} {str(e)[:60]}\n'
    try:
        s,b=get(u);o+=f'{s} len={len(b)}\n'
        rows=re.findall(r'<tr.*?</tr>',b,re.S|re.I)
        if '<html' in b[:3000].lower() and rows:
            o+=f'rows={len(rows)}\n'+'\n'.join(' | '.join(re.sub(r'<[^>]+>|\s+',' ',c).strip()[:45] for c in re.findall(r'<t[dh].*?</t[dh]>',x,re.S|re.I)) for x in rows[:5])+'\nRAW '+re.sub(r'\s+',' ',rows[min(2,len(rows)-1)])[:500]
        else:o+=re.sub(r'\s+',' ',b)[:900]
    except Exception as e:o+=f'FAIL {type(e).__name__} {str(e)[:120]}'
    return o
with ThreadPoolExecutor(8) as x:
    for r in x.map(f,U.items()):print(r)
