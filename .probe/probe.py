import urllib.request,re,sys
from concurrent.futures import ThreadPoolExecutor
U={
'cna_pol':'https://feeds.feedburner.com/rsscna/politics','cna_int':'https://feeds.feedburner.com/rsscna/intworld','cna_soc':'https://feeds.feedburner.com/rsscna/social','cna_fin':'https://feeds.feedburner.com/rsscna/finance','cna_life':'https://feeds.feedburner.com/rsscna/lifehealth',
'ltn_pol':'https://news.ltn.com.tw/rss/politics.xml','ltn_world':'https://news.ltn.com.tw/rss/world.xml','ltn_soc':'https://news.ltn.com.tw/rss/society.xml','ltn_biz':'https://news.ltn.com.tw/rss/business.xml',
'pts':'https://news.pts.org.tw/xml/newsfeed.xml','bbc':'https://feeds.bbci.co.uk/zhongwen/trad/rss.xml','udn':'https://udn.com/rssfeed/news/2/6638?ch=news','udn_int':'https://udn.com/rssfeed/news/2/7225?ch=news','ettoday':'https://feeds.feedburner.com/ettoday/realtime','rti':'https://www.rti.org.tw/rss',
'g_nation':'https://news.google.com/rss/headlines/section/topic/NATION?hl=zh-TW&gl=TW&ceid=TW:zh-Hant','g_world':'https://news.google.com/rss/headlines/section/topic/WORLD?hl=zh-TW&gl=TW&ceid=TW:zh-Hant','g_top':'https://news.google.com/rss?hl=zh-TW&gl=TW&ceid=TW:zh-Hant',
'meteo':'https://api.open-meteo.com/v1/forecast?latitude=25.04&longitude=121.56&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=Asia%2FTaipei&forecast_days=1'}
def g(kv):
    k,u=kv
    try:
        r=urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':'Jarvis/0.2 (iOS)'}),timeout=15);b=r.read().decode('utf8','replace')
        it=re.findall(r'<item[ >].*?</item>',b,re.S)
        return f"### {k} {r.status} len={len(b)} items={len(it)} root={b[:90]!r}\n"+'\n'.join(re.sub(r'\s+',' ',x)[:650] for x in it[:2])+('' if it else b[:400])
    except Exception as e: return f"### {k} FAIL {e!r}"
with ThreadPoolExecutor(8) as p:
    for x in p.map(g,U.items()): print(x)
