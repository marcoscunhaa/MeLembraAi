import os,subprocess,sys
D=os.path.dirname(os.path.abspath(__file__))
DEFS='''<defs>
<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3B1A8F"/><stop offset=".55" stop-color="#1E0B5E"/><stop offset="1" stop-color="#10053A"/></linearGradient>
<radialGradient id="glow" cx=".62" cy=".38" r=".6"><stop offset="0" stop-color="#FF3D9A" stop-opacity=".55"/><stop offset="1" stop-color="#FF3D9A" stop-opacity="0"/></radialGradient>
<linearGradient id="tag" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FF2E93"/><stop offset=".5" stop-color="#FF6A2B"/><stop offset="1" stop-color="#FFC21F"/></linearGradient>
<linearGradient id="ping" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5CF2E0"/><stop offset="1" stop-color="#22B8F5"/></linearGradient>
<filter id="sh" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="18" stdDeviation="22" flood-color="#000" flood-opacity=".45"/></filter>
<mask id="holes"><rect width="1024" height="1024" fill="#fff"/><circle cx="512" cy="372" r="46" fill="#000"/></mask>
</defs>'''
def symbol(mono=False):
    fill='#000' if mono else 'url(#tag)'
    ping='#000' if mono else 'url(#ping)'
    line='#fff' if not mono else '#fff'
    body=f'''<g mask="url(#holes)"><polygon points="512,236 668,392 668,770 356,770 356,392" fill="{fill}" stroke="{fill}" stroke-width="64" stroke-linejoin="round"/></g>'''
    if False:
        body+='''<g mask="url(#holes)" opacity=".16"><polygon points="512,236 356,392 356,770 512,770" fill="#fff" stroke="#fff" stroke-width="64" stroke-linejoin="round" clip-path="inset(0)"/></g>'''
    # price history line inside tag
    hist='<polyline points="414,716 504,648 572,676 634,572" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/><g fill="#fff"><circle cx="414" cy="716" r="22"/><circle cx="504" cy="648" r="22"/><circle cx="572" cy="676" r="22"/><circle cx="634" cy="572" r="30"/></g>'
    if mono: hist=hist.replace('stroke="#fff"','stroke="#fff"')
    arcs=f'''<g fill="none" stroke="{ping}" stroke-width="30" stroke-linecap="round">
<path d="M584,300 A 120 120 0 0 1 584,444" transform="translate(0,0)" opacity="0"/></g>'''
    # ping waves emanating from hole to upper-right, drawn in tag local coords (before rotation)
    waves=f'''<g fill="none" stroke="{ping}" stroke-width="30" stroke-linecap="round">
<path d="M610,300 A 120 120 0 0 1 610,444" transform="rotate(0 512 372)"/>
<path d="M654,250 A 190 190 0 0 1 654,494"/></g>'''
    return body,hist,waves
def art(mono=False,scale=1.0,withbg=False):
    body,hist,waves=symbol(mono)
    # waves positioned right of the hole: use arcs centered on hole
    cx,cy=512,372
    import math
    def arc(r,a0,a1):
        p=lambda a:(cx+r*math.cos(math.radians(a)),cy+r*math.sin(math.radians(a)))
        x0,y0=p(a0);x1,y1=p(a1)
        return f'M{x0:.1f},{y0:.1f} A{r},{r} 0 0 1 {x1:.1f},{y1:.1f}'
    ping='#000' if mono else 'url(#ping)'
    return body,hist,ping,arc
def build(kind):
    body,hist,ping,arc=art(kind=='mono')
    # rotate symbol so tag tilts right; waves sit at upper-right of the hole after rotation
    rot=-0  
    cx,cy=512,372
    w=f'<g fill="none" stroke="{ping}" stroke-width="30" stroke-linecap="round"><path d="{arc(158,-132,-48)}"/><path d="{arc(228,-125,-55)}" opacity=".8"/></g>'
    inner=f'<g transform="rotate(30 512 512) translate(0,70)">{body}{hist}{w}</g>'
    s={'tile':1,'fg':.78,'mono':.78}.get(kind,1)
    inner=f'<g transform="translate(512 512) scale({s}) translate(-512 -512)"><g filter="{"url(#sh)" if kind!="mono" else "none"}">{inner}</g></g>'
    if kind=='tile':
        bg='<rect width="1024" height="1024" rx="232" fill="url(#bg)"/><rect width="1024" height="1024" rx="232" fill="url(#glow)"/>'
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{DEFS}{bg}{inner}</svg>'
    if kind=='bg':
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{DEFS}<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/></svg>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{DEFS}{inner}</svg>'
os.makedirs(D+'/svg',exist_ok=True)
for k in['tile','fg','bg','mono']:
    open(f'{D}/svg/{k}.svg','w').write(build(k))
