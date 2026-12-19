import json, os, sys, math
OUT = sys.argv[1]

def svg(body):
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<svg version="1.1" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">\n{body}\n</svg>\n'

def p3(hexs, a=1.0):
    h = hexs.lstrip('#'); r,g,b = [int(h[i:i+2],16)/255 for i in (0,2,4)]
    return f"display-p3:{r:.5f},{g:.5f},{b:.5f},{a:.5f}"

def layer(name, dark=None, glass=None):
    l = {"image-name": name + ".svg", "name": name, "position": {"scale": 1, "translation-in-points": [0, 0]}}
    if dark: l["fill-specializations"] = [{"appearance": "dark", "value": {"solid": dark}}]
    if glass is not None: l["glass"] = glass
    return l

def group(layers, specular="inside", translucency=0.25, shadow=0.45, blur=None):
    g = {"layers": layers, "lighting": "combined", "specular": specular,
         "shadow": {"kind": "neutral", "opacity": shadow},
         "translucency": {"enabled": True, "value": translucency}}
    if blur is not None: g["blur-material"] = blur
    return g

def pencil(cx, cy, length, width, angle, color, tipcolor):
    # matita: corpo arrotondato in fondo, punta a triangolo; disegnata orizzontale e ruotata
    w = width; L = length; r = w/2
    x0 = -L/2; x1 = L/2 - w*1.1
    body = f'<path d="M{x1} {-r} L{x0+r} {-r} A{r} {r} 0 0 0 {x0+r} {r} L{x1} {r} Z" fill="{color}"/>'
    tip = f'<path d="M{x1-1} {-r} L{L/2} 0 L{x1-1} {r} Z" fill="{tipcolor}"/>'
    return f'<g transform="translate({cx} {cy}) rotate({angle})">{body}{tip}</g>'

def write(name, files, doc):
    d = os.path.join(OUT, name + ".icon"); os.makedirs(os.path.join(d, "Assets"), exist_ok=True)
    for fn, body in files.items():
        open(os.path.join(d, "Assets", fn + ".svg"), "w").write(svg(body))
    doc["supported-platforms"] = {"squares": "shared"}
    json.dump(doc, open(os.path.join(d, "icon.json"), "w"), indent=2)

GOLD = "#F2C230"; GRAPH = "#3A3A3C"
# A: foglio bianco con righe e matita d'oro
write("A", {
  "foglio": '<rect x="250" y="180" width="524" height="664" rx="96" fill="#FFFFFF"/>',
  "righe": ''.join(f'<rect x="330" y="{y}" width="{w}" height="34" rx="17" fill="{GRAPH}" fill-opacity="0.55"/>' for y, w in [(330,364),(440,364),(550,240)]),
  "matita": pencil(560, 640, 520, 96, -45, GOLD, "#C9971A"),
}, {
  "fill": {"automatic-gradient": p3("#F4F1EA")},
  "fill-specializations": [{"appearance": "dark", "value": {"automatic-gradient": p3("#2C2C2E")}}],
  "groups": [
    group([layer("matita")], specular="outside", translucency=0.15),
    group([layer("righe", dark=p3("#FFFFFF", 0.7))], translucency=0.2, shadow=0.0),
    group([layer("foglio", dark=p3("#FFFFFF", 0.16))], translucency=0.35),
  ]})

# B: fondo oro, foglio di vetro con righe grafite
write("B", {
  "foglio": '<rect x="232" y="196" width="560" height="632" rx="104" fill="#FFFFFF"/>',
  "righe": ''.join(f'<rect x="322" y="{y}" width="{w}" height="38" rx="19" fill="{GRAPH}"/>' for y, w in [(350,380),(470,380),(590,250)]),
}, {
  "fill": {"automatic-gradient": p3("#F5C84B")},
  "fill-specializations": [{"appearance": "dark", "value": {"automatic-gradient": p3("#1C1C1E")}}],
  "groups": [
    group([layer("righe", dark=p3(GOLD))], translucency=0.1, shadow=0.0),
    group([layer("foglio", dark=p3("#FFFFFF", 0.14))], translucency=0.4),
  ]})

# C: quadretti a puntini e un tratto d'oro scritto a mano
dots = ''.join(f'<circle cx="{x}" cy="{y}" r="13" fill="{GRAPH}" fill-opacity="0.35"/>' for x in range(192, 900, 128) for y in range(192, 900, 128))
stroke = '<path d="M250 640 C 330 420, 430 380, 470 470 S 420 700, 520 650 S 660 380, 720 430 S 700 640, 790 600" fill="none" stroke="#F2C230" stroke-width="78" stroke-linecap="round" stroke-linejoin="round"/>'
write("C", {"puntini": dots, "tratto": stroke}, {
  "fill": {"automatic-gradient": p3("#FAF8F3")},
  "fill-specializations": [{"appearance": "dark", "value": {"automatic-gradient": p3("#1C1C1E")}}],
  "groups": [
    group([layer("tratto")], specular="outside", translucency=0.1),
    group([layer("puntini", dark=p3("#FFFFFF", 0.35))], translucency=0.0, shadow=0.0),
  ]})
