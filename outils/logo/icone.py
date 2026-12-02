"""BARRO — icône de l'application : l'emblème seul (sans le texte), recomposé depuis les calques du logo.
Usage : python3 icone.py <dossier_calques> <dossier_res_android>
"""
import json, os, sys
from PIL import Image

d = sys.argv[1]; info = json.load(open(os.path.join(d, "calques.json")))
EMBLEME = ["ruban", "tete", "cerveau", "ruban_avant", "chapeau", "pixels", "livre"]
toile = Image.new("RGBA", (info["largeur"], info["hauteur"]), (255, 255, 255, 0))
for c in info["calques"]:
    if c["nom"] in EMBLEME:
        toile.alpha_composite(Image.open(os.path.join(d, c["nom"] + ".png")), (c["x"], c["y"]))
emb = toile.crop(toile.getbbox())
cote = 1024; utile = int(cote * 0.86)
k = utile / max(emb.size); emb = emb.resize((round(emb.width * k), round(emb.height * k)), Image.LANCZOS)
fond = Image.new("RGBA", (cote, cote), (255, 255, 255, 255))
fond.alpha_composite(emb, ((cote - emb.width) // 2, (cote - emb.height) // 2))
fond = fond.convert("RGB")
for dossier, taille in {"mipmap-mdpi": 48, "mipmap-hdpi": 72, "mipmap-xhdpi": 96, "mipmap-xxhdpi": 144, "mipmap-xxxhdpi": 192}.items():
    p = os.path.join(sys.argv[2], dossier); os.makedirs(p, exist_ok=True)
    fond.resize((taille, taille), Image.LANCZOS).save(os.path.join(p, "ic_launcher.png"))
fond.resize((256, 256), Image.LANCZOS).save(os.path.join(d, "embleme.png"))
print("icône BARRO installée")
