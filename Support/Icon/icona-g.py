# Genera Support/ArqPad.icon (proposta G e varianti F, H, I): python3 -I Support/Icon/icona-g.py <cartella di uscita>
import sys, os, math
here = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(here, "icona-forme.py")).read().split("GOLD = ")[0])
GOLD = "#F2C230"; GRAPH = "#3A3A3C"; TIP = "#C9971A"
def dots(step=128, r=13, start=128):
    return ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{GRAPH}" fill-opacity="0.38"/>' for x in range(start, 1024, step) for y in range(start, 1024, step))
def grid(step=128):
    v = ''.join(f'<rect x="{x-3}" y="0" width="6" height="1024" fill="{GRAPH}" fill-opacity="0.22"/>' for x in range(step, 1024, step))
    h = ''.join(f'<rect x="0" y="{y-3}" width="1024" height="6" fill="{GRAPH}" fill-opacity="0.22"/>' for y in range(step, 1024, step))
    return v + h
def lines(step=150):
    return ''.join(f'<rect x="0" y="{y-4}" width="1024" height="8" fill="{GRAPH}" fill-opacity="0.28"/>' for y in range(step+60, 1024, step))
def stroke(d, w=84):
    return f'<path d="{d}" fill="none" stroke="{GOLD}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>'
def pencil_at_tip(tx, ty, L, W, angle):
    a = math.radians(angle)
    return pencil(tx - L/2*math.cos(a), ty - L/2*math.sin(a), L, W, angle, GOLD, TIP)
bg = {"fill": {"automatic-gradient": p3("#FAF8F3")},
      "fill-specializations": [{"appearance": "dark", "value": {"automatic-gradient": p3("#1C1C1E")}}]}
def make(name, back, d, pen, darkback=p3("#FFFFFF", 0.38)):
    write(name, {"fondo": back, "tratto": stroke(d), "matita": pen}, dict(bg, groups=[
        group([layer("matita")], specular="outside", translucency=0.15),
        group([layer("tratto")], specular="outside", translucency=0.1),
        group([layer("fondo", dark=darkback)], translucency=0.0, shadow=0.0)]))
scr = "M210 520 C 280 300, 400 280, 425 390 S 385 640, 500 590 S 630 330, 700 380"
# F: E a tutta icona
make("F", dots(), scr, pencil(690, 700, 600, 116, -45, GOLD, TIP))
# G: il tratto finisce sulla punta della matita, come mentre si scrive
make("G", dots(), "M170 600 C 240 380, 350 360, 375 470 S 335 720, 450 670 S 560 430, 620 470", pencil_at_tip(640, 520, 520, 112, -135))
# H: quadretti al posto dei puntini
make("H", grid(), scr, pencil(690, 700, 600, 116, -45, GOLD, TIP), darkback=p3("#FFFFFF", 0.22))
# I: righe del quaderno
make("I", lines(), scr, pencil(690, 700, 600, 116, -45, GOLD, TIP), darkback=p3("#FFFFFF", 0.25))
