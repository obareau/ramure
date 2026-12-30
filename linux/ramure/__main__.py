"""ramure [fichiers] · --eclair · --export entrée sortie [--nuit] [--mj] · --canon dossier carte · --selftest"""
import os
import sys


def main():
    a = sys.argv[1:]
    # Les consoles de Windows ne sont pas en UTF-8 d'office.
    if sys.platform == "win32":
        for f in (sys.stdout, sys.stderr):
            if f: f.reconfigure(encoding="utf-8", errors="replace")
        if a[:1] == ["--veille"]:
            from .veille import ensure, stop, watch
            # L'installateur, après une mise à jour : le guetteur repart avec ce programme-ci.
            if a[1:] == ["reprise"]: stop(); ensure(); return 0
            return watch(a[1]) if len(a) > 1 else 0 if stop() else 1
    if a and a[0] in ("-h", "--help", "--aide"):
        print("""ramure [cartes…]                              ouvre des cartes
ramure --neuve                                ouvre une carte vierge
ramure --eclair                               ouvre la saisie éclair (à lier à un raccourci du bureau)
ramure --export entrée sortie [--nuit] [--mj] convertit ; formats : png pdf gif html md txt mm opml ramure
                                              --mj garde les idées voilées, --nuit choisit le papier noir
ramure --canon dossier carte                  liste ce qui diverge du canon, sans rien écrire
ramure --selftest                             contrôles automatiques""")
        return 0
    if a and a[0] in ("-v", "--version"):
        from . import VERSION
        print("Ramure", VERSION)
        return 0
    if a and a[0] in ("--export", "--canon", "--selftest"):
        need = {"--export": 3, "--canon": 3, "--selftest": 1}[a[0]]
        if len(a) < need: print("Il manque des arguments : voir ramure --aide", file=sys.stderr); return 2
        from . import cli
        return cli.run(a)
    from .app import main as go
    return go(a)


if __name__ == "__main__": sys.exit(main())
