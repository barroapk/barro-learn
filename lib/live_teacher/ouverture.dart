import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';

/// Ouverture BARRO : le logo officiel se construit calque par calque, avec sa signature sonore.
/// Un toucher passe directement à l'accueil.
class OuvertureBarro extends StatefulWidget {
  const OuvertureBarro({super.key, required this.suite});
  final Widget suite;

  @override
  State<OuvertureBarro> createState() => _OuvertureBarroState();
}

const _embleme = {'ruban', 'tete', 'cerveau', 'ruban_avant', 'chapeau', 'pixels', 'livre'};
const _lettres = ['lettre_B', 'lettre_A', 'lettre_R1', 'lettre_R2', 'lettre_O'];

class _Calque {
  _Calque(this.nom, this.x, this.y, this.l, this.h);
  final String nom;
  final double x, y, l, h;
  Rect get rect => Rect.fromLTWH(x, y, l, h);
}

class _OuvertureBarroState extends State<OuvertureBarro> with SingleTickerProviderStateMixin {
  static const _dureeMs = 4300.0;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _dureeMs.toInt()));
  final _son = AudioPlayer();
  List<_Calque>? _calques;
  bool _parti = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    try {
      final d = jsonDecode(await rootBundle.loadString('assets/logo/calques.json')) as Map;
      final l = [
        for (final c in d['calques'] as List)
          _Calque(c['nom'] as String, (c['x'] as num).toDouble(), (c['y'] as num).toDouble(),
              (c['l'] as num).toDouble(), (c['h'] as num).toDouble()),
      ];
      if (!mounted) return;
      await Future.wait([for (final c in l) precacheImage(AssetImage('assets/logo/${c.nom}.png'), context)]);
      if (!mounted) return;
      setState(() => _calques = l);
      try {
        await _son.setAsset('assets/son/ouverture.wav');
        _son.play();
      } catch (_) {}
      await _c.forward();
      _partir();
    } catch (_) {
      _partir();
    }
  }

  void _partir() {
    if (_parti || !mounted) return;
    _parti = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 650),
      pageBuilder: (_, __, ___) => widget.suite,
      transitionsBuilder: (_, a, __, enfant) => FadeTransition(opacity: a, child: enfant),
    ));
  }

  @override
  void dispose() {
    _c.dispose();
    _son.dispose();
    super.dispose();
  }

  /// Avancement 0→1 d'une étape entre deux instants (ms), avec sa courbe.
  double _p(double t, double a, double b, [Curve courbe = Curves.easeOutCubic]) =>
      courbe.transform(((t - a) / (b - a)).clamp(0.0, 1.0).toDouble());

  @override
  Widget build(BuildContext context) {
    final calques = _calques;
    return Scaffold(
      backgroundColor: Colors.white,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _partir,
        child: SafeArea(
          child: calques == null
              ? const SizedBox.expand()
              : LayoutBuilder(builder: (context, c) {
                  final portrait = c.maxWidth < c.maxHeight * 1.1;
                  return AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) {
                      final t = _c.value * _dureeMs;
                      return Column(children: [
                        const Spacer(flex: 2),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: portrait ? 28 : 48),
                          child: _scene(calques, t, portrait),
                        ),
                        const SizedBox(height: 28),
                        Opacity(
                          opacity: _p(t, 3400, 3900),
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - _p(t, 3400, 3900))),
                            child: Text('Ton professeur t\'attend…',
                                style: GoogleFonts.poppins(
                                    color: const Color(0xFF0E3B2E), fontSize: 16, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        const Spacer(flex: 3),
                      ]);
                    },
                  );
                }),
        ),
      ),
    );
  }

  Widget _scene(List<_Calque> calques, double t, bool portrait) {
    Rect union(Iterable<_Calque> l) => l.map((c) => c.rect).reduce((a, b) => a.expandToInclude(b));
    final emb = union(calques.where((c) => _embleme.contains(c.nom)));
    final txt = union(calques.where((c) => !_embleme.contains(c.nom)));
    late Offset dEmb, dTxt;
    late Size toile;
    if (portrait) {
      // téléphone debout : l'emblème au-dessus, le nom et la devise en dessous
      final l = math.max(emb.width, txt.width) + 40;
      dEmb = Offset((l - emb.width) / 2 - emb.left, 20 - emb.top);
      dTxt = Offset((l - txt.width) / 2 - txt.left, 20 + emb.height + 30 - txt.top);
      toile = Size(l, 20 + emb.height + 30 + txt.height + 20);
    } else {
      final tout = emb.expandToInclude(txt);
      dEmb = dTxt = Offset(20 - tout.left, 20 - tout.top);
      toile = Size(tout.width + 40, tout.height + 40);
    }
    final parNom = {for (final c in calques) c.nom: c};
    final cerveau = parNom['cerveau']!;
    final eclat = Offset(cerveau.x + cerveau.l * 0.69, cerveau.y + cerveau.h * 0.33) + dEmb;
    final centreCerveau = cerveau.rect.center + dEmb;
    final axeRuban = const Offset(360, 440) + dEmb;

    final enfants = <Widget>[];
    for (final c in calques) {
      final d = _embleme.contains(c.nom) ? dEmb : dTxt;
      final pos = Offset(c.x, c.y) + d;
      Widget w = Image.asset('assets/logo/${c.nom}.png',
          width: c.l, height: c.h, fit: BoxFit.fill, filterQuality: FilterQuality.medium, gaplessPlayback: true);
      double op = 1, sx = 1, sy = 1, rot = 0;
      var dep = Offset.zero;
      var ori = Alignment.center;
      final i = _lettres.indexOf(c.nom);
      switch (c.nom) {
        case 'livre': // le livre s'ouvre
          final p = _p(t, 0, 750, Curves.easeOutBack);
          sx = 0.15 + 0.85 * p;
          sy = 0.55 + 0.45 * p;
          ori = Alignment.bottomCenter;
          op = _p(t, 0, 280);
        case 'tete': // le profil monte du livre
          final p = _p(t, 380, 1150);
          dep = Offset(0, 95 * (1 - p));
          op = _p(t, 380, 720);
        case 'cerveau': // le cerveau s'allume
          final p = _p(t, 950, 1650, Curves.elasticOut);
          sx = sy = 0.25 + 0.75 * p;
          op = _p(t, 950, 1150);
        case 'ruban':
        case 'ruban_avant': // le ruban fait le tour de la tête
          final p = _p(t, 1350, 2150, Curves.easeInOutCubic);
          w = ClipPath(clipper: _Secteur(axeRuban - pos, p), child: w);
          op = _p(t, 1350, 1500);
        case 'chapeau': // le chapeau se pose
          final p = _p(t, 1600, 2250, Curves.easeOutBack);
          dep = Offset(0, -170 * (1 - p));
          rot = -0.32 * (1 - p);
          op = _p(t, 1600, 1800);
        case 'pixels': // les pixels s'envolent du cerveau
          final p = _p(t, 2050, 2700);
          dep = (centreCerveau - (c.rect.center + d)) * (1 - p);
          sx = sy = 0.3 + 0.7 * p;
          op = _p(t, 2050, 2300);
        case 'arc_haut':
          w = ClipRect(clipper: _Gauche(_p(t, 2900, 3450, Curves.easeInOutCubic)), child: w);
        case 'trait_bas':
          w = ClipRect(clipper: _Gauche(_p(t, 3150, 3650, Curves.easeInOutCubic)), child: w);
        case 'slogan':
          final p = _p(t, 3050, 3550);
          dep = Offset(0, 22 * (1 - p));
          op = p;
        default:
          if (i >= 0) {
            // B, A, R, R, O tombent une à une avec un petit rebond
            final a = 2250.0 + 115 * i;
            final p = _p(t, a, a + 520, Curves.easeOutBack);
            dep = Offset(0, -80 * (1 - p));
            sx = sy = 1.25 - 0.25 * p;
            op = _p(t, a, a + 180);
          }
      }
      Widget r = w;
      if (sx != 1 || sy != 1) r = Transform(alignment: ori, transform: Matrix4.diagonal3Values(sx, sy, 1), child: r);
      if (rot != 0) r = Transform.rotate(angle: rot, child: r);
      if (dep != Offset.zero) r = Transform.translate(offset: dep, child: r);
      if (op < 1) r = Opacity(opacity: op.clamp(0.0, 1.0).toDouble(), child: r);
      enfants.add(Positioned(left: pos.dx, top: pos.dy, width: c.l, height: c.h, child: r));
    }
    // éclat du cerveau, puis pulsation finale : l'élève et le savoir sont reliés
    final flash = math.sin(math.pi * _p(t, 1500, 2100, Curves.linear));
    final pouls = _p(t, 3600, 4300, Curves.easeOut);
    enfants.add(Positioned(
      left: eclat.dx - 90,
      top: eclat.dy - 90,
      width: 180,
      height: 180,
      child: IgnorePointer(
        child: Opacity(
          opacity: flash.clamp(0.0, 1.0).toDouble(),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [Color(0xFFFFFFFF), Color(0x99FFE27A), Color(0x00FFE27A)]),
            ),
          ),
        ),
      ),
    ));
    if (pouls > 0 && pouls < 1) {
      final r = 60 + 260 * pouls;
      enfants.add(Positioned(
        left: centreCerveau.dx - r,
        top: centreCerveau.dy - r,
        width: 2 * r,
        height: 2 * r,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFF2B544).withValues(alpha: 0.55 * (1 - pouls)), width: 10),
            ),
          ),
        ),
      ));
    }
    // reflet lumineux qui glisse sur BARRO
    final txtPos = txt.shift(dTxt);
    final reflet = _p(t, 3450, 4150, Curves.easeInOut);
    if (reflet > 0 && reflet < 1) {
      enfants.add(Positioned.fromRect(
        rect: txtPos,
        child: IgnorePointer(child: CustomPaint(painter: _Reflet(reflet))),
      ));
    }
    return FittedBox(
      child: SizedBox(width: toile.width, height: toile.height, child: Stack(clipBehavior: Clip.none, children: enfants)),
    );
  }
}

/// Dévoile un calque comme un rayon qui tourne autour d'un axe (le ruban qui fait le tour de la tête).
class _Secteur extends CustomClipper<Path> {
  _Secteur(this.centre, this.p);
  final Offset centre;
  final double p;

  @override
  Path getClip(Size s) {
    if (p >= 1) return Path()..addRect(Offset.zero & s);
    return Path()
      ..moveTo(centre.dx, centre.dy)
      ..arcTo(Rect.fromCircle(center: centre, radius: 3000), 2.5, math.pi * 2 * p, false)
      ..close();
  }

  @override
  bool shouldReclip(_Secteur o) => o.p != p || o.centre != centre;
}

/// Dévoile un calque de gauche à droite (les traits dorés qu'on trace).
class _Gauche extends CustomClipper<Rect> {
  _Gauche(this.p);
  final double p;

  @override
  Rect getClip(Size s) => Rect.fromLTWH(0, 0, s.width * p, s.height);

  @override
  bool shouldReclip(_Gauche o) => o.p != p;
}

/// Bande de lumière oblique qui traverse le nom (invisible sur le fond blanc, brillante sur les lettres).
class _Reflet extends CustomPainter {
  _Reflet(this.p);
  final double p;

  @override
  void paint(Canvas canvas, Size s) {
    final x = -s.width * 0.3 + s.width * 1.6 * p;
    final bande = Path()
      ..moveTo(x, 0)
      ..lineTo(x + 90, 0)
      ..lineTo(x + 20, s.height)
      ..lineTo(x - 70, s.height)
      ..close();
    canvas.drawPath(
      bande,
      Paint()
        ..shader = LinearGradient(colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: 0.55),
          Colors.white.withValues(alpha: 0),
        ]).createShader(Rect.fromLTWH(x - 70, 0, 160, s.height)),
    );
  }

  @override
  bool shouldRepaint(_Reflet o) => o.p != p;
}
