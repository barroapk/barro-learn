import 'dart:math' as math;
import 'dart:ui';

/// Gestes du professeur : soulignement simple ou double, cercle, flèche, rature.
/// La même géométrie sert au trait dessiné et au trajet de la main : ils ne peuvent pas se décaler.
/// Tout dépend seulement de la progression p (0 → 1) : pause, retour et reprise redonnent le même dessin.

const dureeSouligneSimple = 520;
const dureeSouligneDouble = 1100;
const dureeCercleGeste = 900;
const dureeBarreGeste = 600;
const dureeFlecheGeste = 950;

/// Départ doux, arrivée douce : le geste d'une vraie main.
double adoucir(double p) => p * p * (3 - 2 * p);

/// Petite variation propre à chaque élément, toujours la même (aucun hasard au rejeu).
int graine(String id) {
  var h = 7;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

double _phase(int g) => (g % 628) / 100;

/// Un geste = un ou plusieurs traits. Entre deux traits, la main se lève et se déplace vite.
class Trace {
  Trace(List<List<Offset>> traits) {
    for (var k = 0; k < traits.length; k++) {
      final t = traits[k];
      if (k > 0 && _segments.isNotEmpty) {
        final depuis = _segments.last.b;
        _segments.add(_Segment(depuis, t.first, false, (t.first - depuis).distance * 0.35));
      }
      for (var i = 1; i < t.length; i++) {
        _segments.add(_Segment(t[i - 1], t[i], true, (t[i] - t[i - 1]).distance));
      }
    }
    for (final s in _segments) {
      _total += s.poids;
    }
  }

  final _segments = <_Segment>[];
  var _total = 0.0;

  /// Position de la pointe du feutre.
  Offset point(double p) {
    if (_segments.isEmpty) return Offset.zero;
    var reste = adoucir(p.clamp(0.0, 1.0).toDouble()) * _total;
    for (final s in _segments) {
      if (reste <= s.poids || identical(s, _segments.last)) {
        final f = s.poids <= 0 ? 1.0 : (reste / s.poids).clamp(0.0, 1.0).toDouble();
        return Offset.lerp(s.a, s.b, f)!;
      }
      reste -= s.poids;
    }
    return _segments.last.b;
  }

  /// Dessine la partie déjà tracée.
  void dessiner(Canvas canvas, Paint paint, double p) {
    if (p <= 0 || _segments.isEmpty) return;
    var reste = adoucir(p.clamp(0.0, 1.0).toDouble()) * _total;
    final chemin = Path();
    var leve = true;
    for (final s in _segments) {
      if (reste <= 0) break;
      final f = s.poids <= 0 ? 1.0 : (reste / s.poids).clamp(0.0, 1.0).toDouble();
      reste -= s.poids;
      if (!s.visible) {
        leve = true;
        continue;
      }
      if (leve) {
        chemin.moveTo(s.a.dx, s.a.dy);
        leve = false;
      }
      final fin = Offset.lerp(s.a, s.b, f)!;
      chemin.lineTo(fin.dx, fin.dy);
    }
    canvas.drawPath(chemin, paint);
  }
}

class _Segment {
  _Segment(this.a, this.b, this.visible, this.poids);
  final Offset a;
  final Offset b;
  final bool visible;
  final double poids;
}

List<Offset> _ligne(Offset a, Offset b, int g, double ondulation, {int n = 18}) {
  final ph = _phase(g);
  final normale = Offset(-(b - a).dy, (b - a).dx) / math.max(1.0, (b - a).distance);
  return [
    for (var i = 0; i <= n; i++)
      Offset.lerp(a, b, i / n)! + normale * (ondulation * math.sin(i / n * math.pi * 2.2 + ph)),
  ];
}

/// Soulignement sous une boîte : un trait, ou deux traits successifs (le second un peu plus court).
Trace traceSouligne(Size b, bool double, int g) {
  final premier = _ligne(Offset(4, b.height - 1), Offset(b.width - 4, b.height + 1), g, 1.3);
  if (!double) return Trace([premier]);
  final second = _ligne(Offset(12, b.height + 6), Offset(b.width - 14, b.height + 7), g + 97, 1.1);
  return Trace([premier, second]);
}

/// Cercle à main levée autour d'une boîte : il déborde un peu et se referme en chevauchant son départ.
Trace traceCercle(Size b, int g) {
  final ph = _phase(g);
  final cx = b.width / 2;
  final cy = b.height / 2;
  final rx = b.width / 2 + 10;
  final ry = b.height / 2 + 8;
  final debut = -math.pi / 2 - 0.35;
  const balayage = 2 * math.pi + 0.55;
  const n = 56;
  return Trace([
    [
      for (var i = 0; i <= n; i++)
        () {
          final u = i / n;
          final a = debut + balayage * u;
          final k = 1 + 0.035 * math.sin(2 * a + ph) + 0.03 * u;
          return Offset(cx + rx * k * math.cos(a), cy + ry * k * math.sin(a));
        }(),
    ],
  ]);
}

/// Rature : un trait légèrement montant, qui dépasse un peu du mot.
Trace traceBarre(Size b, int g) =>
    Trace([_ligne(Offset(-2, b.height * 0.64), Offset(b.width + 2, b.height * 0.38), g, 1.6)]);

/// Taille de la case d'une flèche selon sa direction.
Size tailleFleche(String direction) =>
    direction == 'bas' || direction == 'haut' ? const Size(30, 48) : const Size(58, 30);

/// Flèche : le trait part de l'origine, puis la pointe se dessine en deux petits traits.
Trace traceFleche(String direction, int g) {
  final s = tailleFleche(direction);
  late Offset a;
  late Offset b;
  switch (direction) {
    case 'bas':
      a = Offset(s.width / 2, 4);
      b = Offset(s.width / 2, s.height - 4);
    case 'haut':
      a = Offset(s.width / 2, s.height - 4);
      b = Offset(s.width / 2, 4);
    case 'gauche':
      a = Offset(s.width - 4, s.height / 2);
      b = Offset(4, s.height / 2);
    default:
      a = Offset(4, s.height / 2);
      b = Offset(s.width - 4, s.height / 2);
  }
  final axe = (b - a) / (b - a).distance;
  final cote = Offset(-axe.dy, axe.dx);
  return Trace([
    _ligne(a, b, g, 1.8, n: 14),
    [b, b - axe * 10 + cote * 7],
    [b, b - axe * 10 - cote * 7],
  ]);
}
