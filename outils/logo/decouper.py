"""BARRO — calques du logo officiel, extraits de l'image d'origine (aucun redessin).
Usage : python3 decouper.py <logo.png> <dossier_sortie>
Sortie : un PNG transparent par calque (recadré) + calques.json (position de chaque calque).
"""
import json, os, sys
import numpy as np, cv2
from PIL import Image
from scipy import ndimage as ndi

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
img = Image.open(src).convert("RGB")
if img.size != (1536, 1024):  # le découpage est réglé sur le logo officiel en 1536 x 1024
    img = img.resize((1536, 1024), Image.LANCZOS)
im = np.asarray(img)
H, W, _ = im.shape
f = im.astype(np.int16)
mn, mx = f.min(2), f.max(2)
hsv = cv2.cvtColor(im, cv2.COLOR_RGB2HSV).astype(np.int16)   # h 0..180
h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
YY, XX = np.mgrid[0:H, 0:W]

# 1) fond = blanc relié au bord, plus les grandes zones blanches enfermées (pas les fines bandes blanches du livre)
blanc = (mn > 228) & (mx - mn < 26)
lab = cv2.connectedComponents(blanc.astype(np.uint8), connectivity=4)[1]
bord = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
fond = np.isin(lab, list(bord))
epais = cv2.erode(blanc.astype(np.uint8), np.ones((11, 11), np.uint8)) > 0
for i in set(np.unique(lab[epais])) - {0} - bord:
    fond |= lab == i
objet = ~fond

dore = (h >= 10) & (h <= 36) & (s > 70) & (v > 110) & objet
vert = (h >= 35) & (h <= 95) & (v < 175) & objet

def poly(pts):
    m = np.zeros((H, W), np.uint8); cv2.fillPoly(m, [np.array(pts, np.int32)], 1); return m > 0
def boite(x0, y0, x1, y1): return (XX >= x0) & (XX < x1) & (YY >= y0) & (YY < y1)
def composantes(m, mini=1):
    n, l, st, _ = cv2.connectedComponentsWithStats(m.astype(np.uint8), connectivity=8)
    return [(l == i, st[i]) for i in range(1, n) if st[i, 4] >= mini]

graines = {}
# --- texte
zone_t = boite(598, 360, 1525, 618)
corps = sorted([c for c in composantes(vert & zone_t, 1500)], key=lambda c: c[1][0])
regions = []
for nom, (m, _) in zip(["lettre_B", "lettre_A", "lettre_R1", "lettre_R2", "lettre_O"], corps):
    pts = cv2.findNonZero(m.astype(np.uint8))
    enveloppe = np.zeros((H, W), np.uint8); cv2.fillPoly(enveloppe, [cv2.convexHull(pts)], 1)
    region = cv2.dilate(enveloppe, np.ones((31, 31), np.uint8)) > 0
    graines[nom] = m
    regions.append(region)
dans_lettre = np.any(regions, axis=0)
grand_or = [m for m, st in composantes(dore & (XX > 760), 1500)]
arc = np.zeros((H, W), bool); bas = np.zeros((H, W), bool)
for m in grand_or:
    ys = np.where(m)[0]
    if ys.min() > 660: bas |= m
    elif (m & ~dans_lettre).sum() > 0.5 * m.sum() or ys.min() < 330: arc |= m & ~dans_lettre
graines["arc_haut"] = arc
graines["trait_bas"] = bas
graines["slogan"] = objet & boite(700, 622, 1505, 712) & ~bas & ~dans_lettre
# --- emblème
# chapeau = tout ce qui est relié au plateau du chapeau, au-dessus du liseré blanc qui le sépare de la tête
clair = (mn > 215) & (mx - mn < 40)
mc = (~clair).astype(np.uint8); mc[330:, 200:] = 0; mc[420:] = 0; mc[:, 620:] = 0
lc = cv2.connectedComponents(mc, connectivity=4)[1]
cap_poly = lc == lc[150, 350]
comps_or = composantes(dore & (XX < 760), 200)
def comp_autour(x, y, r=6):
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            for m, st in comps_or:
                if m[y + dy, x + dx]: return m
    raise SystemExit(f"aucune composante dorée près de ({x},{y})")
pompon = comp_autour(166, 380)
graines["chapeau"] = objet & (cap_poly | pompon)
cer = comp_autour(300, 330) | comp_autour(330, 480)
cer = ndi.binary_fill_holes(cv2.morphologyEx(cer.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8)) > 0)
cer = (cv2.dilate(cer.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0) & objet & ~(vert & (v > 60) & (s > 120) & ~cer)
graines["cerveau"] = cer
ruban = comp_autour(80, 520) | comp_autour(600, 330)
avant = ruban & (XX > 205) & (YY > 455) & (XX < 500)
graines["ruban"] = ruban & ~avant
graines["ruban_avant"] = avant
pix = np.zeros((H, W), bool)
for m, st in composantes(objet & boite(512, 110, 748, 330) & ~cap_poly, 12):
    x, y, w, hh, a = st
    if a < 2600 and 0.6 < w / max(hh, 1) < 1.6 and a > 0.6 * w * hh: pix |= m
graines["pixels"] = pix
cou = poly([(255, 598), (398, 702), (560, 592), (520, 560), (300, 560)])
livre_or = np.any([m for m, st in comps_or if st[1] >= 585 and st[4] > 2000], axis=0)
graines["livre"] = (objet & ~cou & (YY > 618) & (XX < 750) & ~graines["ruban"]) | livre_or
graines["tete"] = (vert & boite(195, 262, 600, 600) & ~cap_poly & ~cer & ~ruban) | (vert & cou & ~livre_or)

noms = list(graines)
marq = np.zeros((H, W), np.int32)
for k, n in enumerate(noms, 1):
    marq[graines[n] & (marq == 0)] = k
# chaque pixel restant du logo -> graine la plus proche
_, idx = ndi.distance_transform_edt(marq == 0, return_indices=True)
lab = marq[idx[0], idx[1]]
lab[fond] = 0
k_tete, k_ra, k_ch = noms.index("tete") + 1, noms.index("ruban_avant") + 1, noms.index("chapeau") + 1
blanc_fin = blanc & objet & (lab == k_tete)
d_ra = ndi.distance_transform_edt(~graines["ruban_avant"]); d_ch = ndi.distance_transform_edt(~graines["chapeau"])
lab[blanc_fin & (d_ra < 12)] = k_ra
lab[blanc_fin & (d_ch < 14) & (d_ra >= 12)] = k_ch

# alpha doux sur les bords (le logo est posé sur du blanc)
couleur = im.astype(np.float32)
interieur = cv2.erode(objet.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
_, idx2 = ndi.distance_transform_edt(~interieur, return_indices=True)
f_int = couleur[idx2[0], idx2[1]]
alpha = np.ones((H, W), np.float32)
bordure = objet & ~interieur
num = (255 - couleur).sum(2); den = np.maximum((255 - f_int).sum(2), 1)
alpha[bordure] = np.clip(num[bordure] / den[bordure], 0, 1)
alpha[fond] = 0
# bord extérieur : 1 px de fond adouci
anneau = (cv2.dilate(objet.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0) & fond
_, idx3 = ndi.distance_transform_edt(~objet, return_indices=True)
f_out = couleur[idx3[0], idx3[1]]
num3 = (255 - couleur).sum(2); den3 = np.maximum((255 - f_out).sum(2), 1)
alpha[anneau] = np.clip(num3[anneau] / den3[anneau], 0, 1) * 0.9
lab[anneau] = lab[idx3[0], idx3[1]][anneau]
rgb = np.where((bordure | anneau)[..., None], f_int * bordure[..., None] + f_out * anneau[..., None], couleur)

def remplir_tete(a, c):
    """Tête complète et unie sous le cerveau, le ruban et le chapeau : elle peut bouger seule sans trou."""
    m = a > 0.5
    n, l, st, _ = cv2.connectedComponentsWithStats(m.astype(np.uint8), connectivity=8)
    m = l == (1 + np.argmax(st[1:, 4]))
    plein = m.copy()
    for y in range(240, 605):
        xs = np.where(m[y, 190:610])[0]
        if len(xs) > 1: plein[y, 190 + xs[0]:190 + xs[-1] + 1] = True
    crane = (((XX - 376) / 170.0) ** 2 + ((YY - 382) / 146.0) ** 2 <= 1) & (YY < 300)
    plein = ndi.binary_fill_holes(plein | crane)
    plein = cv2.morphologyEx(plein.astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (41, 41))) > 0
    plein = cv2.morphologyEx(plein.astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15))) > 0
    plein &= ~fond | crane
    voisins = cv2.dilate((graines["cerveau"] | graines["ruban"] | graines["ruban_avant"] | graines["chapeau"]).astype(np.uint8), np.ones((25, 25), np.uint8)) > 0
    pur = m & (h >= 40) & (h <= 90) & (s > 110) & (v > 20) & (v < 170) & ~voisins
    lisse = None
    for sig in (120, 50, 18):  # du plus large au plus fin : chaque échelle affine la précédente là où elle a assez de matière
        poids = cv2.GaussianBlur(pur.astype(np.float32), (0, 0), sig)
        couche = np.dstack([cv2.GaussianBlur(c[..., i] * pur, (0, 0), sig) for i in range(3)]) / np.maximum(poids, 1e-6)[..., None]
        lisse = couche if lisse is None else np.where((poids > 0.08)[..., None], couche, lisse)
    remplace = plein & ~pur
    c2 = np.where(remplace[..., None], lisse, c)
    # lueur dorée du cerveau sur la tête : elle part avec le calque du cerveau
    OR = np.array([246, 178, 27], np.float32)
    pres = plein & (ndi.distance_transform_edt(~graines["cerveau"]) < 40) & m & ~graines["cerveau"]
    dS = OR - lisse
    al = np.clip(((couleur - lisse) * dS).sum(2) / np.maximum((dS * dS).sum(2), 1), 0, 1)
    al[~pres] = 0
    global lueur, plein_tete
    lueur = al.astype(np.float32); plein_tete = plein
    a2 = np.where(plein, np.where(m & ~remplace, a, 1.0), 0.0).astype(np.float32)
    bord_ext = plein & ~(cv2.erode(plein.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0) & ~m
    a2[bord_ext] = 0.6
    return a2, c2.astype(np.float32)

info = {"largeur": W, "hauteur": H, "calques": []}
ORDRE = ["ruban", "tete", "cerveau", "ruban_avant", "chapeau", "pixels", "livre", "arc_haut", "lettre_B", "lettre_A", "lettre_R1", "lettre_R2", "lettre_O", "slogan", "trait_bas"]
for n in ORDRE:
    k = noms.index(n) + 1
    a = np.where(lab == k, alpha, 0).astype(np.float32)
    c = rgb.copy()
    if n == "tete":
        a, c = remplir_tete(a, c)
    if n == "cerveau":
        hors = a < 0.02
        a = np.where(hors, lueur, a); c = np.where((hors & (lueur > 0))[..., None], np.array([246, 178, 27], np.float32), c)
    if n in ("ruban_avant", "chapeau"):
        d = ndi.distance_transform_edt(~graines[n])
        liseré = (fond | blanc) & plein_tete & (d < (14 if n == "ruban_avant" else 40)) & (lab != k)
        if n == "chapeau": liseré &= YY < 312
        a = np.where(liseré, 1.0, a).astype(np.float32); c = np.where(liseré[..., None], couleur, c)
    ys, xs = np.where(a > 0.01)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    rgba = np.dstack([c[y0:y1, x0:x1], a[y0:y1, x0:x1] * 255]).clip(0, 255).astype(np.uint8)
    Image.fromarray(rgba, "RGBA").save(os.path.join(out, f"{n}.png"), optimize=True)
    info["calques"].append({"nom": n, "x": int(x0), "y": int(y0), "l": int(x1 - x0), "h": int(y1 - y0)})
json.dump(info, open(os.path.join(out, "calques.json"), "w"), indent=1)
print("calques :", ", ".join(c["nom"] for c in info["calques"]))
