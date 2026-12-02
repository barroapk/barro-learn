import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'gestes.dart';
import 'mise_en_page.dart';
import 'moteur.dart';

/// Un élément du tableau. Son état visible est entièrement calculé à partir du temps audio.
class ElementTableau {
  ElementTableau({
    required this.id,
    required this.genre,
    required this.zone,
    required this.tApparition,
    this.texte,
    this.style = 'note',
    this.url,
    this.animer = false,
    this.couleur = 'noir',
    this.dureeEcriture = 1200,
    this.dessin,
    this.dureeDessin = 2000,
    this.figure,
    this.dureeFigure = 3000,
    this.groupe,
    this.aCote,
    this.notion = false,
  });
  final String? groupe; // éléments écrits sur la même ligne
  final String? aCote; // image posée à côté d'une autre
  final bool notion; // ouvre une notion numérotée
  final String? dessin;
  final int dureeDessin;
  final Map? figure;
  final int dureeFigure;
  final String id;
  final String genre;
  final String zone;
  final String style;
  final String? texte;
  final String? url;
  final int tApparition;
  final bool animer;
  final String couleur;
  final int dureeEcriture;
  String marque = 'rouge';
  int? tSouligne;
  int? tCercle;
  int? tSurligne;
  int? tEfface;
  int? tBarre;
  bool doubleSouligne = false; // deux traits sous une notion importante
  String direction = 'droite'; // sens d'une flèche
}

int dureeSouligneDe(ElementTableau e) => e.doubleSouligne ? dureeSouligneDouble : dureeSouligneSimple;

double prog(int t, int? t0, int dureeMs) => t0 == null ? 0 : ((t - t0) / dureeMs).clamp(0.0, 1.0).toDouble();

List<String> _cibles(dynamic c) => c is List ? [for (final x in c) x as String] : [c as String];

String? _groupe(Map c, String zone) {
  final l = c['ligne'] as String?;
  if (l != null) return l;
  return zone == 'bas' ? 'bas-${c['_seg'] ?? 0}' : null;
}

bool _estNotion(Map c, String zone) =>
    c['notion'] == true || (c['notion'] != false && c['style'] == 'notion' && zone != 'brouillon' && zone != 'titre');

/// Environ 160 ms par lettre (rythme d'une main), sans jamais déborder sur le geste suivant.
int calculerEcriture(String? texte, int ecart) {
  final voulu = ((texte?.length ?? 4) * 160).clamp(700, 4500).toInt();
  return math.max(400, math.min(voulu, ecart - 150));
}

Widget _imageMedia(String u, {ImageErrorWidgetBuilder? errorBuilder}) => u.startsWith('/')
    ? Image.file(File(u), fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: errorBuilder)
    : Image.network(u, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: errorBuilder);

/// Environ 2,2 ms par pixel de trait, sans déborder sur le geste suivant.
int calculerDessin(Dessin? d, int ecart, [int marge = 150]) {
  if (d == null) return dureeImage;
  final voulu = (d.total * 2.2).clamp(1500, 7000).toInt();
  return math.max(800, math.min(voulu, ecart - marge));
}

Offset _versBoite(Dessin d, Offset p, Size s) {
  final k = math.min(s.width / d.largeur, s.height / d.hauteur);
  return Offset((s.width - d.largeur * k) / 2 + p.dx * k, (s.height - d.hauteur * k) / 2 + p.dy * k);
}

Map<String, ElementTableau> etatTableau(ScenePrete s, int t) {
  final els = <String, ElementTableau>{};
  for (final e in s.evenements) {
    if (e.tMs > t) break;
    final c = e.cmd;
    final id = c['id'] as String?;
    switch (c['type']) {
      case 'board.write':
        els[id!] = ElementTableau(
          id: id,
          genre: 'texte',
          zone: (c['zone'] ?? 'droite') as String,
          groupe: _groupe(c, (c['zone'] ?? 'droite') as String),
          notion: _estNotion(c, (c['zone'] ?? 'droite') as String),
          tApparition: e.tMs,
          texte: c['texte'] as String?,
          style: (c['style'] ?? 'note') as String,
          animer: c['animation'] == 'ecriture_manuscrite',
          couleur: (c['couleur'] ?? couleurParDefaut[c['style'] ?? 'note'] ?? 'noir') as String,
          dureeEcriture: calculerEcriture(c['texte'] as String?, ((c['_suivant'] as int?) ?? (e.tMs + 5000)) - e.tMs),
        );
      case 'media.show':
        els[id!] = ElementTableau(
            id: id, genre: 'image', zone: (c['zone'] ?? 'gauche') as String, tApparition: e.tMs,
            url: s.images[c['media']],
            aCote: (c['disposition'] as String?)?.startsWith('a_cote_de:') == true
                ? (c['disposition'] as String).substring(10)
                : null,
            dessin: c['dessin'] as String?,
            dureeDessin: calculerDessin(s.dessins[c['dessin']], ((c['_suivant'] as int?) ?? (e.tMs + 5000)) - e.tMs, 1500));
      case 'recit.planche':
        els[id!] = ElementTableau(
            id: id, genre: 'image', zone: 'recit', tApparition: e.tMs,
            url: s.images[c['media']],
            dessin: c['dessin'] as String?,
            dureeDessin: calculerDessin(s.dessins[c['dessin']], ((c['_suivant'] as int?) ?? (e.tMs + 8000)) - e.tMs, 1500));
      case 'recit.fin':
        for (final x in els.values.where((y) => y.zone == 'recit' && y.tEfface == null)) {
          x.tEfface = e.tMs;
        }
      case 'board.draw':
        els[id!] = ElementTableau(
            id: id, genre: 'fleche', zone: (c['zone'] ?? 'bas') as String, tApparition: e.tMs,
            groupe: _groupe(c, (c['zone'] ?? 'bas') as String),
            couleur: (c['couleur'] ?? 'noir') as String)
          ..direction = (c['direction'] ?? 'droite') as String;
      case 'board.figure':
        els[id!] = ElementTableau(
            id: id, genre: 'figure', zone: (c['zone'] ?? 'centre') as String, tApparition: e.tMs,
            figure: c['figure'] as Map?,
            dureeFigure: math.max(1500, math.min(5000, ((c['_suivant'] as int?) ?? (e.tMs + 5000)) - e.tMs - 150)));
      case 'board.underline':
        for (final x in _cibles(c['cible'])) {
          els[x]?.tSouligne ??= e.tMs;
          if (c['double'] == true) els[x]?.doubleSouligne = true;
          if (c['couleur'] != null) els[x]?.marque = c['couleur'] as String;
        }
      case 'board.circle':
        for (final x in _cibles(c['cible'])) {
          els[x]?.tCercle ??= e.tMs;
          if (c['couleur'] != null) els[x]?.marque = c['couleur'] as String;
        }
      case 'board.highlight':
        for (final x in _cibles(c['cible'])) {
          els[x]?.tSurligne = e.tMs;
        }
      case 'board.strike':
        for (final x in _cibles(c['cible'])) {
          els[x]?.tBarre ??= e.tMs;
        }
      case 'board.erase':
        final cible = c['cible'];
        if (cible == 'brouillon' || cible == 'tout') {
          // la brosse passe sur chaque élément, l'un après l'autre
          var k = 0;
          for (final x in els.values.where((y) =>
              y.tEfface == null && (cible == 'tout' ? zoneDe(y) == 'principal' : zoneDe(y) == 'brouillon'))) {
            x.tEfface = e.tMs + 120 * k++;
          }
        } else {
          for (final x in _cibles(cible)) {
            els[x]?.tEfface ??= e.tMs;
          }
        }
    }
  }
  return els;
}

const couleurParDefaut = {
  'titre': 'bleu_fonce', 'notion': 'rouge', 'explication': 'bleu', 'repere': 'noir',
  'conclusion': 'vert', 'question': 'violet', 'note': 'gris', 'brouillon': 'gris',
};
const _encres = {
  'bleu_fonce': Color(0xFF0D3B66), 'rouge': Color(0xFFD1495B), 'bleu': Color(0xFF1B6CA8),
  'noir': Color(0xFF222222), 'vert': Color(0xFF2E7D32), 'violet': Color(0xFF6A1B9A), 'gris': Color(0xFF555555),
};
Color encre(String c) => _encres[c] ?? const Color(0xFF222222);

/// Le feutre dans la main a la couleur de l'encre.
String stylo(String c) {
  if (c == 'bleu') return _mainStylo;
  if (c == 'gris' || !_encres.containsKey(c)) return 'assets/live_teacher/stylo_noir.webp';
  return 'assets/live_teacher/stylo_$c.webp';
}

TextStyle styleTableau(String s, [String? couleur]) {
  const f = GoogleFonts.patrickHand;
  final c = encre(couleur ?? couleurParDefaut[s] ?? 'noir');
  switch (s) {
    case 'titre':
      return f(fontSize: 30, color: c, fontWeight: FontWeight.bold);
    case 'notion':
      return f(fontSize: 27, color: c, fontWeight: FontWeight.bold);
    case 'explication':
      return f(fontSize: 24, color: c);
    case 'repere':
      return f(fontSize: 23, color: c, fontWeight: FontWeight.bold);
    case 'conclusion':
      return f(fontSize: 24, color: c, fontWeight: FontWeight.bold);
    case 'question':
      return f(fontSize: 22, color: c, fontWeight: FontWeight.bold);
    case 'brouillon':
      return f(fontSize: 23, color: c);
    default:
      return f(fontSize: 22, color: c, fontStyle: FontStyle.italic);
  }
}

// Les mains du professeur (Faso Dan Fani). Pointe du feutre et patin de la brosse mesurés au pixel.
const _mainStylo = 'assets/live_teacher/main_stylo.webp';
const _mainBrosse = 'assets/live_teacher/main_brosse.webp';
const _largeurStylo = 210.0;
const _pointeStylo = Offset(1, 41.5);
const _largeurBrosse = 230.0;
const _patinBrosse = Offset(175, 34.5);
const _hauteurImage = 170.0;
const _bandes = 5;
const _marge = 10.0; // place pour les lettres qui dépassent (évite les lettres coupées)
const _approche = 400; // la main arrive 0,4 s avant le mot
const _depart = 300; // puis repart
const _horsTableau = Offset(160, 240);

const dureeImage = 1600;
const dureeFleche = dureeFlecheGeste;
const dureeSouligne = 500;
const dureeCercle = dureeCercleGeste;
const dureeEfface = 700;
const dureeBarre = dureeBarreGeste;
const _retrait = 30.0;
const _bord = 4.0;
const _pad = 8.0;
const _dureeZoom = 600;

/// Mesure du texte : position de chaque lettre, pour que la pointe avance au rythme des lettres.
class _Mesure {
  _Mesure(String texte, TextStyle style)
      : tp = TextPainter(
          text: TextSpan(text: texte, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
        )..layout() {
    bornes = [for (var i = 0; i <= texte.length; i++) tp.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dx];
  }
  final TextPainter tp;
  late final List<double> bornes;
  double get largeur => tp.width;
  double get hauteur => tp.height;
  Size get boite => Size(tp.width + _marge + 16, tp.height + 8);

  /// Pointe du feutre : avance selon la largeur des lettres et monte/descend dans chaque lettre.
  Offset pointe(double p) {
    final n = bornes.length - 1;
    if (n <= 0 || largeur <= 0) return const Offset(8, 4);
    final x = p.clamp(0.0, 1.0) * largeur;
    var k = 0;
    while (k < n - 1 && bornes[k + 1] <= x) {
      k++;
    }
    final w = bornes[k + 1] - bornes[k];
    final f = w <= 0 ? 0.0 : ((x - bornes[k]) / w).clamp(0.0, 1.0);
    final y = hauteur * (0.3 + 0.4 * (0.5 - 0.5 * math.cos(2 * math.pi * f)));
    return Offset(8 + x, 4 + y);
  }
}

class _Main {
  _Main(this.id, this.point, this.brosse, this.encre);
  final String id;
  final Offset point;
  final bool brosse;
  final String encre;
}

class _Geste {
  _Geste(this.id, this.t0, this.duree, this.brosse, this.couleur, this.point);
  final String id;
  final int t0;
  final int duree;
  final bool brosse;
  final String couleur;
  final Offset Function(double p) point;
  int get t1 => t0 + duree;
}

Offset _pointeImage(double p, Size s) {
  final pos = p * _bandes;
  final k = pos.floor().clamp(0, _bandes - 1);
  final f = pos - k;
  final h = s.height / _bandes;
  final x = k.isEven ? s.width * f : s.width * (1 - f);
  return Offset(x, h * (k + 0.5));
}

/// Le tableau. `elements` contient aussi les gestes des 0,4 s à venir (invisibles),
/// pour que la main puisse arriver avant le mot.
class LiveBoard extends StatefulWidget {
  const LiveBoard({super.key, required this.elements, required this.t, this.plan, this.dessins = const {}, this.nbImages = 0});
  final int nbImages;
  final Map<String, ElementTableau> elements;

  /// Tous les éléments de la leçon (pour réserver les places et numéroter). Absent : tableau libre.
  final Map<String, ElementTableau>? plan;
  final Map<String, Dessin> dessins;
  final int t;

  @override
  State<LiveBoard> createState() => _LiveBoardState();
}

class _LiveBoardState extends State<LiveBoard> {
  final _liens = <String, LayerLink>{};
  final _cacheMesures = <String, _Mesure>{};
  final _tailles = <String, Size>{};
  List<Rangee> _rangees = const [];
  Map<String, int> _auto = const {};
  Object? _cle;
  bool _numerote = false;
  List<List<int>> _sessions = const []; // moments où le brouillon est utilisé
  LayerLink _lien(String id) => _liens.putIfAbsent(id, LayerLink.new);

  _Mesure _mesure(ElementTableau e) => _cacheMesures.putIfAbsent(
      '${e.id}|${e.texte}|${e.style}|${e.couleur}', () => _Mesure(e.texte ?? '', styleTableau(e.style, e.couleur)));

  Size _naturelle(ElementTableau e, Map<String, _Mesure> m) =>
      e.genre == 'texte' ? m[e.id]!.boite : (e.genre == 'fleche' ? tailleFleche(e.direction) : const Size(40, 40));

  double _hauteurRangee(Rangee r, Map<String, ElementTableau> src, Map<String, _Mesure> m, double w) {
    final els = [for (final id in r.ids) if (src[id] != null) src[id]!];
    if (els.isEmpty) return 0;
    if (r.genre == 'images') {
      final n = els.length;
      final lw = (w - 8 * (n - 1)) / n;
      final h = math.min(_hauteurImage, lw * 0.95);
      for (final e in els) {
        _tailles[e.id] = Size(lw, h);
      }
      return h;
    }
    if (r.genre == 'ligne') {
      var lw = 0.0;
      var hh = 0.0;
      for (var i = 0; i < els.length; i++) {
        final s = _naturelle(els[i], m);
        lw += s.width + (i > 0 ? 6 : 0);
        hh = math.max(hh, s.height);
      }
      r.largeurNaturelle = lw;
      r.hauteurNaturelle = hh;
      r.empile = els.length > 1 && lw > w / 0.85;
      if (r.empile) {
        var total = 0.0;
        for (final e in els) {
          final s = _naturelle(e, m);
          total += s.height * math.min(1.0, w / s.width) + 4;
        }
        return total;
      }
      return hh * math.min(1.0, w / lw);
    }
    final e = els.first;
    if (e.genre == 'figure') {
      final s = Size(w, math.min(200.0, w * 0.62));
      _tailles[e.id] = s;
      return s.height;
    }
    final s = _naturelle(e, m);
    return s.height * math.min(1.0, w / s.width);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final t = widget.t;
      final els = widget.elements;
      final plan = widget.plan;
      final source = plan ?? els;
      final mesures = <String, _Mesure>{
        for (final e in source.values)
          if (e.genre == 'texte') e.id: _mesure(e),
        for (final e in els.values)
          if (e.genre == 'texte') e.id: _mesure(e),
      };
      final largeur = c.maxWidth - 2 * (_pad + _bord);
      final aBrouillon = source.values.any((e) => zoneDe(e) == 'brouillon');
      // Le cours occupe toute la largeur. Le brouillon est à droite, hors champ :
      // le tableau se dézoome pour le montrer, puis se rezoome quand il est effacé.
      final lPrincipal = largeur;
      final lBrouillon = aBrouillon ? largeur * 0.5 : 0.0;
      final lVirtuelle = aBrouillon ? largeur + 17 + lBrouillon : largeur;
      final zMin = largeur / lVirtuelle;
      final titres = source.values.where((e) => zoneDe(e) == 'titre').toList();
      var hTitre = 0.0;
      for (final e in titres) {
        final b = mesures[e.id]!.boite;
        hTitre = math.max(hTitre, b.height * math.min(1.0, largeur / b.width));
      }
      final hEntete = titres.isEmpty ? 0.0 : hTitre + 12;
      final hDispo = c.maxHeight - 2 * (_pad + _bord) - hEntete;
      final cle = Object.hash(plan == null ? 0 : identityHashCode(plan), c.maxWidth, c.maxHeight);
      if (plan == null || cle != _cle) {
        _tailles.clear();
        final rangees = construireRangees(source.values, numeroter: plan != null);
        _numerote = rangees.any((r) => r.numero > 0);
        for (final r in rangees) {
          final decal = _numerote && r.zone == 'principal' && (r.numero > 0 || r.retrait) ? _retrait : 0.0;
          r.hauteur = _hauteurRangee(r, source, mesures, (r.zone == 'brouillon' ? lBrouillon : lPrincipal) - decal);
        }
        _auto = paginer(rangees, source, (z) => z == 'brouillon' ? hDispo / zMin - 20 : hDispo);
        _sessions = [];
        for (final r in rangees.where((x) => x.zone == 'brouillon')) {
          final fin = r.tFin ?? (1 << 40);
          if (_sessions.isNotEmpty && r.tDebut <= _sessions.last[1] + 1500) {
            _sessions.last[1] = math.max(_sessions.last[1], fin);
          } else {
            _sessions.add([r.tDebut, fin]);
          }
        }
        _rangees = rangees;
        _cle = cle;
      }
      for (final e in els.values) {
        final a = _auto[e.id];
        if (a != null && e.tEfface == null) e.tEfface = a;
      }
      // Scènes racontées : planches dessinées par-dessus le tableau, qui revient intact à la fin.
      final planches = [for (final e in els.values) if (e.zone == 'recit') e]
        ..sort((a, b) => a.tApparition.compareTo(b.tApparition));
      final lRecit = c.maxWidth - 2 * _bord;
      final hRecit = c.maxHeight - 2 * _bord;
      final cote = math.max(80.0, math.min(lRecit - 24, hRecit * 0.74));
      for (final e in planches) {
        _tailles[e.id] = Size(cote - 12, cote - 12);
      }
      final main = _mainActive(t, mesures);
      var ouvert = 0.0;
      for (final se in _sessions) {
        final sortie = ((t - (se[0] - 1100)) / _dureeZoom).clamp(0.0, 1.0).toDouble();
        final retour = ((t - (se[1] + 200)) / _dureeZoom).clamp(0.0, 1.0).toDouble();
        ouvert = math.max(ouvert, sortie * (1 - retour));
      }
      final doux = ouvert * ouvert * (3 - 2 * ouvert);
      final zoom = 1 - (1 - zMin) * doux;

      Widget colonne(String zone, double l) {
        final vis = [
          for (final r in _rangees)
            if (r.zone == zone && r.ids.any(els.containsKey) && (r.tFin == null || t < r.tFin!)) r,
        ];
        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < vis.length; i++) ...[
              if (i > 0) SizedBox(height: vis[i].numero > 0 ? ecartNotion : ecartRangee),
              _rangee(vis[i], mesures, t, l),
            ],
          ]),
        );
      }

      return Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.all(_pad),
          decoration: BoxDecoration(
            color: const Color(0xFFFBFBF8),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFC9CFCB), width: _bord),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (titres.isNotEmpty) ...[
              SizedBox(
                height: hTitre,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final e in titres)
                        if (els[e.id] != null) _vue(els[e.id]!, mesures, t),
                    ]),
                  ),
                ),
              ),
              Container(height: 2, margin: const EdgeInsets.only(top: 4, bottom: 6), color: const Color(0xFFE3E6E2)),
            ],
            Expanded(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: lVirtuelle,
                  maxWidth: lVirtuelle,
                  minHeight: hDispo / zMin,
                  maxHeight: hDispo / zMin,
                  child: Transform.scale(
                    scale: zoom,
                    alignment: Alignment.topLeft,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: lPrincipal, child: colonne('principal', lPrincipal)),
                if (aBrouillon) ...[
                  const SizedBox(width: 7),
                  const SizedBox(width: 2, child: CustomPaint(painter: _Pointilles())),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: lBrouillon,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(
                        height: 20,
                        child: Text('Brouillon', style: TextStyle(fontSize: 12, color: Color(0xFF8A938F))),
                      ),
                      Expanded(child: colonne('brouillon', lBrouillon)),
                    ]),
                  ),
                ],
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
        if (planches.isNotEmpty) Positioned.fill(child: _recit(planches, t, lRecit, hRecit, cote)),
        if (main != null)
          Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _lien(main.id),
              showWhenUnlinked: false,
              offset: main.point - (main.brosse ? _patinBrosse : _pointeStylo),
              child: IgnorePointer(
                child: Image.asset(
                  main.brosse ? _mainBrosse : stylo(main.encre),
                  width: main.brosse ? _largeurBrosse : _largeurStylo,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _rangee(Rangee r, Map<String, _Mesure> m, int t, double l) {
    final els = widget.elements;
    final decal = _numerote && r.zone == 'principal' && (r.numero > 0 || r.retrait) ? _retrait : 0.0;
    final w = l - decal;
    final h = r.hauteur;
    Widget contenu;
    if (r.genre == 'images') {
      final n = r.ids.length;
      final lw = (w - 8 * (n - 1)) / n;
      contenu = Row(children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          SizedBox(width: lw, height: h, child: els[r.ids[i]] == null ? null : _image(els[r.ids[i]]!, t, Size(lw, h))),
        ],
      ]);
    } else if (r.genre == 'ligne' && r.empile) {
      final presents = [for (final id in r.ids) if (els[id] != null) els[id]!];
      contenu = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final e in presents)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SizedBox(
              width: w,
              height: _naturelle(e, m).height * math.min(1.0, w / _naturelle(e, m).width),
              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _vue(e, m, t)),
            ),
          ),
      ]);
    } else if (r.genre == 'ligne') {
      final presents = [for (final id in r.ids) if (els[id] != null) els[id]!];
      contenu = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: r.largeurNaturelle,
          height: r.hauteurNaturelle,
          child: Row(children: [
            for (var i = 0; i < presents.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _vue(presents[i], m, t),
            ],
          ]),
        ),
      );
    } else {
      final e = els[r.ids.first];
      if (e == null) {
        contenu = const SizedBox.shrink();
      } else if (e.genre == 'figure') {
        contenu = _figure(e, t, Size(w, h));
      } else {
        contenu = FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _vue(e, m, t));
      }
    }
    Widget ligne = SizedBox(width: w, height: h, child: contenu);
    if (decal > 0) {
      final notion = r.numero > 0 ? els[r.ids.first] : null;
      ligne = Row(children: [
        SizedBox(
          width: decal,
          child: notion == null ? null : Align(alignment: Alignment.centerLeft, child: _pastille(r.numero, notion, t)),
        ),
        ligne,
      ]);
    }
    return ligne;
  }

  /// Le récit : la planche en cours au centre ; les précédentes glissent en petit, inclinées, comme des feuilles posées.
  Widget _recit(List<ElementTableau> planches, int t, double l, double h, double cote) {
    final debut = planches.first.tApparition;
    var fin = 1 << 40;
    for (final e in planches) {
      if (e.tEfface != null) fin = math.min(fin, e.tEfface!);
    }
    final o = prog(t, debut - 700, 500) * (1 - prog(t, fin, 600));
    if (o <= 0) return const SizedBox.shrink();
    final petit = cote * 0.34;
    const inclinaisons = [-0.09, 0.07, -0.05];
    final centre = Rect.fromLTWH((l - cote) / 2, (h - cote) / 2 + petit * 0.35, cote, cote);
    Rect place(int k) => Rect.fromLTWH(10 + (k - 1) * petit * 0.62, 10.0 + ((k - 1) % 2) * 6, petit, petit);
    double angle(int k) => k == 0 ? 0.0 : inclinaisons[(k - 1) % 3];
    final cartes = <Widget>[];
    for (var j = 0; j < planches.length; j++) {
      final e = planches[j];
      if (t < e.tApparition - 700) continue;
      var rang = 0.0;
      for (var m = j + 1; m < planches.length; m++) {
        rang += adoucir(prog(t, planches[m].tApparition - 700, 600));
      }
      final k = rang.floor();
      final f = rang - k;
      final r = Rect.lerp(k == 0 ? centre : place(k), place(k + 1), f)!;
      final a = angle(k) + (angle(k + 1) - angle(k)) * f;
      final visible = prog(t, e.tApparition - 700, 400) * (1 - (rang - 3).clamp(0.0, 1.0).toDouble());
      if (visible <= 0) continue;
      cartes.add(Positioned(
        left: r.left,
        top: r.top,
        width: r.width,
        height: r.height,
        child: Opacity(
          opacity: visible,
          child: Transform.rotate(
            angle: a,
            child: FittedBox(
              child: Container(
                width: cote,
                height: cote,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0xFF2B2B2B), width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 4))],
                ),
                child: _image(e, t, Size(cote - 12, cote - 12)),
              ),
            ),
          ),
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.all(_bord),
      child: Opacity(
        opacity: o,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(color: const Color(0xFFF1F2EE), child: Stack(children: cartes)),
        ),
      ),
    );
  }

  Widget _pastille(int n, ElementTableau e, int t) {
    final o = prog(t, e.tApparition, 300) * (1 - prog(t, e.tEfface, dureeEfface));
    return Opacity(
      opacity: o,
      child: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFB9C2BD), width: 1.5)),
        child: Text('$n', style: const TextStyle(fontSize: 12, color: Color(0xFF5F6B66), fontWeight: FontWeight.w600)),
      ),
    );
  }

  List<_Geste> _gestes(Map<String, _Mesure> m) {
    final g = <_Geste>[];
    for (final e in widget.elements.values) {
      if (e.tEfface != null && e.zone != 'recit') {
        final b = e.genre == 'texte'
            ? m[e.id]!.boite
            : (e.genre == 'fleche' ? tailleFleche(e.direction) : (_tailles[e.id] ?? const Size(120, 120)));
        g.add(_Geste(e.id, e.tEfface!, dureeEfface, true, 'noir',
            (p) => Offset(b.width * (0.5 + 0.45 * math.sin(p * math.pi * 5)), b.height * p)));
      }
      if (e.genre == 'texte') {
        final me = m[e.id]!;
        final b = me.boite;
        if (e.animer) g.add(_Geste(e.id, e.tApparition, e.dureeEcriture, false, e.couleur, me.pointe));
        final gr = graine(e.id);
        if (e.tSouligne != null) {
          g.add(_Geste(e.id, e.tSouligne!, dureeSouligneDe(e), false, e.marque,
              traceSouligne(b, e.doubleSouligne, gr).point));
        }
        if (e.tBarre != null) {
          g.add(_Geste(e.id, e.tBarre!, dureeBarre, false, 'rouge', traceBarre(b, gr).point));
        }
        if (e.tCercle != null) {
          g.add(_Geste(e.id, e.tCercle!, dureeCercle, false, e.marque, traceCercle(b, gr).point));
        }
      } else if (e.genre == 'image') {
        final d = e.dessin == null ? null : widget.dessins[e.dessin];
        if (d != null) {
          final ti = _tailles[e.id] ?? const Size(120, 120);
          g.add(_Geste(e.id, e.tApparition, e.dureeDessin, false, 'noir', (p) => _versBoite(d, d.pointe(p), ti)));
        } else {
          final ti = _tailles[e.id] ?? const Size(120, 120);
          g.add(_Geste(e.id, e.tApparition, dureeImage, false, 'noir', (p) => _pointeImage(p, ti)));
        }
      } else if (e.genre == 'figure' && e.figure != null) {
        final f = construireFigure(e.figure!, _tailles[e.id] ?? const Size(260, 160));
        g.add(_Geste(e.id, e.tApparition, e.dureeFigure, false, 'noir', f.pointe));
      } else if (e.genre == 'fleche') {
        g.add(_Geste(e.id, e.tApparition, dureeFleche, false, e.couleur, traceFleche(e.direction, graine(e.id)).point));
      }
    }
    return g;
  }

  /// La main : arrive 0,4 s avant le geste avec le bon outil, suit le geste, puis repart.
  _Main? _mainActive(int t, Map<String, _Mesure> m) {
    _Main? meilleur;
    var priorite = -1;
    var debut = -1;
    for (final g in _gestes(m)) {
      int p;
      Offset point;
      if (t >= g.t0 && t <= g.t1) {
        p = 3;
        point = g.point(((t - g.t0) / g.duree).clamp(0.0, 1.0));
      } else if (t >= g.t0 - _approche && t < g.t0) {
        p = 2;
        final q = (t - (g.t0 - _approche)) / _approche;
        final doux = 1 - (1 - q) * (1 - q);
        point = g.point(0) + _horsTableau * (1 - doux);
      } else if (t > g.t1 && t <= g.t1 + _depart) {
        p = 1;
        final q = (t - g.t1) / _depart;
        point = g.point(1) + _horsTableau * (q * q);
      } else {
        continue;
      }
      if (p > priorite || (p == priorite && g.t0 > debut)) {
        priorite = p;
        debut = g.t0;
        meilleur = _Main(g.id, point, g.brosse, g.couleur);
      }
    }
    return meilleur;
  }

  Widget _figure(ElementTableau e, int t, Size s) {
    final visible = 1 - prog(t, e.tEfface, dureeEfface);
    if (visible <= 0 || e.figure == null) return const SizedBox.shrink();
    final f = construireFigure(e.figure!, s);
    return Opacity(
      opacity: visible,
      child: CompositedTransformTarget(
        link: _lien(e.id),
        child: SizedBox(
          width: s.width,
          height: s.height,
          child: CustomPaint(painter: _PeintreFigure(f, prog(t, e.tApparition, e.dureeFigure))),
        ),
      ),
    );
  }

  Widget _image(ElementTableau e, int t, Size s) {
    final visible = 1 - prog(t, e.tEfface, dureeEfface);
    final d = e.dessin == null ? null : widget.dessins[e.dessin];
    final photoWidget = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: e.url == null
          ? Container(color: const Color(0xFFEEEEEE))
          : _imageMedia(e.url!,
              errorBuilder: (_, __, ___) => Container(color: const Color(0xFFEEEEEE))),
    );
    Widget contenu;
    if (d != null) {
      final p = prog(t, e.tApparition, e.dureeDessin);
      final photo = prog(t, e.tApparition + e.dureeDessin + 400, 900);
      contenu = Stack(fit: StackFit.expand, children: [
        if (photo < 1) Opacity(opacity: 1 - photo, child: CustomPaint(painter: _Croquis(d, p))),
        if (photo > 0) Opacity(opacity: photo, child: photoWidget),
      ]);
    } else {
      contenu = ClipPath(clipper: _ClipBandes(prog(t, e.tApparition, dureeImage)), child: photoWidget);
    }
    return CompositedTransformTarget(
      link: _lien(e.id),
      child: SizedBox(width: s.width, height: s.height, child: Opacity(opacity: visible, child: contenu)),
    );
  }

  Widget _vue(ElementTableau e, Map<String, _Mesure> m, int t) {
    final visible = 1 - prog(t, e.tEfface, dureeEfface);
    if (visible <= 0) return const SizedBox.shrink();
    Widget boite;
    if (e.genre == 'fleche') {
      boite = CustomPaint(
          size: tailleFleche(e.direction),
          painter: _Fleche(prog(t, e.tApparition, dureeFleche), encre(e.couleur), e.direction, graine(e.id)));
    } else {
      final me = m[e.id]!;
      final p = e.animer ? prog(t, e.tApparition, e.dureeEcriture) : 1.0;
      final opacite = e.animer ? 1.0 : prog(t, e.tApparition, 300);
      final revele = p <= 0 ? 0.0 : (p >= 1 ? me.largeur + _marge + 12 : me.pointe(p).dx - 8 + 2);
      final texte = SizedBox(
        width: me.largeur + _marge,
        height: me.hauteur,
        child: ClipRect(
          clipper: _ClipGauche(revele),
          child: Text(e.texte ?? '', style: styleTableau(e.style, e.couleur), maxLines: 1, softWrap: false,
              overflow: TextOverflow.visible, textScaler: TextScaler.noScaling),
        ),
      );
      boite = Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFFEB3B).withValues(alpha: 0.55 * prog(t, e.tSurligne, 400)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: CustomPaint(
          foregroundPainter: _Marques(prog(t, e.tSouligne, dureeSouligneDe(e)), prog(t, e.tCercle, dureeCercle),
              encre(e.marque), prog(t, e.tBarre, dureeBarre), e.doubleSouligne, graine(e.id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Opacity(opacity: opacite * (1 - 0.45 * prog(t, e.tBarre, dureeBarre)), child: texte),
          ),
        ),
      );
    }
    return Opacity(opacity: visible, child: CompositedTransformTarget(link: _lien(e.id), child: boite));
  }
}

class _ClipGauche extends CustomClipper<Rect> {
  _ClipGauche(this.largeur);
  final double largeur;

  @override
  Rect getClip(Size size) {
    if (largeur <= 0) return Rect.zero;
    return Rect.fromLTWH(-6, -12, largeur.clamp(0.0, size.width + 12).toDouble() + 6, size.height + 24);
  }

  @override
  bool shouldReclip(_ClipGauche old) => old.largeur != largeur;
}

class _ClipBandes extends CustomClipper<Path> {
  _ClipBandes(this.p);
  final double p;

  @override
  Path getClip(Size s) {
    final path = Path();
    final h = s.height / _bandes;
    final pos = p * _bandes;
    final k = pos.floor();
    for (var i = 0; i < _bandes; i++) {
      if (i < k) {
        path.addRect(Rect.fromLTWH(0, i * h, s.width, h + 0.5));
      } else if (i == k) {
        final w = s.width * (pos - k);
        path.addRect(i.isEven ? Rect.fromLTWH(0, i * h, w, h + 0.5) : Rect.fromLTWH(s.width - w, i * h, w, h + 0.5));
      }
    }
    return path;
  }

  @override
  bool shouldReclip(_ClipBandes old) => old.p != p;
}

class _Marques extends CustomPainter {
  _Marques(this.souligne, this.cercle, this.couleur, [this.barre = 0, this.deux = false, this.germe = 0]);
  final double souligne;
  final double cercle;
  final Color couleur;
  final double barre;
  final bool deux;
  final int germe;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = couleur
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (souligne > 0) traceSouligne(size, deux, germe).dessiner(canvas, p, souligne);
    if (barre > 0) {
      final r = Paint()
        ..color = encre('rouge')
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      traceBarre(size, germe).dessiner(canvas, r, barre);
    }
    if (cercle > 0) traceCercle(size, germe).dessiner(canvas, p, cercle);
  }

  @override
  bool shouldRepaint(_Marques old) =>
      old.souligne != souligne || old.cercle != cercle || old.couleur != couleur || old.barre != barre || old.deux != deux;
}

/// Trait vertical en pointillé entre le tableau principal et le brouillon.
class _Pointilles extends CustomPainter {
  const _Pointilles();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFB9C2BD)
      ..strokeWidth = 2;
    for (var y = 0.0; y < size.height; y += 10) {
      canvas.drawLine(Offset(1, y), Offset(1, math.min(y + 5, size.height)), p);
    }
  }

  @override
  bool shouldRepaint(_Pointilles old) => false;
}

class _Fleche extends CustomPainter {
  _Fleche(this.p, this.couleur, [this.direction = 'droite', this.germe = 0]);
  final double p;
  final Color couleur;
  final String direction;
  final int germe;

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0) return;
    final paint = Paint()
      ..color = couleur
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    traceFleche(direction, germe).dessiner(canvas, paint, p);
  }

  @override
  bool shouldRepaint(_Fleche old) => old.p != p || old.couleur != couleur || old.direction != direction;
}

class _Croquis extends CustomPainter {
  _Croquis(this.d, this.p);
  final Dessin d;
  final double p;

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0) return;
    final k = math.min(size.width / d.largeur, size.height / d.hauteur);
    canvas.translate((size.width - d.largeur * k) / 2, (size.height - d.hauteur * k) / 2);
    canvas.scale(k);
    final paint = Paint()
      ..color = const Color(0xFF222222)
      ..strokeWidth = 2.4 / k
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final t in d.partiel(p)) {
      if (t.length < 2) continue;
      final path = Path()..moveTo(t.first.dx, t.first.dy);
      for (final q in t.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_Croquis old) => old.p != p || old.d != d;
}

// ---------------- Figures symboliques (réutilisables pour tous les cours) ----------------

const _noirF = Color(0xFF222222);
const _rougeF = Color(0xFFD1495B);
const _vertF = Color(0xFF2E7D32);

class _Trait {
  _Trait(this.points, this.couleur);
  final List<Offset> points;
  final Color couleur;
}

class _Etiquette {
  _Etiquette(this.texte, this.centre, this.seuil, this.couleur, [this.taille = 18]);
  final String texte;
  final Offset centre;
  final double seuil;
  final Color couleur;
  final double taille;
  double? largeurMax; // étiquette de frise : passe à la ligne au lieu de déborder
}

/// Une figure = des traits ordonnés (que la main parcourt) + des étiquettes qui apparaissent au bon moment.
class FigureTracee {
  FigureTracee(this.traits, this.etiquettes) {
    longueurs = [for (final t in traits) _longueur(t.points)];
    total = longueurs.fold(0.0, (a, b) => a + b);
  }
  final List<_Trait> traits;
  final List<_Etiquette> etiquettes;
  late final List<double> longueurs;
  late final double total;

  static double _longueur(List<Offset> p) {
    var s = 0.0;
    for (var i = 1; i < p.length; i++) {
      s += (p[i] - p[i - 1]).distance;
    }
    return s;
  }

  List<List<Offset>> partiel(double p) {
    var reste = p.clamp(0.0, 1.0) * total;
    final out = <List<Offset>>[];
    for (var i = 0; i < traits.length; i++) {
      final t = traits[i].points;
      if (reste >= longueurs[i]) {
        out.add(t);
        reste -= longueurs[i];
        continue;
      }
      final partie = <Offset>[t.first];
      for (var j = 1; j < t.length && reste > 0; j++) {
        final seg = (t[j] - t[j - 1]).distance;
        if (reste >= seg) {
          partie.add(t[j]);
          reste -= seg;
        } else {
          partie.add(Offset.lerp(t[j - 1], t[j], reste / seg)!);
          reste = 0;
        }
      }
      out.add(partie);
      break;
    }
    return out;
  }

  Offset pointe(double p) {
    final parts = partiel(p);
    if (parts.isEmpty) return traits.isEmpty ? Offset.zero : traits.first.points.first;
    return parts.last.last;
  }
}

List<Offset> _cercle(Offset c, double r, [int n = 24]) => [
      for (var i = 0; i <= n; i++)
        c + Offset(math.cos(-math.pi / 2 + 2 * math.pi * i / n) * r, math.sin(-math.pi / 2 + 2 * math.pi * i / n) * r)
    ];

List<Offset> _rectArrondi(Rect b, double k) {
  final pts = <Offset>[];
  void arc(Offset c, double a0) {
    for (var i = 0; i <= 8; i++) {
      final a = a0 + math.pi / 2 * i / 8;
      pts.add(c + Offset(math.cos(a) * k, math.sin(a) * k));
    }
  }
  arc(Offset(b.right - k, b.top + k), -math.pi / 2);
  arc(Offset(b.right - k, b.bottom - k), 0);
  arc(Offset(b.left + k, b.bottom - k), math.pi / 2);
  arc(Offset(b.left + k, b.top + k), math.pi);
  pts.add(pts.first);
  return pts;
}

/// Une petite poule caricaturée : corps, tête, bec, œil, deux pattes.
void _poule(List<_Trait> t, Offset c, double r, Color col) {
  t.add(_Trait(_cercle(c, r), col));
  final tete = c + Offset(r * 0.8, -r * 0.8);
  t.add(_Trait(_cercle(tete, r * 0.42, 16), col));
  t.add(_Trait([tete + Offset(r * 0.38, -r * 0.12), tete + Offset(r * 0.72, r * 0.04), tete + Offset(r * 0.38, r * 0.18)], col));
  t.add(_Trait(_cercle(tete + Offset(r * 0.1, -r * 0.08), math.max(1.2, r * 0.06), 8), col));
  t.add(_Trait([c + Offset(-r * 0.3, r * 0.95), c + Offset(-r * 0.35, r * 1.4)], col));
  t.add(_Trait([c + Offset(r * 0.3, r * 0.95), c + Offset(r * 0.35, r * 1.4)], col));
}

FigureTracee construireFigure(Map spec, Size s) {
  final w = s.width;
  final h = s.height;
  final traits = <_Trait>[];
  final etiq = <_Etiquette>[];
  switch (spec['type']) {
    case 'groupe':
      final n = ((spec['n'] ?? 10) as num).toInt().clamp(1, 15);
      final cols = math.min(n, 5);
      final rows = (n / cols).ceil();
      final cw = w * 0.8 / cols;
      final ch = h * 0.7 / rows;
      final r = math.min(cw, ch) * 0.26;
      for (var k = 0; k < n; k++) {
        final c = Offset(w * 0.1 + cw * (k % cols + 0.5) - r * 0.25, h * 0.06 + ch * (k ~/ cols + 0.5) - r * 0.25);
        _poule(traits, c, r, _noirF);
      }
      traits.add(_Trait(_rectArrondi(Rect.fromLTWH(w * 0.04, h * 0.01, w * 0.92, h * 0.76), 28), _rougeF));
      if (spec['label'] != null) etiq.add(_Etiquette(spec['label'] as String, Offset(w / 2, h * 0.9), 0.96, _rougeF));
    case 'comparaison':
      final items = List<Map>.from((spec['items'] ?? []) as List);
      final m = math.max(1, items.length);
      for (var i = 0; i < items.length; i++) {
        final taille = ((items[i]['taille'] ?? 1) as num).toDouble().clamp(0.3, 1.0);
        final cx = w * (i + 0.5) / m;
        final r = h * 0.2 * taille;
        _poule(traits, Offset(cx - r * 0.25, h * 0.72 - r * 1.4), r, _noirF);
        etiq.add(_Etiquette(items[i]['label'] as String, Offset(cx, h * 0.88), (i + 1) / m * 0.95, _noirF));
      }
    case 'frise':
      final etapes = List<String>.from((spec['etapes'] ?? []) as List);
      final k = etapes.length;
      final y = h * 0.58;
      double xi(int i) => k <= 1 ? w / 2 : w * (0.17 + 0.66 * i / (k - 1));
      for (var i = 0; i < k; i++) {
        traits.add(_Trait(_cercle(Offset(xi(i), y), 7, 12), _noirF));
        etiq.add(_Etiquette(etapes[i], Offset(xi(i), y - 36), k <= 1 ? 0.5 : (i / (k - 1)) * 0.9 + 0.05,
            i == k - 1 ? _vertF : _noirF, 17)
          ..largeurMax = k <= 1 ? w * 0.9 : w * 0.66 / (k - 1) - 6);
        if (i < k - 1) {
          final a = Offset(xi(i) + 12, y);
          final b = Offset(xi(i + 1) - 12, y);
          traits.add(_Trait([a, b], _noirF));
          traits.add(_Trait([b + const Offset(-10, -8), b, b + const Offset(-10, 8)], _noirF));
        }
      }
    case 'intervalle':
      final y = h * 0.6;
      traits.add(_Trait([Offset(w * 0.06, y), Offset(w * 0.94, y)], _noirF));
      for (final f in [0.25, 0.5, 0.75]) {
        traits.add(_Trait([Offset(w * f, y - 8), Offset(w * f, y + 8)], _noirF));
      }
      traits.add(_Trait([Offset(w * 0.25, y - 14), Offset(w * 0.25, y - 36), Offset(w * 0.75, y - 36), Offset(w * 0.75, y - 14)], _rougeF));
      traits.add(_Trait(_cercle(Offset(w * 0.5, y), 6, 12), _rougeF));
      etiq.add(_Etiquette((spec['min'] ?? '') as String, Offset(w * 0.25, y + 30), 0.3, _noirF));
      etiq.add(_Etiquette((spec['centre'] ?? '') as String, Offset(w * 0.5, y + 30), 0.3, _rougeF));
      etiq.add(_Etiquette((spec['max'] ?? '') as String, Offset(w * 0.75, y + 30), 0.3, _noirF));
      if (spec['label'] != null) etiq.add(_Etiquette(spec['label'] as String, Offset(w * 0.5, y - 58), 0.9, _rougeF));
    case 'symbole':
      final y = h * 0.4;
      for (final dy in [-12.0, 12.0]) {
        traits.add(_Trait([
          for (var i = 0; i <= 30; i++) Offset(w * 0.32 + w * 0.36 * i / 30, y + dy + math.sin(i / 30 * 2 * math.pi) * 10)
        ], _noirF));
      }
      final b = Rect.fromCenter(center: Offset(w / 2, y), width: w * 0.5, height: 90);
      traits.add(_Trait([
        for (var i = 0; i <= 48; i++)
          b.center + Offset(math.cos(2 * math.pi * i / 48 - math.pi / 2) * b.width / 2, math.sin(2 * math.pi * i / 48 - math.pi / 2) * b.height / 2)
      ], _rougeF));
      if (spec['label'] != null) etiq.add(_Etiquette(spec['label'] as String, Offset(w / 2, h * 0.86), 0.9, _rougeF, 22));
  }
  return FigureTracee(traits, etiq);
}

class _PeintreFigure extends CustomPainter {
  _PeintreFigure(this.f, this.p);
  final FigureTracee f;
  final double p;

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0) return;
    final parts = f.partiel(p);
    for (var i = 0; i < parts.length; i++) {
      final pts = parts[i];
      if (pts.length < 2) continue;
      final paint = Paint()
        ..color = f.traits[i].couleur
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final q in pts.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, paint);
    }
    for (final e in f.etiquettes) {
      final o = ((p - e.seuil) / 0.04).clamp(0.0, 1.0).toDouble();
      if (o <= 0) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: e.texte,
          style: GoogleFonts.patrickHand(fontSize: e.taille, color: e.couleur.withValues(alpha: o), fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        textScaler: TextScaler.noScaling,
      )..layout(maxWidth: e.largeurMax ?? size.width);
      tp.paint(
          canvas,
          e.largeurMax == null
              ? e.centre - Offset(tp.width / 2, tp.height / 2)
              : Offset(e.centre.dx - tp.width / 2, e.centre.dy + 14 - tp.height));
    }
  }

  @override
  bool shouldRepaint(_PeintreFigure old) => true;
}
