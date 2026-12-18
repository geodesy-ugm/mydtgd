#!/usr/bin/env python3
"""Emulator PostgREST minimal (HANYA UNTUK UJI LOKAL) + server file statis.
Mendukung pola query yang dipakai frontend SIPINTAS: select/eq/in/is/not.is/order/limit,
single (Accept vnd.pgrst.object), insert/upsert/update/delete, rpc; Accept-/Content-Profile.
Peran & klaim diambil dari JWT Bearer (tanpa verifikasi) → SET LOCAL ROLE authenticated + request.jwt.claims.
"""
import base64, datetime, decimal, json, os, re, sys, uuid
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from urllib.parse import urlparse, parse_qsl
import psycopg2, psycopg2.extras

Handler_larik = [None]
DSN = "host=/tmp port=54329 user=postgres dbname=t"
ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8787
IDENT = re.compile(r"^[a-z_][a-z0-9_]*$")

def ident(x):
    if not IDENT.match(x): raise ValueError("identifier tidak valid: " + x)
    return '"' + x + '"'

def conv(o):
    if isinstance(o, decimal.Decimal): return float(o)
    if isinstance(o, (datetime.datetime, datetime.date)): return o.isoformat()
    if isinstance(o, datetime.time): return o.strftime("%H:%M:%S")
    if isinstance(o, uuid.UUID): return str(o)
    raise TypeError(type(o))

def claims_from(headers):
    auth = headers.get("Authorization", "")
    if auth.startswith("Bearer "):
        tok = auth[7:]
        parts = tok.split(".")
        if len(parts) == 3:
            pad = parts[1] + "=" * (-len(parts[1]) % 4)
            try:
                c = json.loads(base64.urlsafe_b64decode(pad))
                if c.get("role") == "authenticated": return c
            except Exception: pass
    return None

def parse_filters(params):
    where, args = [], []
    for k, v in params:
        if k in ("select", "order", "limit", "offset", "on_conflict", "columns"): continue
        col = ident(k)
        neg = False
        if v.startswith("not."): neg, v = True, v[4:]
        op, _, val = v.partition(".")
        if op == "eq": cond, a = f"{col} = %s", [val]
        elif op == "neq": cond, a = f"{col} <> %s", [val]
        elif op == "is": cond, a = f"{col} is {'null' if val == 'null' else ('true' if val == 'true' else 'false')}", []
        elif op == "in":
            items = [x.strip().strip('"') for x in val.strip("()").split(",") if x.strip()]
            cond, a = (f"{col}::text = any(%s)", [items])
        elif op == "ilike": cond, a = f"{col} ilike %s", [val.replace("*", "%")]
        else: raise ValueError("operator tidak didukung: " + op)
        where.append(("not " if neg else "") + "(" + cond + ")"); args += a
    return where, args

def select_list(s):
    if not s or s == "*": return "*"
    return ", ".join(ident(c.strip()) for c in s.split(",") if c.strip())

class H(SimpleHTTPRequestHandler):
    _larik = None
    def _oid_larik(self, cur):
        if Handler_larik[0] is None:
            cur.execute("select oid from pg_type where typcategory = 'A'")
            Handler_larik[0] = {x["oid"] for x in cur.fetchall()}
        return Handler_larik[0]
    def __init__(self, *a, **kw): super().__init__(*a, directory=ROOT, **kw)
    def log_message(self, fmt, *args):
        if "/rest/" in (self.path or ""): sys.stderr.write("API " + (fmt % args) + "\n")

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def _json(self, code, obj, extra=None):
        body = b"" if obj is None else json.dumps(obj, default=conv).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        for k, v in (extra or {}).items(): self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body: self.wfile.write(body)

    def _api(self, method):
        u = urlparse(self.path)
        params = parse_qsl(u.query, keep_blank_values=True)
        p = dict(params)
        schema = self.headers.get("Accept-Profile") or self.headers.get("Content-Profile") or "public"
        prefer = self.headers.get("Prefer", "")
        single = "vnd.pgrst.object" in (self.headers.get("Accept") or "")
        n = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(n) or b"null") if n else None
        claims = claims_from(self.headers)
        conn = psycopg2.connect(DSN)
        try:
            cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
            cur.execute("set local role " + ("authenticated" if claims else "anon"))
            cur.execute("select set_config('request.jwt.claims', %s, true)", [json.dumps(claims or {})])
            path = u.path[len("/rest/v1/"):]
            S = ident(schema)
            if path.startswith("rpc/"):
                fn = ident(path[4:])
                args = body or {}
                named = ", ".join(f"{ident(k)} => %s" for k in args)
                # seperti PostgREST: argumen dikirim sebagai teks → Postgres memilih tipe parameter fungsi (mis. smallint)
                # parameter bertipe larik (mis. uuid[]) menerima larik JSON → literal larik Postgres, seperti PostgREST
                cur.execute("select unnest(p.proargnames) as n, unnest(p.proargtypes::oid[]) as t from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
                            "where n.nspname = %s and p.proname = %s limit 50", [S.strip('"'), path[4:]])
                larik = {x["n"] for x in cur.fetchall() if x["t"] and x["n"] and x["t"] in self._oid_larik(cur)}
                def lit(k, v):
                    if isinstance(v, list) and k in larik:
                        return "{" + ",".join('"' + str(x).replace('\\', '\\\\').replace('"', '\\"') + '"' for x in v) + "}"
                    return json.dumps(v) if isinstance(v, (dict, list)) else (None if v is None else str(v).lower() if isinstance(v, bool) else str(v))
                vals = [lit(k, v) for k, v in args.items()]
                cur.execute("select p.proretset, t.typtype = 'c' as komposit from pg_proc p join pg_namespace n on n.oid = p.pronamespace "
                            "join pg_type t on t.oid = p.prorettype where n.nspname = %s and p.proname = %s limit 1",
                            [S.strip('"'), path[4:]])
                rs = cur.fetchone()
                if rs and rs["komposit"] and not rs["proretset"]:   # RETURNS <tabel> (satu baris) → objek, seperti PostgREST
                    cur.execute(f"select * from {S}.{fn}({named})", vals)
                    x = cur.fetchone()
                    r = dict(x) if x and any(v is not None for v in x.values()) else None
                elif rs and rs["proretset"]:   # fungsi RETURNS TABLE / SETOF → larik baris, seperti PostgREST
                    cur.execute(f"select * from {S}.{fn}({named})", vals)
                    r = [dict(x) for x in cur.fetchall()]
                else:
                    cur.execute(f"select {S}.{fn}({named}) as r", vals)
                    r = cur.fetchone()["r"]
                conn.commit()
                return self._json(200, r)
            T = f"{S}.{ident(path)}"
            where, wargs = parse_filters(params)
            wsql = (" where " + " and ".join(where)) if where else ""
            if method == "GET":
                order = ""
                if p.get("order"):
                    parts = []
                    for o in p["order"].split(","):
                        bits = o.split(".")
                        parts.append(ident(bits[0]) + (" desc" if "desc" in bits[1:] else " asc") + (" nulls last" if "nullslast" in bits else " nulls first" if "nullsfirst" in bits else ""))
                    order = " order by " + ", ".join(parts)
                lim = f" limit {int(p['limit'])}" if p.get("limit") else ""
                if p.get("offset"): lim += f" offset {int(p['offset'])}"   # .range() supabase-js → limit + offset
                cur.execute(f"select {select_list(p.get('select'))} from {T}{wsql}{order}{lim}", wargs)
                rows = cur.fetchall()
                conn.commit()
            elif method == "POST":
                recs = body if isinstance(body, list) else [body]
                cols = list(recs[0].keys())
                vals_sql = ", ".join("(" + ", ".join(["%s"] * len(cols)) + ")" for _ in recs)
                vals = [json.dumps(r[c]) if isinstance(r[c], (dict, list)) else r[c] for r in recs for c in cols]
                conflict = ""
                if "resolution=merge-duplicates" in prefer and p.get("on_conflict"):
                    oc = [ident(c) for c in p["on_conflict"].split(",")]
                    upd = ", ".join(f"{ident(c)} = excluded.{ident(c)}" for c in cols if ident(c) not in oc)
                    conflict = f" on conflict ({', '.join(oc)}) do update set {upd}" if upd else f" on conflict ({', '.join(oc)}) do nothing"
                cur.execute(f"insert into {T} ({', '.join(ident(c) for c in cols)}) values {vals_sql}{conflict} returning {select_list(p.get('select'))}", vals)
                rows = cur.fetchall(); conn.commit()
                if "return=representation" not in prefer: return self._json(201, None)
            elif method == "PATCH":
                cols = list(body.keys())
                sets = ", ".join(f"{ident(c)} = %s" for c in cols)
                cur.execute(f"update {T} set {sets}{wsql} returning {select_list(p.get('select'))}", [body[c] for c in cols] + wargs)
                rows = cur.fetchall(); conn.commit()
                if "return=representation" not in prefer: return self._json(204, None)
            elif method == "DELETE":
                cur.execute(f"delete from {T}{wsql} returning *", wargs)
                rows = cur.fetchall(); conn.commit()
                if "return=representation" not in prefer: return self._json(204, None)
            if single:
                if len(rows) != 1:
                    return self._json(406, {"code": "PGRST116", "message": "JSON object requested, multiple (or no) rows returned", "details": f"{len(rows)} rows"})
                return self._json(200, rows[0])
            return self._json(200, rows)
        except psycopg2.Error as e:
            conn.rollback()
            code = e.pgcode or "XX000"
            status = 401 if code == "42501" else 404 if code in ("42P01", "42883") else 400
            return self._json(status, {"code": code, "message": (e.diag.message_primary or str(e)), "details": e.diag.message_detail, "hint": e.diag.message_hint})
        except Exception as e:
            conn.rollback()
            return self._json(400, {"code": "MOCK", "message": str(e)})
        finally:
            conn.close()

    def do_GET(self):
        if self.path.startswith("/rest/v1/"): return self._api("GET")
        return super().do_GET()
    def do_POST(self):
        if self.path.startswith("/rest/v1/"): return self._api("POST")
        self.send_error(404)
    def do_PATCH(self): return self._api("PATCH")
    def do_DELETE(self): return self._api("DELETE")
    def do_OPTIONS(self):
        self.send_response(204); self.end_headers()

if __name__ == "__main__":
    print(f"Uji lokal di http://localhost:{PORT} (root {ROOT})")
    ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
