"""La fenêtre de la fabrique sur le téléphone.

Ce serveur est exposé (derrière la connexion Google de la passerelle), donc il ne
sait presque rien faire : lire un dossier, et déposer un message dans un autre.
Il n'a aucune clé et ne lance rien ; c'est la fabrique qui relève les messages.
"""
import base64, http.server, json, os, pathlib, re, secrets, time

PUBLIC, ENTREE = pathlib.Path(os.environ.get("PUBLIC", "/public")), pathlib.Path(os.environ.get("ENTREE", "/entree"))
BASE, MAX = "/fabrique/", 6_000_000
TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript", ".json": "application/json",
         ".png": "image/png", ".webmanifest": "application/manifest+json"}
NOM = re.compile(r"(captures/[A-Za-z0-9-]{1,60}/)?[A-Za-z0-9_-]{1,60}\.(html|js|json|png|webmanifest)")
GESTES = {"accord", "refus", "utile", "defaut", "pause", "reprise", "abonner"}
CSP = "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; img-src 'self' blob: data:; connect-src 'self'; manifest-src 'self'; worker-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"


def valide(d):
    """Rend le message réduit aux champs connus, ou None."""
    if not isinstance(d, dict): return None
    texte, geste, ident = d.get("texte", ""), d.get("geste", ""), d.get("id", "")
    if not (isinstance(texte, str) and len(texte) <= 8000 and isinstance(ident, str) and re.fullmatch(r"[A-Za-z0-9-]{0,60}", ident)): return None
    m = {"texte": texte.strip(), "id": ident}
    if geste:
        if geste not in GESTES: return None
        m["geste"] = geste
        if geste == "abonner":
            if not isinstance(d.get("abonnement"), dict) or len(json.dumps(d["abonnement"])) > 3000: return None
            m["abonnement"] = d["abonnement"]
    if d.get("image"):
        try: b = base64.b64decode(d["image"], validate=True)
        except Exception: return None
        if not b.startswith(b"\xff\xd8\xff") or len(b) > 4_000_000: return None
        m["image"] = d["image"]
    return m if geste or m["texte"] or m.get("image") else None


class H(http.server.BaseHTTPRequestHandler):
    def rendre(self, code, corps=b"", typ="text/plain", cache="no-store"):
        self.send_response(code)
        for k, v in (("Content-Type", typ), ("Content-Length", str(len(corps))), ("Cache-Control", cache),
                     ("X-Content-Type-Options", "nosniff"), ("Content-Security-Policy", CSP), ("Referrer-Policy", "no-referrer")):
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD": self.wfile.write(corps)

    def do_GET(self):
        chemin = self.path.split("?")[0]
        if chemin == "/healthz": return self.rendre(200, b"ok")
        if chemin == BASE[:-1]:
            self.send_response(308); self.send_header("Location", BASE); self.send_header("Content-Length", "0"); self.end_headers(); return
        nom = chemin.removeprefix(BASE) or "index.html"
        if not chemin.startswith(BASE) or not NOM.fullmatch(nom): return self.rendre(404)
        try: self.rendre(200, (PUBLIC / nom).read_bytes(), TYPES[pathlib.Path(nom).suffix], "private, max-age=86400" if nom.startswith("captures/") else "no-store")
        except OSError: self.rendre(404)
    do_HEAD = do_GET

    def do_POST(self):
        # Un autre site ne peut pas poser cet en-tête sans l'accord du navigateur.
        if self.path != BASE + "message" or self.headers.get("X-Fabrique") != "1" or self.headers.get("Sec-Fetch-Site", "same-origin") != "same-origin": return self.rendre(403)
        try: n = int(self.headers.get("Content-Length", ""))
        except ValueError: return self.rendre(411)
        if not 0 < n <= MAX: return self.rendre(413)
        if sum(1 for _ in ENTREE.glob("*.json")) > 200: return self.rendre(429)
        try: m = valide(json.loads(self.rfile.read(n)))
        except ValueError: m = None
        if not m: return self.rendre(400)
        ident = f"{int(time.time() * 1000)}-{secrets.token_hex(3)}"
        t = ENTREE / f".{ident}"; t.write_text(json.dumps(m)); t.rename(ENTREE / f"{ident}.json")
        self.rendre(202, json.dumps({"id": ident}).encode(), "application/json")

    def log_message(self, *a): pass


if __name__ == "__main__":
    s = http.server.ThreadingHTTPServer(("", int(os.environ.get("PORT", "8080"))), H); H.timeout = 20; s.serve_forever()
