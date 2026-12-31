import json, os, sys, urllib.request as u
B='https://cdn.jsdelivr.net/gh/thetruetruth/quran-data-kfgqpc@main/warsh/'
def get(p): return u.urlopen(B+p, timeout=60).read()
os.makedirs('assets/fonts', exist_ok=True)
open('assets/fonts/warsh.ttf','wb').write(get('font/warsh.10.ttf'))
d=json.loads(get('data/warshData_v10.json').decode('utf-8-sig'))
q=[[int(a['sura_no']),int(str(a['aya_no'])),a['sura_name_ar'],a['aya_text'],int(str(a['page']).split('-')[0])] for a in d]
assert len(q)>6000 and q[-1][0]==114, 'بيانات ناقصة'
json.dump(q,open('assets/data/quran.json','w',encoding='utf-8'),ensure_ascii=False)
L=[l.strip() for l in open('assets/data/athman.csv',encoding='utf-8') if l.strip() and l[0]!='#']
if L:
    ix={(a[0],a[1]):i for i,a in enumerate(q)}
    s=[ix[tuple(map(int,l.split(',')))] for l in L]
    assert len(s)==480 and s[0]==0 and all(x<y for x,y in zip(s,s[1:])), 'athman.csv غير صحيح'
else: print('::warning::athman.csv فارغ: سيعرض التطبيق السور بدل الأثمان')
p='android/app/src/main/AndroidManifest.xml'
m=open(p,encoding='utf-8').read()
if 'RECORD_AUDIO' not in m:
    m=m.replace('<application','<uses-permission android:name="android.permission.INTERNET"/>\n<uses-permission android:name="android.permission.RECORD_AUDIO"/>\n<queries><intent><action android:name="android.speech.RecognitionService"/></intent></queries>\n<application',1)
    open(p,'w',encoding='utf-8').write(m.replace('android:label="warsh_taraweeh"','android:label="تراويح ورش"'))
import glob, shutil
if os.path.exists('icon.png'):
    res='android/app/src/main/res/'
    for f in glob.glob(res+'mipmap-*/ic_launcher.png'): os.remove(f)
    os.makedirs(res+'mipmap-xxxhdpi', exist_ok=True)
    shutil.copy('icon.png', res+'mipmap-xxxhdpi/ic_launcher.png')
