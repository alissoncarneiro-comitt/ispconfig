#!/usr/bin/env python3
"""Analise SOMENTE LEITURA de dumps .sql/.sql.gz (WordPress ou nao). Nao importa nem executa nada.
Uso: python3 -I tools/scan-db.py DUMP [DUMP...]   -> relatorio markdown em stdout. CPF e e-mail saem mascarados."""
import gzip, re, sys, os
from collections import Counter, defaultdict

TARGETS = ("codigorecargas.com", "sexpin.net")
SAFE_EMBED = re.compile(r"(vimeo|youtube|youtu\.be|google|facebook|soundcloud|twitter|instagram|vzaar|spotify|wordpress|wp\.com|"
                        r"center-ao|center\.ao|linkedin|tiktok|dailymotion|flickr|slideshare|scribd|issuu|pinterest|ted\.com)", re.I)
PATTERNS = {
    "eval(": r"\beval\s*\(", "base64_decode": r"base64_decode", "document.write(unescape": r"document\.write\(\s*unescape",
    "fromCharCode": r"String\.fromCharCode", "<script src externo": r"<script[^>]+src=[\"']?\\*[\"']?https?://",
    "link escondido (display:none + <a>)": r"display:\s*none[^>]*>[^<]{0,80}<a ",
}
SPAM = {"viagra": r"\bviagra\b", "cialis": r"\bcialis\b", "casino/poker": r"\b(casino|poker)\b", "porn/xxx": r"\b(porn\w*|xxx)\b",
        "apostas/bet": r"\b(bet365|apostas? online|jogo do tigrinho)\b", "replica/falsificados": r"replica watches|louis vuitton|nike air"}
TOK = re.compile(r"\(|\)|,|'(?:[^'\\]|\\.)*'|[^,()']+")

def mask_email(e): u, _, d = e.partition("@"); return (u[:2] + "***@" + d) if d else e
def mask_login(l): return re.sub(r"\d", "#", l) if re.fullmatch(r"[\d.\-/]+", l) else l
def unq(s): return s[1:-1].replace("\\'", "'").replace('\\"', '"').replace("\\\\", "\\") if s.startswith("'") else s

def tuples(body):
    row, depth, out = [], 0, []
    for m in TOK.finditer(body):
        t = m.group(0)
        if t == "(" and depth == 0: depth = 1; row = []
        elif t == ")" and depth == 1: out.append(row); depth = 0
        elif t == "," and depth == 1: pass
        elif depth == 1: row.append(unq(t.strip()) if t.startswith("'") else t.strip())
    return out

def opener(p): return gzip.open(p, "rt", encoding="utf-8", errors="replace") if p.endswith(".gz") else open(p, encoding="utf-8", errors="replace")

def detect_prefix(path):
    names = {l.split("`")[1] for l in opener(path) if l.startswith("CREATE TABLE `")}
    cand = [t[:-5] for t in names if t.endswith("users") and t[:-5] + "usermeta" in names and t[:-5] + "options" in names]
    return min(cand, key=len) if cand else None

def scan(path):
    prefix, tables, cols, cur = detect_prefix(path), [], {}, None
    users, caps, opts, plugins = {}, {}, {}, []
    pat = {k: re.compile(v, re.I) for k, v in PATTERNS.items()}
    spam = {k: re.compile(v, re.I) for k, v in SPAM.items()}
    pc, sc, scr, spt = Counter(), Counter(), Counter(), Counter()
    tgt = defaultdict(list)            # dominio -> [(tabela, detalhe)]
    oembed = Counter(); iframes = Counter()
    for line in opener(path):
        if line.startswith("CREATE TABLE `"):
            cur = line.split("`")[1]; tables.append(cur); cols[cur] = []; continue
        if cur and line.startswith("  `"):
            cols[cur].append(line.split("`")[1]); continue
        if line.startswith(") ENGINE"): cur = None; continue
        if not line.startswith("INSERT INTO `"): continue
        tbl = line.split("`")[1]; low = line.lower()
        if prefix and tbl in (prefix+"posts", prefix+"postmeta", prefix+"options", prefix+"comments", prefix+"usermeta") or not prefix:
            for k, r in pat.items():
                n = len(r.findall(line))
                if n: pc[k] += n
            for m in re.finditer(r"<script[^>]+src=\\*[\"']?(?:https?:)?//([^/\"'\\ >]+)", line, re.I): scr[m.group(1).lower()] += 1
            if tbl.endswith(("posts", "comments")) or not prefix:
                for k, r in spam.items():
                    n = len(r.findall(line))
                    if n: sc[k] += n; spt[(k, tbl)] += n
        for m in re.finditer(r"<iframe[^>]*?src=\\*[\"']?(?:https?:)?//([^/\"'\\ >]+)", line, re.I): iframes[m.group(1).lower()] += 1
        for m in re.finditer(r"_oembed_[0-9a-f]+'.{0,400}?href=\\*\"(https?://[^/\\\"]+)", line, re.S): oembed[m.group(1).split("//")[1].lower()] += 1
        for d in TARGETS:
            if d in low:
                for row in tuples(line.split(" VALUES ", 1)[1]) if " VALUES " in line else []:
                    if d not in " ".join(row).lower(): continue
                    if tbl.endswith("postmeta"): tgt[d].append((tbl, "post_id=%s meta_key=%s" % (row[1], row[2])))
                    elif tbl.endswith("posts"):
                        r2 = dict(zip(cols.get(tbl, []), row)); tgt[d].append((tbl, "ID=%s tipo=%s status=%s data=%s titulo=%r" % (r2.get("ID", "?"), r2.get("post_type", "?"), r2.get("post_status", "?"), r2.get("post_date", "?")[:10], r2.get("post_title", "")[:50])))
                    elif tbl.endswith("options"): tgt[d].append((tbl, "option_name=%s" % row[1]))
                    elif tbl.endswith("comments"): tgt[d].append((tbl, "comment_ID=%s post=%s" % (row[0], row[1])))
                    else: tgt[d].append((tbl, "linha %s" % row[0]))
        if prefix and tbl == prefix + "users":
            for f in tuples(line.split(" VALUES ", 1)[1]):
                users[f[0]] = dict(zip(cols[tbl], f))
        elif prefix and tbl == prefix + "usermeta":
            for f in tuples(line.split(" VALUES ", 1)[1]):
                if len(f) > 3 and f[2] == prefix + "capabilities": caps[f[1]] = f[3]
        elif prefix and tbl == prefix + "options":
            for f in tuples(line.split(" VALUES ", 1)[1]):
                if len(f) < 3: continue
                if f[1] in ("siteurl", "home", "admin_email", "users_can_register", "default_role", "blog_charset"): opts[f[1]] = f[2]
                elif f[1] == "active_plugins": plugins = sorted(set(re.findall(r"\"([^\"/]+)/[^\"]+\.php\"", f[2].replace('\\"', '"'))))
    return dict(path=path, prefix=prefix, tables=tables, users=users, caps=caps, opts=opts, plugins=plugins,
                pc=pc, sc=sc, scr=scr, spt=spt, tgt=tgt, oembed=oembed, iframes=iframes)

def render(r):
    o = ["## %s" % os.path.basename(r["path"]), ""]
    if not r["prefix"]:
        o += ["Banco **nao-WordPress** (%d tabelas: %s)." % (len(r["tables"]), ", ".join(r["tables"][:8])), ""]
    else:
        u, caps = r["users"], r["caps"]
        adm = [i for i in u if "administrator" in caps.get(i, "")]
        o += ["- Prefixo `%s`, %d tabelas, %d usuarios, **%d administradores**." % (r["prefix"], len(r["tables"]), len(u), len(adm))]
        for k in ("siteurl", "home", "admin_email", "users_can_register", "default_role"):
            if k in r["opts"]: o.append("- `%s` = `%s`" % (k, mask_email(r["opts"][k]) if k == "admin_email" else r["opts"][k]))
        if r["plugins"]: o.append("- Plugins ativos (%d): %s" % (len(r["plugins"]), ", ".join(r["plugins"])))
        if adm:
            o += ["", "| ID | Login | E-mail | Cadastro |", "|---|---|---|---|"]
            for i in sorted(adm, key=lambda x: u[x].get("user_registered", "")): f = u[i]; o.append("| %s | %s | %s | %s |" % (i, mask_login(f.get("user_login", "")), mask_email(f.get("user_email", "")), f.get("user_registered", "")))
        o.append("")
    found = {k: v for k, v in r["pc"].items() if v}
    o.append("- Padroes de injecao: " + (", ".join("%s x%d" % kv for kv in found.items()) if found else "**nenhum**"))
    o.append("- Palavras de spam (palavra inteira, so posts/comentarios): " + (", ".join("%s x%d" % kv for kv in r["sc"].items()) if r["sc"] else "nenhuma"))
    if r["scr"]:
        sus = [(d, n) for d, n in r["scr"].most_common() if not SAFE_EMBED.search(d) and not re.search(r"(jquery|cdn|gstatic|googleapis|cloudflare|bootstrap|unpkg|jsdelivr|addthis|sharethis|wp\.com)", d)]
        o.append("- `<script src>` externos (dominios): " + (", ".join("%s x%d" % x for x in r["scr"].most_common(8))) + ((" | **fora da lista comum:** " + ", ".join("%s x%d" % x for x in sus[:8])) if sus else ""))
    if r["spt"]: o.append("- Spam por tabela: " + ", ".join("%s em `%s` x%d" % (k, t, n) for (k, t), n in r["spt"].most_common(6)))
    unk = [(d, n) for d, n in (r["iframes"] + r["oembed"]).most_common() if not SAFE_EMBED.search(d)]
    o.append("- Dominios de iframe/embed fora da lista segura: " + (", ".join("%s x%d" % x for x in unk[:12]) if unk else "nenhum"))
    for d in TARGETS:
        if r["tgt"].get(d):
            o += ["", "**ATENCAO `%s`** (%d registros):" % (d, len(r["tgt"][d]))]
            c = Counter(r["tgt"][d]); o += ["  - `%s` %s" % (t, det) for (t, det), _ in list(c.items())[:15]]
    o.append("")
    return "\n".join(o)

if __name__ == "__main__":
    if len(sys.argv) < 2: sys.exit(__doc__)
    print("\n".join(render(scan(p)) for p in sys.argv[1:]))
