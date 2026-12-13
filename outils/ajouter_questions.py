"""Ajoute un lot de questions aux fichiers questions/<niveau>.json.

Format du lot (un fichier .jsonl, une question par ligne) :
["facile"|"moyen"|"difficile", etape 0-11, "question", "bonne réponse", "faux 1", "faux 2", "faux 3", "référence", "explication"]

Usage : python outils/ajouter_questions.py lot.jsonl [lot2.jsonl ...]
"""
import json, sys, unicodedata, re
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
NIVEAUX = ("facile", "moyen", "difficile")


def cle(t):
    t = unicodedata.normalize("NFD", t.lower())
    t = "".join(c for c in t if unicodedata.category(c) != "Mn")
    return re.sub(r"[^a-z0-9]+", " ", t).strip()


def charger(n):
    return json.loads((RACINE / "questions" / f"{n}.json").read_text(encoding="utf-8"))


def ecrire(n, recs):
    txt = "[\n" + ",\n".join(json.dumps(r, ensure_ascii=False) for r in recs) + "\n]\n"
    (RACINE / "questions" / f"{n}.json").write_text(txt, encoding="utf-8", newline="\n")


def main(fichiers):
    banques = {n: charger(n) for n in NIVEAUX}
    vues = {n: {cle(r[1]) for r in banques[n]} for n in NIVEAUX}
    ajout = {n: 0 for n in NIVEAUX}
    refus = []
    for f in fichiers:
        for i, ligne in enumerate(Path(f).read_text(encoding="utf-8").splitlines(), 1):
            if not ligne.strip():
                continue
            try:
                r = json.loads(ligne)
            except json.JSONDecodeError as e:
                refus.append(f"{f}:{i} JSON invalide ({e})")
                continue
            if len(r) == 8:
                r.append("")
            if len(r) != 9 or r[0] not in NIVEAUX or not isinstance(r[1], int) or not 0 <= r[1] <= 11:
                refus.append(f"{f}:{i} format")
                continue
            n, rec = r[0], r[1:]
            if any(not isinstance(x, str) or not x.strip() for x in rec[1:7]):
                refus.append(f"{f}:{i} champ vide")
                continue
            if len({cle(x) for x in rec[2:6]}) < 4:
                refus.append(f"{f}:{i} réponses en double : {rec[1]}")
                continue
            k = cle(rec[1])
            if k in vues[n]:
                refus.append(f"{f}:{i} doublon : {rec[1]}")
                continue
            vues[n].add(k)
            banques[n].append(rec)
            ajout[n] += 1
    for n in NIVEAUX:
        ecrire(n, banques[n])
    print("ajoutées :", ajout)
    print("totaux   :", {n: len(banques[n]) for n in NIVEAUX})
    for x in refus:
        print("refusée  :", x)


if __name__ == "__main__":
    main(sys.argv[1:])
