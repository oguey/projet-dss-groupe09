"""Assemble le rapport final (corps, ADR, annexes) en HTML, puis en PDF.

    python rapport/construire_rapport.py
    powershell -ExecutionPolicy Bypass -File rapport/construire_rapport.ps1

Le premier produit rapport/livrable/rapport_final.html (tout le rapport) et
rapport_corps.html (sans les annexes, pour compter les pages) ; le second les
imprime en PDF avec Edge sans fenêtre et vérifie la limite de 12 pages.
Seule la bibliothèque standard est utilisée (petit convertisseur Markdown).
"""
import base64
import html
import pathlib
import re

RACINE = pathlib.Path(__file__).resolve().parent.parent
RAPPORT = RACINE / "rapport"
CAPTURES = RACINE / "captures"
SORTIE = RAPPORT / "livrable"


def en_ligne(t):
    t = html.escape(t, quote=False)
    t = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", t)          # liens : texte seul
    t = re.sub(r"`([^`]+)`", r"<code>\1</code>", t)
    t = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", t)
    t = re.sub(r"(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])", r"<i>\1</i>", t)
    return t


def markdown(texte, decalage=0):
    """Titres, tableaux, listes (imbrication simple), paragraphes, blocs de code."""
    lignes = texte.splitlines()
    out, i = [], 0
    while i < len(lignes):
        l = lignes[i]
        if l.startswith("```"):
            j = i + 1
            while j < len(lignes) and not lignes[j].startswith("```"):
                j += 1
            out.append("<pre>" + html.escape("\n".join(lignes[i + 1:j])) + "</pre>")
            i = j + 1
            continue
        m = re.match(r"(#+)\s+(.*)", l)
        if m:
            n = min(len(m.group(1)) + decalage, 6)
            out.append(f"<h{n}>{en_ligne(m.group(2))}</h{n}>")
            i += 1
            continue
        if l.startswith("|"):
            bloc = []
            while i < len(lignes) and lignes[i].startswith("|"):
                bloc.append(lignes[i])
                i += 1
            cellules = [[c.strip() for c in b.strip().strip("|").split("|")] for b in bloc]
            t = ["<table>"]
            for k, ligne in enumerate(cellules):
                if k == 1 and all(re.fullmatch(r":?-+:?", c) for c in ligne):
                    continue
                bal = "th" if k == 0 else "td"
                t.append("<tr>" + "".join(f"<{bal}>{en_ligne(c)}</{bal}>" for c in ligne) + "</tr>")
            out.append("\n".join(t) + "</table>")
            continue
        if re.match(r"\s*([-*]|\d+\.)\s", l):
            ordonnee = bool(re.match(r"\s*\d+\.", l))
            items = []
            while i < len(lignes) and (re.match(r"\s*([-*]|\d+\.)\s", lignes[i])
                                       or (lignes[i].startswith("  ") and lignes[i].strip())):
                m = re.match(r"(\s*)([-*]|\d+\.)\s+(.*)", lignes[i])
                if m:
                    items.append([len(m.group(1)), m.group(3)])
                else:
                    items[-1][1] += " " + lignes[i].strip()
                i += 1
            bal = "ol" if ordonnee else "ul"
            h, niveau = [f"<{bal}>"], 0
            for retrait, contenu in items:
                n = 1 if retrait >= 2 else 0
                while niveau < n:
                    h.append("<ul>"); niveau += 1
                while niveau > n:
                    h.append("</ul>"); niveau -= 1
                h.append(f"<li>{en_ligne(contenu)}</li>")
            h += ["</ul>"] * niveau + [f"</{bal}>"]
            out.append("".join(h))
            continue
        if l.strip() in ("", "---"):
            i += 1
            continue
        par = [l.strip()]
        i += 1
        while i < len(lignes) and lignes[i].strip() and not re.match(r"(#|\||```|\s*([-*]|\d+\.)\s)", lignes[i]):
            par.append(lignes[i].strip())
            i += 1
        out.append("<p>" + en_ligne(" ".join(par)) + "</p>")
    return "\n".join(out)


def lire(nom, sans_titre=False):
    texte = (RAPPORT / nom).read_text(encoding="utf-8")
    return texte.split("\n", 1)[1] if sans_titre else texte


def legende(fichier):
    m = re.match(r"A(\d+)_(.*)\.png", fichier.name)
    return int(m.group(1)), "A" + m.group(1) + " — " + m.group(2).replace("_", " ")


CSS = """
@page { size: A4; margin: 1.6cm 1.7cm; }
body { font-family: Calibri, sans-serif; font-size: 10pt; }
h1 { font-size: 16pt; color: #1F3864; margin: 0 0 4pt 0; }
h2 { font-size: 13pt; color: #1F3864; margin: 10pt 0 3pt 0; }
h3 { font-size: 11pt; color: #2E5597; margin: 8pt 0 2pt 0; }
h4 { font-size: 10pt; margin: 6pt 0 2pt 0; }
p, li { margin: 0 0 3pt 0; }
table { border-collapse: collapse; margin: 2pt 0 5pt 0; width: 100%; }
th, td { border: 1px solid #8EA9DB; padding: 1pt 3pt; font-size: 8.5pt; vertical-align: top; }
th { background: #D9E2F3; }
code { font-family: Consolas, monospace; font-size: 8.5pt; }
pre { font-family: Consolas, monospace; font-size: 8pt; }
img { max-width: 100%; height: auto; }
tr, img { page-break-inside: avoid; }
h1, h2, h3, h4 { page-break-after: avoid; }
.legende { font-size: 8.5pt; font-style: italic; margin: 0 0 6pt 0; }
"""
SAUT = '<br clear="all" style="page-break-before:always">'


def main():
    morceaux = re.split(r"@@(ADR-0\d)@@", lire("rapport_final.md"))
    h = []
    for k, m in enumerate(morceaux):
        if k % 2 == 0:
            h.append(markdown(m))
        else:
            h.append(markdown(lire(m + ".md"), decalage=1))

    corps = list(h)
    h.append(SAUT + '<h1 id="annexes">Annexes</h1>')
    captures = sorted((legende(f) + (f,) for f in CAPTURES.glob("A*.png")), key=lambda x: x[0])
    h.append("<h2>Annexe A — Requêtes de contrôle C1 à C9</h2>")
    h.append("<p>Script <code>sql/02_controle_C1_C9.sql</code>, connexion CINE09 sur FREEPDB1 : chaque capture "
             "montre la requête et son résultat.</p>")
    annexe_b = False
    for num, leg, f in captures:
        if num > 9 and not annexe_b:
            h.append("<h2>Annexe B — Captures des livrables L1 à L7</h2>")
            annexe_b = True
        donnees = base64.b64encode(f.read_bytes()).decode("ascii")      # page autonome
        h.append(f'<p><img src="data:image/png;base64,{donnees}"></p><p class="legende">{html.escape(leg)}</p>')
    h.append(SAUT + "<h2>Annexe C — Journal de bord</h2>" + markdown(lire("journal_de_bord.md", True), decalage=1))
    h.append(SAUT + "<h2>Annexe D — Déclaration d'usage de l'IA</h2>" + markdown(lire("declaration_IA.md", True), decalage=1))

    SORTIE.mkdir(exist_ok=True)
    for nom, contenu in (("rapport_final.html", h), ("rapport_corps.html", corps)):
        page = ('<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Rapport groupe 09</title>'
                f"<style>{CSS}</style></head><body>" + "\n".join(contenu) + "</body></html>")
        (SORTIE / nom).write_text(page, encoding="utf-8")
    print(f"{len(captures)} captures -> {SORTIE}")


if __name__ == "__main__":
    main()
