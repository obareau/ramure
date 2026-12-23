#!/usr/bin/env python3
"""docs/GUIDE.md -> page web lue par le menu Aide. Usage : make_guide.py GUIDE.md dossier_de_sortie"""
import html, os, re, shutil, sys

CSS = """
:root{--bg:#f3eee3;--ink:#171512;--dim:#6d655a;--line:#cfc6b6;--acc:#b84a00;--card:#e8e0d1}
@media(prefers-color-scheme:dark){:root{--bg:#141311;--ink:#ece6da;--dim:#a39a8c;--line:#3a3631;--acc:#f97316;--card:#211f1c}}
body{background:var(--bg);color:var(--ink);font:15px/1.65 Menlo,monospace;max-width:46rem;margin:0 auto;padding:3rem 1.25rem 6rem}
h1,h2,h3{line-height:1.25;text-wrap:balance}h1{font-size:2rem}
h2{font-size:1.35rem;margin-top:3.5rem;padding-top:1rem;border-top:3px solid var(--acc)}h3{font-size:1.05rem;margin-top:2.2rem;color:var(--acc)}
a{color:var(--acc)}code{background:var(--card);padding:.1em .35em;border-radius:3px}
pre{background:var(--card);padding:1rem;border-radius:5px;overflow-x:auto}pre code{padding:0}
img{max-width:100%;border-radius:6px}li{margin:.35rem 0}
table{border-collapse:collapse;width:100%}td,th{text-align:left;vertical-align:top;padding:.5rem .8rem .5rem 0;border-bottom:1px solid var(--line)}th{color:var(--dim)}
"""

def slug(t): return re.sub(r"[^\w\- ]", "", t.lower()).replace(" ", "-")

def inline(t):
    codes = []
    t = re.sub(r"`([^`]+)`", lambda m: codes.append(m[1]) or f"\0{len(codes) - 1}\0", t)
    t = html.escape(t, quote=False)
    t = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)", r'<img src="\2" alt="\1">', t)
    t = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', t)
    t = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", t)
    return re.sub("\0(\\d+)\0", lambda m: "<code>" + html.escape(codes[int(m[1])]) + "</code>", t)

def convert(md):
    out, kind, code = [], None, None
    def close():
        nonlocal kind
        if kind: out.append(f"</{kind}>")
        kind = None
    def enter(k):
        nonlocal kind
        if kind != k: close(); out.append(f"<{k}>"); kind = k
    for l in md.splitlines():
        if l.startswith("```"):
            if code is None: close(); code = []
            else: out.append("<pre><code>" + html.escape("\n".join(code)) + "</code></pre>"); code = None
        elif code is not None: code.append(l)
        elif m := re.match(r"(#+) (.*)", l):
            close(); n = len(m[1]); out.append(f'<h{n} id="{slug(m[2])}">{inline(m[2])}</h{n}>')
        elif l.startswith("- "): enter("ul"); out.append(f"<li>{inline(l[2:])}</li>")
        elif m := re.match(r"\d+\. (.*)", l): enter("ol"); out.append(f"<li>{inline(m[1])}</li>")
        elif l.startswith("|"):
            cells = [c.strip() for c in l.strip("|").split("|")]
            if all(set(c) <= set("-:") for c in cells): continue
            tag = "td" if kind == "table" else "th"
            enter("table"); out.append("<tr>" + "".join(f"<{tag}>{inline(c)}</{tag}>" for c in cells) + "</tr>")
        elif not l.strip(): close()
        else: close(); out.append(f"<p>{inline(l)}</p>")
    close()
    return "\n".join(out)

src, dst = sys.argv[1], sys.argv[2]
md = open(src, encoding="utf-8").read()
body = convert(md)
ids = set(re.findall(r' id="([^"]+)"', body))
for a in re.findall(r'href="#([^"]+)"', body):
    if a not in ids: sys.exit(f"lien mort dans le guide : #{a}")
os.makedirs(dst, exist_ok=True)
for i in re.findall(r'<img src="([^"]+)"', body): shutil.copy(os.path.join(os.path.dirname(src), i), dst)
with open(os.path.join(dst, "guide.html"), "w", encoding="utf-8") as f:
    f.write(f'<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Guide de Ramure</title><style>{CSS}</style></head><body>\n{body}\n</body></html>\n')
