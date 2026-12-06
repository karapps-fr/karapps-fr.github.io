# -*- coding: utf-8 -*-
"""Création d'un « kit BeatLab » à partir des pistes séparées par Demucs.

Entrée : les pistes batterie / basse / autres (tableaux numpy 2 × N à 44,1 kHz).
Sortie : un fichier « <titre> - kit BeatLab.zip » (non compressé) contenant :
  - kit.json : tempo, liste des samples (catégorie BeatLab) et le motif rythmique recréé
    au format des projets BeatLab ;
  - sons/*.wav : les samples découpés (mono, 16 bits, 44,1 kHz).

Méthode (sans bibliothèque en plus : numpy + PyTorch déjà installés pour Demucs) :
  1. Batterie : détection des attaques séparément dans le grave (kick), le médium (snare,
     percussions) et l'aigu (hi-hats, cymbales), pour retrouver aussi les coups simultanés.
  2. Regroupement des coups qui se ressemblent ; on garde les sons les plus utilisés et,
     pour chacun, l'exemplaire le plus « propre » (sans autre coup qui le chevauche).
  3. Tempo par autocorrélation puis réglage fin sur toute la chanson ; grille en double-croches.
  4. Le motif de 2 mesures le plus représentatif de la chanson est recréé dans la grille.
  5. Basse : découpe note par note avec la hauteur ; autres instruments : boucles d'une mesure.
"""
import io
import json
import os
import zipfile

import numpy as np

TAUX = 44100
SAUT = 512                      # pas d'analyse : 11,6 ms
FPS = TAUX / SAUT
NOTES = ["Do", "Do#", "Ré", "Ré#", "Mi", "Fa", "Fa#", "Sol", "Sol#", "La", "La#", "Si"]
GARDER = {"Kicks": 3, "Snares": 3, "Hats & Cymbales": 4, "Percus": 3}


# ------------------------------------------------------------------ outils de signal
def spectre(mono, nfft=2048):
    import torch
    x = torch.from_numpy(np.ascontiguousarray(mono, dtype=np.float32))
    s = torch.stft(x, nfft, SAUT, window=torch.hann_window(nfft), return_complex=True, center=True)
    return s.abs().numpy()  # (bins, trames)


def bins(hz_min, hz_max, nfft=2048):
    f = np.fft.rfftfreq(nfft, 1 / TAUX)
    return (f >= hz_min) & (f < hz_max)


def flux(S, masque):
    L = np.log1p(100 * S[masque])
    d = np.maximum(0, np.diff(L, axis=1)).sum(0)
    d = np.concatenate([[0.0], d])
    return d / (np.percentile(d, 99.5) + 1e-9)


def lisser(x, n):
    if n <= 1:
        return x
    return np.convolve(x, np.ones(n) / n, mode="same")


def pics(env, delta=0.12, ecart_s=0.06, plancher=0.08):
    """Maxima locaux nettement au-dessus de la moyenne locale (trames)."""
    moy = lisser(env, int(0.15 * FPS) | 1)
    loc = env.copy()
    for k in range(1, 4):
        loc = np.maximum(loc, np.roll(env, k))
        loc = np.maximum(loc, np.roll(env, -k))
    cand = np.where((env >= loc) & (env > moy + delta) & (env > plancher))[0]
    gardes, dernier = [], -10 ** 9
    for f in cand:
        if f - dernier >= ecart_s * FPS:
            gardes.append(f)
            dernier = f
        elif env[f] > env[gardes[-1]]:
            gardes[-1] = f
            dernier = f
    return np.array(gardes, dtype=int)


def energie_bande(S, f, masque, duree_s=0.08):
    n = max(1, int(duree_s * FPS))
    return float((S[masque, f:f + n] ** 2).sum())


def finir(son, debut_fondu=0.002, fin_fondu=0.012, crete=0.9):
    son = np.asarray(son, dtype=np.float32).copy()
    if not len(son):
        return son
    a, b = min(len(son), int(debut_fondu * TAUX)), min(len(son), int(fin_fondu * TAUX))
    if a:
        son[:a] *= np.linspace(0, 1, a)
    if b:
        son[-b:] *= np.linspace(1, 0, b)
    m = np.abs(son).max()
    return son * (crete / m) if m > 1e-6 else son


def couper_queue(son, seuil_db=-45, minimum_s=0.05):
    """Coupe la fin quand le son devient inaudible."""
    env = lisser(np.abs(son), int(0.01 * TAUX))
    pic = env.max() + 1e-9
    au_dessus = np.where(env > pic * 10 ** (seuil_db / 20))[0]
    fin = au_dessus[-1] + 1 if len(au_dessus) else len(son)
    return son[:max(fin, int(minimum_s * TAUX))]


def passe_haut(son, hz):
    spectre_ = np.fft.rfft(son)
    f = np.fft.rfftfreq(len(son), 1 / TAUX)
    spectre_[f < hz] *= np.clip((f[f < hz] / hz) ** 4, 0, 1)
    return np.fft.irfft(spectre_, len(son)).astype(np.float32)


def empreinte(S, f, duree_s=0.1, nb=32):
    """Signature spectrale d'un coup (bandes logarithmiques, normalisée)."""
    n = max(1, int(duree_s * FPS))
    bloc = S[:, f:f + n].mean(1)
    freqs = np.fft.rfftfreq(2 * (S.shape[0] - 1), 1 / TAUX)
    bords = np.geomspace(30, 16000, nb + 1)
    v = np.array([bloc[(freqs >= bords[i]) & (freqs < bords[i + 1])].sum() for i in range(nb)])
    v = np.log1p(v * 100)
    return v / (np.linalg.norm(v) + 1e-9)


def hauteur(son):
    """Fréquence fondamentale (Hz) d'une note de basse, méthode YIN simplifiée, ou None."""
    n = min(len(son), 8192)
    if n < 2048:
        return None
    milieu = len(son) // 2
    x = son[max(0, milieu - n // 2):max(0, milieu - n // 2) + n].astype(np.float64)
    x = x - x.mean()
    if np.abs(x).max() < 1e-4:
        return None
    w = n // 2
    tmin, tmax = int(TAUX / 400), min(w - 1, int(TAUX / 28))
    acf = np.correlate(x[:w + tmax + 1], x[:w], "valid")  # Σ x[j]·x[j+τ], j < w
    energie = np.cumsum(x ** 2)
    e0 = energie[w - 1]
    tau = np.arange(1, w)
    et = energie[tau + w - 1] - energie[tau - 1]
    tau = tau[:tmax]
    d = e0 + et[:tmax] - 2 * acf[1:tmax + 1]
    dn = d * tau / (np.cumsum(d) + 1e-12)
    zone = dn[tmin - 1:tmax]
    sous = np.where(zone < 0.2)[0]
    i = sous[0] if len(sous) else int(np.argmin(zone))
    while i + 1 < len(zone) and zone[i + 1] < zone[i]:
        i += 1
    if zone[i] > 0.5:
        return None
    return TAUX / (i + tmin)


def midi(hz):
    return int(round(69 + 12 * np.log2(hz / 440.0)))


def nom_note(m):
    return "%s%d" % (NOTES[m % 12], m // 12 - 1)


def chroma(S):
    freqs = np.fft.rfftfreq(2 * (S.shape[0] - 1), 1 / TAUX)
    ok = (freqs > 60) & (freqs < 5000)
    classes = np.round(12 * np.log2(freqs[ok] / 440.0)).astype(int) % 12
    v = np.zeros(12)
    np.add.at(v, classes, S[ok].mean(1))
    return v / (np.linalg.norm(v) + 1e-9)


# ------------------------------------------------------------------ 1. batterie
def coups_batterie(mono):
    """Liste des coups : dict(trame, classe, amplitude)."""
    S = spectre(mono)
    b_grave, b_medium, b_aigu = bins(30, 150), bins(200, 4000), bins(6000, 16000)
    b_corps, b_tout = bins(150, 5000), bins(30, 16000)
    e_grave, e_medium, e_aigu = flux(S, b_grave), flux(S, b_medium), flux(S, b_aigu)
    p_grave, p_medium, p_aigu = pics(e_grave), pics(e_medium), pics(e_aigu, ecart_s=0.045)
    coups = []
    grave_tot = S[b_grave].sum(0)
    for f in p_grave:
        g, m = energie_bande(S, f, b_grave), energie_bande(S, f, b_medium)
        avant = grave_tot[max(0, f - 6):max(1, f - 1)].mean()
        if grave_tot[f:f + 3].max() < 1.8 * avant:
            continue  # pas d'attaque nette : la basse 808 qui continue
        if g > 0.4 * m:
            coups.append({"trame": int(f), "classe": "Kicks"})
    trames_kick = np.array([c["trame"] for c in coups]) if coups else np.array([], dtype=int)
    for f in p_medium:
        pres_kick = len(trames_kick) and np.min(np.abs(trames_kick - f)) <= 3
        g, m = energie_bande(S, f, b_grave), energie_bande(S, f, b_medium)
        if pres_kick and m < 1.2 * g:
            continue  # c'est l'attaque du kick, pas un autre instrument
        if energie_bande(S, f, b_corps) < 0.25 * energie_bande(S, f, b_tout):
            continue  # presque tout est dans l'aigu : c'est un hi-hat (vu par la bande aiguë)
        bloc = S[bins(1000, 6000), f:f + int(0.05 * FPS)].mean(1) + 1e-9
        platitude = np.exp(np.log(bloc).mean()) / bloc.mean()  # bruit (snare, clap) ≈ 0,3+ ; tonal < 0,15
        coups.append({"trame": int(f), "classe": "Snares" if platitude > 0.18 else "Percus"})
    trames_snare = np.array([c["trame"] for c in coups if c["classe"] == "Snares"]) if coups else np.array([])
    e_hats = {int(f): energie_bande(S, f, b_aigu) for f in p_aigu}
    seuls = [e for f, e in e_hats.items() if not (len(trames_kick) and np.min(np.abs(trames_kick - f)) <= 2)]
    reference = float(np.median(seuls)) if seuls else 0.0
    for f in p_aigu:
        if len(trames_snare) and np.min(np.abs(trames_snare - f)) <= 2:
            continue  # le « tchak » aigu de la snare
        if len(trames_kick) and np.min(np.abs(trames_kick - f)) <= 2 and e_hats[int(f)] < 0.5 * reference:
            continue  # le claquement aigu du kick, pas un vrai hi-hat
        coups.append({"trame": int(f), "classe": "Hats & Cymbales"})
    coups.sort(key=lambda c: c["trame"])
    toutes = np.array([c["trame"] for c in coups])
    for c in coups:
        f = c["trame"]
        c["amplitude"] = float(np.abs(mono[f * SAUT:f * SAUT + int(0.05 * TAUX)]).max(initial=0))
        c["empreinte"] = empreinte(S, f)
        autres = toutes[(toutes > f) & (toutes <= f + int(0.25 * FPS))]
        c["libre_jusqua"] = int(autres[0]) if len(autres) else f + int(1.5 * FPS)
        if c["classe"] == "Hats & Cymbales":
            haut = S[b_aigu, f:f + int(1.5 * FPS)].sum(0)
            sous = np.where(haut < haut[:3].max() * 10 ** (-20 / 20))[0]
            c["tenue"] = (sous[0] if len(sous) else len(haut)) / FPS
    return coups, S


def regrouper(coups, seuil=0.965):
    """Regroupe les coups semblables d'une même classe. Renvoie la liste des groupes."""
    groupes = []
    for classe in GARDER:
        membres = sorted([c for c in coups if c["classe"] == classe], key=lambda c: -c["amplitude"])
        grp = []
        for c in membres:
            sims = [float(np.dot(c["empreinte"], g["centre"])) for g in grp]
            if sims and max(sims) >= seuil:
                g = grp[int(np.argmax(sims))]
                g["membres"].append(c)
            else:
                grp.append({"classe": classe, "centre": c["empreinte"], "membres": [c]})
        grp.sort(key=lambda g: -len(g["membres"]))
        gardes = [g for g in grp if len(g["membres"]) >= 3][:GARDER[classe]] or grp[:1]
        for g in grp:  # chaque coup rejoint le groupe gardé le plus proche
            if any(g is h for h in gardes):
                continue
            cible = max(gardes, key=lambda h: float(np.dot(g["centre"], h["centre"])))
            cible["membres"].extend(g["membres"])
        groupes.extend(gardes)
    for g in groupes:
        for c in g["membres"]:
            c["groupe"] = g
    return groupes


def extraire_coup(mono, g):
    """Choisit l'exemplaire le plus propre d'un groupe et le découpe."""
    classe = g["classe"]
    duree_max = {"Kicks": 0.7, "Snares": 0.6, "Percus": 0.6, "Hats & Cymbales": 1.5}[classe]
    membres = sorted(g["membres"], key=lambda c: -c["amplitude"])
    forts = membres[:max(1, len(membres) // 2)]
    meilleur = max(forts, key=lambda c: (c["libre_jusqua"] - c["trame"], c["amplitude"]))
    if classe == "Hats & Cymbales":
        duree_max = min(duree_max, max(0.15, 1.5 * nommer_hat_tenue(g) + 0.05))
    f = meilleur["trame"]
    debut = max(0, f * SAUT - 256)
    fin_libre = meilleur["libre_jusqua"] * SAUT - 128
    fin = min(debut + int(duree_max * TAUX), max(fin_libre, debut + int(0.08 * TAUX)))
    son = mono[debut:fin]
    if classe == "Hats & Cymbales":
        son = passe_haut(son, 2500)
    return finir(couper_queue(son))


def nommer_hat_tenue(g):
    return float(np.median([c.get("tenue", 0.1) for c in g["membres"]]))


def nommer_hat(g):
    tenue = nommer_hat_tenue(g)
    if tenue < 0.12:
        return "Hi-hat fermé"
    return "Hi-hat ouvert" if tenue < 0.5 else "Cymbale"


# ------------------------------------------------------------------ 2. tempo et grille
def tempo(env, approx=None):
    """Tempo (BPM) et phase des temps (secondes) à partir d'une enveloppe d'attaques.

    approx : tempo déjà connu à peu près (on ne fait alors que le réglage fin)."""
    e = env - lisser(env, int(FPS) | 1)
    e = np.maximum(e, 0)
    n = 1 << int(np.ceil(np.log2(2 * len(e))))
    spec = np.fft.rfft(e, n)
    ac = np.fft.irfft(spec * np.conj(spec))[:int(FPS * 6)]
    ac = ac / (ac[0] + 1e-9)
    meilleur, score_max = 100.0, -1
    for bpm in ([] if approx else np.arange(60, 181, 0.5)):
        lag = 60 * FPS / bpm
        s = sum(np.interp(k * lag, np.arange(len(ac)), ac) / k for k in (1, 2, 4) if k * lag < len(ac))
        s *= np.exp(-0.5 * (np.log2(bpm / 100) / 0.8) ** 2)
        if s > score_max:
            meilleur, score_max = bpm, s
    if approx:
        meilleur = approx
    # réglage fin : cohérence de phase sur toute la chanson
    t = np.arange(len(env)) / FPS
    fin, cohe = meilleur, -1
    for bpm in np.arange(meilleur - 1.5, meilleur + 1.5, 0.01):
        z = np.abs(np.sum(env * np.exp(-2j * np.pi * t * bpm / 60)))
        if z > cohe:
            fin, cohe = bpm, z
    z = np.sum(env * np.exp(-2j * np.pi * t * fin / 60))
    phase = (-np.angle(z) / (2 * np.pi)) % 1 * 60 / fin
    return float(fin), float(phase)


def periode_snare(coups):
    """Écart (s) le plus régulier entre les snares (= 2 temps, ou 4 temps en « demi-tempo »), ou None."""
    t = np.array([c["trame"] for c in coups if c["classe"] == "Snares"])
    if len(t) < 16:
        return None
    train = np.zeros(int(t.max()) + 1)
    train[t] = 1
    train = lisser(train, 3)
    n = 1 << int(np.ceil(np.log2(2 * len(train))))
    spec = np.fft.rfft(train, n)
    ac = np.fft.irfft(spec * np.conj(spec))[:int(5.5 * FPS)]
    ac = ac / (ac[0] + 1e-9)
    meilleur, score_max = None, 0.15
    for lag in range(int(0.55 * FPS), int(2.7 * FPS)):
        score = ac[lag] + 0.5 * np.interp(2 * lag, np.arange(len(ac)), ac)
        if score > score_max:
            meilleur, score_max = lag, score
    return meilleur / FPS if meilleur else None


def tempo_morceau(coups, env):
    """Tempo, phase et « demi-tempo » (snare une fois par mesure, comme en trap).

    L'autocorrélation seule confond souvent 144 et 96 BPM (hi-hats en triolets) : on se sert de la
    régularité des snares, qui tombent toutes les 2 temps (ou 4 en demi-tempo)."""
    bpm, phase = tempo(env)
    periode = periode_snare(coups)
    if not periode:
        return bpm, phase, False
    candidats = [(120 / periode, False), (240 / periode, True)]

    def ecart(b):  # distance à la zone de tempo habituelle 85–165 BPM
        return max(0.0, np.log2(85 / b), np.log2(b / 165))
    candidats.sort(key=lambda c: (round(ecart(c[0]), 3), abs(np.log2(c[0] / bpm))))
    choix, demi = candidats[0]
    if abs(np.log2(choix / bpm)) < 0.03:  # même tempo que le calcul général
        return bpm, phase, demi
    bpm, phase = tempo(env, approx=choix)
    return bpm, phase, demi


def caler_mesure(coups, bpm, phase, demi=False):
    """Choisit quel temps est le premier de la mesure (kick sur 1, snare sur 2 et 4, ou sur 3 en demi-tempo)."""
    d16 = 60 / bpm / 4
    meilleur, score_max = 0, -1e9
    for decalage in range(4):
        t0 = phase + decalage * 4 * d16
        s = 0
        for c in coups:
            pos = int(round((c["trame"] / FPS - t0) / d16)) % 16
            if c["classe"] == "Kicks":
                s += 2 if pos == 0 else 1 if pos == 8 else -0.5 if pos in (4, 12) else 0
            elif c["classe"] == "Snares" and demi:
                s += 2 if pos == 8 else -0.5 if pos in (0, 4, 12) else 0
            elif c["classe"] == "Snares":
                s += 2 if pos in (4, 12) else -0.5 if pos == 0 else 0
        if s > score_max:
            meilleur, score_max = decalage, s
    t0 = phase + meilleur * 4 * d16
    while t0 - 16 * d16 >= 0:
        t0 -= 16 * d16
    return t0


# ------------------------------------------------------------------ 3. basse et boucles
def notes_basse(mono):
    S = spectre(mono)
    env = flux(S, bins(30, 1000))
    attaques = pics(env, delta=0.1, ecart_s=0.09)
    notes = []
    for i, f in enumerate(attaques):
        debut = f * SAUT
        fin = attaques[i + 1] * SAUT if i + 1 < len(attaques) else debut + int(2 * TAUX)
        fin = min(fin, debut + int(2 * TAUX), len(mono))
        son = mono[max(0, debut - 128):fin]
        if len(son) < int(0.12 * TAUX) or np.abs(son).max() < 0.02:
            continue
        avant = mono[max(0, debut - int(0.06 * TAUX)):max(0, debut - int(0.01 * TAUX))]
        apres = mono[debut:debut + int(0.05 * TAUX)]
        montee = np.sqrt((apres ** 2).mean()) / (np.sqrt((avant ** 2).mean()) + 1e-6) if len(avant) else 9
        hz = hauteur(son)
        if hz and notes and montee < 1.6 and midi(hz) == notes[-1]["midi"] \
                and f - notes[-1]["trame"] < 2 * FPS:
            continue  # même note qui continue (rebond du kick dans la basse), pas une nouvelle attaque
        if hz and montee < 1.25:
            continue
        if hz:
            notes.append({"trame": int(f), "midi": midi(hz), "son": son, "amplitude": float(np.abs(son).max())})
    return notes


def boucles(mono_autres, mono_batterie, t0, bpm, segment, nb_en_plus=3):
    """Boucles d'une mesure (autres instruments) et boucle de batterie de 2 mesures."""
    mesure = int(round(4 * 60 / bpm * TAUX))
    debut_seg = int(round((t0 + segment * 32 * 15 / bpm) * TAUX))
    resultat = []
    for k in range(2):
        a = debut_seg + k * mesure
        if a + mesure <= len(mono_autres) and np.abs(mono_autres[a:a + mesure]).max() > 0.02:
            resultat.append(("Boucle mesure %d" % (k + 1), mono_autres[a:a + mesure], 16 * k))
    a = debut_seg
    if a + 2 * mesure <= len(mono_batterie):
        resultat.append(("Batterie (2 mesures)", mono_batterie[a:a + 2 * mesure], None))
    # d'autres mesures différentes ailleurs dans la chanson
    signatures, depart = [], int(round(t0 * TAUX))
    for k, (nom, son, _) in enumerate(resultat[:2]):
        signatures.append(np.concatenate([chroma(spectre(son)), [0]]))
    candidats = []
    for a in range(depart, len(mono_autres) - mesure, mesure):
        bloc = mono_autres[a:a + mesure]
        energie = float(np.sqrt((bloc ** 2).mean()))
        if energie > 0.01:
            candidats.append((energie, a))
    candidats.sort(reverse=True)
    ajoutes = 0
    for energie, a in candidats:
        if ajoutes >= nb_en_plus:
            break
        bloc = mono_autres[a:a + mesure]
        sig = np.concatenate([chroma(spectre(bloc)), [0]])
        if all(float(np.dot(sig, s)) < 0.93 for s in signatures):
            signatures.append(sig)
            ajoutes += 1
            resultat.append(("Boucle %d" % (ajoutes + 2), bloc, None))
    return resultat


# ------------------------------------------------------------------ 4. motif
def segment_representatif(coups, t0, bpm, nb_trames):
    """Indice du passage de 2 mesures le plus typique de la chanson, et ses coups."""
    d16 = 60 / bpm / 4
    par_segment = {}
    for c in coups:
        g = int(round((c["trame"] / FPS - t0) / d16))
        if g < 0:
            continue
        c["pas"] = g % 32
        par_segment.setdefault(g // 32, []).append(c)
    if not par_segment:
        return 0
    ids = {id(g): i for i, g in enumerate({id(c["groupe"]): c["groupe"] for c in coups}.values())}
    matrices = {}
    for s, liste in par_segment.items():
        m = np.zeros((len(ids), 32), dtype=bool)
        for c in liste:
            m[ids[id(c["groupe"])], c["pas"]] = True
        matrices[s] = m
    actifs = [s for s, m in matrices.items() if m.sum() >= 0.5 * max(x.sum() for x in matrices.values())]

    def jaccard(a, b):
        u = np.logical_or(a, b).sum()
        return np.logical_and(a, b).sum() / u if u else 0

    return max(actifs, key=lambda s: sum(jaccard(matrices[s], matrices[o]) for o in actifs if o != s))


# ------------------------------------------------------------------ tout enchaîner
def creer_kit(pistes, titre, dossier_sortie, signaler=None, arret=None, debut=75, fin=99):
    """pistes : dict « drums », « bass », « other » (2 × N). Renvoie (chemin du zip, résumé)."""
    signaler = signaler or (lambda t, p=None: print(t))

    def etape(texte, part):
        if arret is not None and arret.is_set():
            from separation import Annule
            raise Annule()
        signaler(texte, debut + (fin - debut) * part)

    batterie = pistes["drums"].mean(0).astype(np.float32)
    basse = pistes["bass"].mean(0).astype(np.float32)
    autres = pistes["other"].mean(0).astype(np.float32)

    etape("Kit BeatLab : découpage de la batterie…", 0)
    coups, S = coups_batterie(batterie)
    groupes = regrouper(coups) if coups else []

    etape("Kit BeatLab : recherche du tempo…", 0.3)
    env = flux(S, bins(30, 16000))
    if np.abs(batterie).max() < 0.02:  # pas de batterie : tempo sur les autres instruments
        env = flux(spectre(autres + basse), bins(30, 16000))
    bpm, phase, demi = tempo_morceau(coups, env)
    t0 = caler_mesure(coups, bpm, phase, demi)
    segment = segment_representatif(coups, t0, bpm, S.shape[1]) if coups else 0

    samples, pistes_motif, fichiers = [], [], {}

    def ajouter(ident, nom, categorie, son, en_plus=None):
        chemin = "sons/%s.wav" % ident
        fichiers[chemin] = finir(son)
        d = {"id": ident, "nom": nom, "categorie": categorie, "fichier": chemin,
             "duree": round(len(son) / TAUX, 3)}
        d.update(en_plus or {})
        samples.append(d)

    etape("Kit BeatLab : choix des meilleurs sons…", 0.45)
    compteurs = {}
    noms_classe = {"Kicks": "Kick", "Snares": "Snare", "Percus": "Percu"}
    d16 = 60 / bpm / 4
    for g in groupes:
        classe = g["classe"]
        base = nommer_hat(g) if classe == "Hats & Cymbales" else noms_classe[classe]
        compteurs[base] = compteurs.get(base, 0) + 1
        nom = "%s %d" % (base, compteurs[base])
        ident = "%s-%d" % (base.lower().replace(" ", "-").replace("é", "e"), compteurs[base])
        ajouter(ident, nom, classe, extraire_coup(batterie, g), {"utilisations": len(g["membres"])})
        g["sample"] = ident
        # place dans le motif : coups du passage choisi
        dans_segment = [c for c in g["membres"]
                        if int(round((c["trame"] / FPS - t0) / d16)) // 32 == segment]
        if dans_segment:
            amp_max = max(c["amplitude"] for c in g["membres"]) or 1
            pas = {}
            for c in dans_segment:
                vel = round(min(1.0, 0.45 + 0.6 * c["amplitude"] / amp_max), 2)
                pas[c["pas"]] = max(vel, pas.get(c["pas"], 0))
            pistes_motif.append({"sample": ident, "vol": 0.8, "pan": 0, "pitch": 0, "rev": 0.05,
                                 "choke": False, "mute": False, "solo": False,
                                 "s": [[p, v, 0, 1] for p, v in sorted(pas.items())]})

    etape("Kit BeatLab : notes de basse…", 0.6)
    notes = notes_basse(basse)
    if notes:
        compte = {}
        for n in notes:
            compte[n["midi"]] = compte.get(n["midi"], 0) + 1
        principales = sorted(compte, key=lambda m: -compte[m])[:3]
        racine = principales[0]
        for m in principales:
            meilleures = sorted([n for n in notes if n["midi"] == m], key=lambda n: (-len(n["son"]), -n["amplitude"]))
            son = couper_queue(meilleures[0]["son"])
            ident = "basse-%s" % nom_note(m).lower().replace("#", "d").replace("é", "e")
            ajouter(ident, "Basse (%s)" % nom_note(m), "808 & Basses", son,
                    {"note_midi": m, "utilisations": compte[m]})
        pas = {}
        for n in notes:
            g = int(round((n["trame"] / FPS - t0) / d16))
            if g // 32 == segment:
                ecart = int(np.clip(n["midi"] - racine, -12, 12))
                pas[g % 32] = [g % 32, 0.85, ecart, 1]
        if pas:
            pistes_motif.append({"sample": "basse-%s" % nom_note(racine).lower().replace("#", "d").replace("é", "e"),
                                 "vol": 0.8, "pan": 0, "pitch": 0, "rev": 0.02, "choke": True,
                                 "mute": False, "solo": False, "s": [pas[k] for k in sorted(pas)]})

    etape("Kit BeatLab : boucles d'instruments…", 0.75)
    for i, (nom, son, place) in enumerate(boucles(autres, batterie, t0, bpm, segment)):
        ident = "boucle-%d" % (i + 1)
        ajouter(ident, nom, "Boucles", son, {"mesures": 2 if "2 mesures" in nom else 1})
        if place is not None:
            pistes_motif.append({"sample": ident, "vol": 0.7, "pan": 0, "pitch": 0, "rev": 0.05,
                                 "choke": False, "mute": False, "solo": False, "s": [[place, 0.85, 0, 1]]})

    etape("Kit BeatLab : enregistrement du kit…", 0.92)
    bpm_entier = int(round(bpm))
    kit = {
        "format": "beatlab-kit", "version": 1, "titre": titre, "createur": "Enlève voix",
        "bpm": bpm_entier, "bpm_exact": round(bpm, 2),
        "samples": samples,
        "projet": {"v": 1, "bpm": bpm_entier, "swing": 0, "steps": 32, "tracks": pistes_motif},
    }
    os.makedirs(dossier_sortie, exist_ok=True)
    chemin = os.path.join(dossier_sortie, "%s - kit BeatLab.zip" % titre)
    with zipfile.ZipFile(chemin, "w", zipfile.ZIP_STORED) as z:
        z.writestr("kit.json", json.dumps(kit, ensure_ascii=False, indent=1))
        for nom, son in fichiers.items():
            z.writestr(nom, wav_mono(son))
    resume = {"bpm": round(bpm, 1), "samples": len(samples), "pistes": len(pistes_motif),
              "par_categorie": {}}
    for s in samples:
        resume["par_categorie"][s["categorie"]] = resume["par_categorie"].get(s["categorie"], 0) + 1
    return chemin, resume


def wav_mono(son):
    import soundfile as sf
    tampon = io.BytesIO()
    sf.write(tampon, np.clip(son, -1, 1), TAUX, subtype="PCM_16", format="WAV")
    return tampon.getvalue()
