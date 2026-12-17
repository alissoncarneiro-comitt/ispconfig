#!/usr/bin/env python3
"""Achata os snippets nginx do repo (resolve 'include ...snippets/ispconfig-stack/...') e grava no painel
(tabela directive_snippets). O ISPConfig bloqueia 'include' no campo nginx (security/nginx_directives.blacklist),
entao o texto precisa ir inline. Valida cada snippet contra a propria blacklist antes de gravar.
Uso (root, no servidor): python3 -I tools/sync-directive-snippets.py [--dry-run]"""
import re, subprocess, sys
BASE = "/etc/nginx/snippets/ispconfig-stack/"
SNIPS = {
    "WordPress (com cache)": ["wp-microcache.conf", "wordpress.conf"],
    "WordPress (sem cache)": ["wordpress.conf"],
    "Laravel": ["laravel.conf"],
    "center-ao (WordPress)": ["sites/center-ao.conf"],
    "cursoieps (WordPress)": ["sites/cursoieps.conf"],
    "area-do-aluno (app PHP)": ["sites/area-do-aluno.conf"],
    "nvraq (site estatico)": ["sites/nvraq.conf"],
    "spday (Node/PM2)": ["sites/spday.conf"],
}
INC = re.compile(r"^\s*include\s+" + re.escape(BASE) + r"([^;\s]+);\s*$")

def flatten(name, depth=0):
    if depth > 3: raise SystemExit("include aninhado demais: " + name)
    out = []
    for line in open(BASE + name, encoding="utf-8").read().splitlines():
        m = INC.match(line)
        if m: out.append(flatten(m.group(1), depth + 1)); continue
        if line.lstrip().startswith("#") or not line.strip(): continue
        out.append(line.rstrip())
    return "\n".join(out)

def blacklist():
    rx = []
    for l in open("/usr/local/ispconfig/security/nginx_directives.blacklist"):
        l = l.rstrip("\n")
        if not l: continue
        m = re.match(r"^/(.*)/([a-z]*)$", l)
        fl = sum({"i": re.I, "m": re.M, "s": re.S}.get(c, 0) for c in m.group(2))
        rx.append(re.compile(m.group(1), fl))
    return rx

def sql(q): return subprocess.run(["mysql", "-N", "-B", "dbispconfig", "-e", q], check=True, capture_output=True, text=True).stdout
dry = "--dry-run" in sys.argv
bl = blacklist()
for title, parts in SNIPS.items():
    text = "\n\n".join(flatten(p) for p in parts) + "\n"
    hits = [r.pattern[:40] for r in bl if r.search(text)]
    if hits: raise SystemExit("BLOQUEADO pela blacklist (%s): %s" % (title, hits))
    print("%-24s %5d bytes  blacklist OK" % (title, len(text)))
    if dry: continue
    n = sql("select count(*) from directive_snippets where name='%s' and type='nginx'" % title.replace("'", "''")).strip()
    if n == "0":
        sql("insert into directive_snippets (sys_userid,sys_groupid,sys_perm_user,sys_perm_group,sys_perm_other,name,type,snippet,customer_viewable,active) "
            "values (1,1,'riud','riud','','%s','nginx','','y','y')" % title.replace("'", "''"))
    elif n != "1": raise SystemExit("snippet '%s' duplicado no painel" % title)
    sql("update directive_snippets set snippet=UNHEX('%s') where name='%s' and type='nginx'" % (text.encode().hex(), title.replace("'", "''")))
print("ok" if not dry else "dry-run: nada gravado")
