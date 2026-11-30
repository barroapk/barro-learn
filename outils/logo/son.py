"""BARRO — signature sonore d'ouverture (composée par programme, libre de droits).
Usage : python3 son.py <sortie.wav>
Ouverture douce, montée, un petit tintement par lettre B-A-R-R-O, accord final chaleureux.
"""
import sys, wave
import numpy as np

SR = 44100
DUREE = 4.6
t = np.arange(int(SR * DUREE)) / SR
son = np.zeros_like(t)

def note(f): return 440.0 * 2 ** ((f - 69) / 12)
def cloche(debut, midi, duree=1.2, vol=0.25, brillance=0.35):
    i = int(debut * SR); n = int(duree * SR); x = np.arange(n) / SR
    fr = note(midi)
    env = np.exp(-x * 4.5 / duree) * (1 - np.exp(-x * 400))
    onde = np.sin(2 * np.pi * fr * x) + brillance * np.sin(2 * np.pi * fr * 2.01 * x) * np.exp(-x * 6) + 0.12 * np.sin(2 * np.pi * fr * 3.0 * x) * np.exp(-x * 9)
    fin = min(len(son), i + n); son[i:fin] += vol * (env * onde)[:fin - i]
def nappe(debut, fin_, midis, vol=0.10):
    m = (t >= debut) & (t < fin_); x = t[m] - debut; L = fin_ - debut
    env = np.clip(x / (L * 0.45), 0, 1) ** 2 * np.clip((L - x) / (L * 0.35), 0, 1)
    for k in midis:
        fr = note(k)
        son[m] += vol * env * (np.sin(2 * np.pi * fr * x) + 0.5 * np.sin(2 * np.pi * fr * 1.003 * x + 1.3)) / 1.5

nappe(0.0, 1.9, [48, 55, 60, 64], 0.07)              # ouverture douce (livre, tête)
for k, (d, m) in enumerate([(0.85, 72), (1.05, 76), (1.25, 79), (1.45, 84)]):
    cloche(d, m, 1.0, 0.13 + 0.02 * k)               # montée (cerveau, chapeau, ruban)
for k, m in enumerate([76, 79, 81, 84, 88]):          # B A R R O : petits tintements
    cloche(1.70 + 0.11 * k, m, 0.55, 0.16, 0.5)
cloche(2.75, 96, 1.4, 0.07, 0.6)                      # reflet
for m in (60, 64, 67, 72, 76):                        # signature finale
    cloche(2.95, m, 1.65, 0.11, 0.25)
nappe(2.8, 4.6, [48, 55, 60], 0.05)

# léger écho, normalisation douce
retard = int(0.18 * SR); echo = np.zeros_like(son); echo[retard:] = son[:-retard] * 0.22
son = son + echo
son = np.tanh(son * 1.4) / np.tanh(1.4)
son *= 0.85 / np.max(np.abs(son))
fondu = int(0.25 * SR); son[-fondu:] *= np.linspace(1, 0, fondu)
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((son * 32767).astype(np.int16).tobytes())
print("son d'ouverture :", sys.argv[1], f"{DUREE:.1f} s")
