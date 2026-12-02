import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'couleurs.dart';
import 'moteur.dart';

/// Examen final d'un parcours : 15 questions tirées de tous les quiz, 12 bonnes réponses pour l'attestation.
const nbQuestionsExamen = 15;
const seuilExamen = 12;

String cleExamen(String parcours) => 'examen:$parcours';

class _QuestionExamen {
  _QuestionExamen(this.enonce, this.bonne, this.choix, this.pourquoi, this.lecon);
  final String enonce;
  final String bonne;
  final List<String> choix;
  final String pourquoi;
  final Lecon lecon;
}

String dateFrancaise(DateTime d) {
  const mois = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre',
    'novembre', 'décembre'];
  return '${d.day == 1 ? '1er' : d.day} ${mois[d.month - 1]} ${d.year}';
}

class EcranExamen extends StatefulWidget {
  const EcranExamen({super.key, required this.lecons, required this.parcours, required this.titreParcours});
  final List<Lecon> lecons;
  final String parcours;
  final String titreParcours;

  @override
  State<EcranExamen> createState() => _EcranExamenState();
}

class _EcranExamenState extends State<EcranExamen> {
  List<_QuestionExamen>? _questions;
  String? _erreur;
  int _i = 0;
  String? _choisi;
  int _score = 0;
  final List<_QuestionExamen> _ratees = [];
  bool _termine = false;
  final _nom = TextEditingController();

  @override
  void initState() {
    super.initState();
    _preparer();
  }

  /// Au moins une question par leçon quand c'est possible, puis tirage au hasard.
  Future<void> _preparer() async {
    try {
      final hasard = math.Random();
      final parLecon = <List<_QuestionExamen>>[];
      await Future.wait([
        for (final l in widget.lecons.where((l) => l.quiz != null))
          lireSource(l.quiz!).then((d) {
            final qs = <_QuestionExamen>[];
            for (final q in ((d as Map)['quiz']?['questions'] as List? ?? [])) {
              final m = q as Map;
              final enonces = (m['textes_enonces'] as List?) ?? [];
              final bonne = m['bonne'] as String?;
              if (enonces.isEmpty || bonne == null) continue;
              final choix = [bonne, ...((m['fausses'] as List?) ?? []).cast<String>()]..shuffle(hasard);
              qs.add(_QuestionExamen(enonces.first as String, bonne, choix, (m['pourquoi'] ?? '') as String, l));
            }
            qs.shuffle(hasard);
            if (qs.isNotEmpty) parLecon.add(qs);
          }).catchError((_) {}),
      ]);
      parLecon.shuffle(hasard);
      final tirage = <_QuestionExamen>[];
      var tour = 0;
      while (tirage.length < nbQuestionsExamen && parLecon.any((l) => l.length > tour)) {
        for (final l in parLecon) {
          if (tirage.length >= nbQuestionsExamen) break;
          if (l.length > tour) tirage.add(l[tour]);
        }
        tour++;
      }
      tirage.shuffle(hasard);
      final p = await SharedPreferences.getInstance();
      _nom.text = p.getString('eleve:nom') ?? '';
      if (tirage.length < 5) throw 'pas assez de questions';
      setState(() => _questions = tirage);
    } catch (_) {
      setState(() => _erreur = "L'examen n'a pas pu se charger. Vérifie ta connexion et réessaie.");
    }
  }

  void _repondre(String c) {
    if (_choisi != null) return;
    final q = _questions![_i];
    setState(() {
      _choisi = c;
      if (c == q.bonne) {
        _score++;
      } else {
        _ratees.add(q);
      }
    });
  }

  Future<void> _suivant() async {
    if (_i + 1 < _questions!.length) {
      setState(() {
        _i++;
        _choisi = null;
      });
      return;
    }
    final p = await SharedPreferences.getInstance();
    final cle = cleExamen(widget.parcours);
    if (_score > (p.getInt('$cle:meilleur') ?? -1)) await p.setInt('$cle:meilleur', _score);
    setState(() => _termine = true);
  }

  int get _seuil => (seuilExamen * _questions!.length / nbQuestionsExamen).ceil();

  Future<void> _attestation() async {
    final nom = _nom.text.trim();
    if (nom.length < 3) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Écris ton nom complet pour l\'attestation.')));
      return;
    }
    final p = await SharedPreferences.getInstance();
    final date = DateTime.now();
    await p.setString('eleve:nom', nom);
    await p.setString(cleExamen(widget.parcours),
        [nom, date.toIso8601String(), '$_score', '${_questions!.length}'].join('|'));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => EcranAttestation(
          nom: nom, titreParcours: widget.titreParcours, score: _score, total: _questions!.length, date: date),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vertBarro,
      appBar: AppBar(
        backgroundColor: vertBarro,
        foregroundColor: Colors.white,
        title: const Text('Examen final', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: _erreur != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_erreur!, textAlign: TextAlign.center, style: const TextStyle(color: texteDouxBarro)))
                : _questions == null
                    ? const Center(child: CircularProgressIndicator(color: orBarro))
                    : (_termine ? _resultat() : _question()),
          ),
        ),
      ),
    );
  }

  Widget _question() {
    final q = _questions![_i];
    final n = _questions!.length;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
      Row(children: [
        Text('Question ${_i + 1} / $n', style: const TextStyle(color: orBarro, fontWeight: FontWeight.w800)),
        const Spacer(),
        Text('$_score bonne${_score > 1 ? 's' : ''}', style: const TextStyle(color: texteDouxBarro, fontSize: 13)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(value: (_i + 1) / n, minHeight: 5, color: orBarro, backgroundColor: traitBarro),
      ),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q.lecon.titre.toUpperCase(),
              style: const TextStyle(color: vertClairBarro, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
          const SizedBox(height: 10),
          Text(q.enonce,
              style: const TextStyle(color: Color(0xFF1B1B1B), fontSize: 19, fontWeight: FontWeight.w700, height: 1.3)),
        ]),
      ),
      const SizedBox(height: 16),
      for (final c in q.choix) _choix(q, c),
      if (_choisi != null) ...[
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: vertClairBarro, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_choisi == q.bonne ? 'Bonne réponse !' : 'La bonne réponse : ${q.bonne}',
                style: TextStyle(
                    color: _choisi == q.bonne ? const Color(0xFF8FE3A8) : const Color(0xFFFFB4A9),
                    fontWeight: FontWeight.w800)),
            if (q.pourquoi.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(q.pourquoi, style: const TextStyle(color: Colors.white, height: 1.35)),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: boutonOr.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 16))),
          onPressed: _suivant,
          child: Text(_i + 1 < n ? 'Question suivante' : 'Voir mon résultat'),
        ),
      ],
    ]);
  }

  Widget _choix(_QuestionExamen q, String c) {
    final repondu = _choisi != null;
    final bon = c == q.bonne;
    Color fond = vertClairBarro, bord = traitBarro;
    IconData? icone;
    if (repondu && bon) {
      fond = const Color(0xFF1F7A4D);
      bord = const Color(0xFF8FE3A8);
      icone = Icons.check_circle_rounded;
    } else if (repondu && c == _choisi) {
      fond = const Color(0xFF7A2A22);
      bord = const Color(0xFFFFB4A9);
      icone = Icons.cancel_rounded;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: fond,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: repondu ? null : () => _repondre(c),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: bord)),
            child: Row(children: [
              Expanded(child: Text(c, style: const TextStyle(color: Colors.white, fontSize: 15.5, height: 1.3))),
              if (icone != null) Icon(icone, color: bord),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _resultat() {
    final n = _questions!.length;
    final reussi = _score >= _seuil;
    final aRevoir = <String>{for (final q in _ratees) q.lecon.titre}.toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 28), children: [
      Icon(reussi ? Icons.workspace_premium_rounded : Icons.replay_circle_filled_rounded,
          color: orBarro, size: 72),
      const SizedBox(height: 10),
      Text(reussi ? 'Félicitations !' : 'Encore un petit effort !',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text('$_score / $n bonnes réponses', textAlign: TextAlign.center,
          style: const TextStyle(color: orBarro, fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(reussi ? 'Tu as réussi l\'examen. Écris ton nom tel qu\'il doit apparaître sur ton attestation.'
          : 'Il faut $_seuil bonnes réponses pour obtenir l\'attestation. Revois ces leçons, puis recommence.',
          textAlign: TextAlign.center, style: const TextStyle(color: texteDouxBarro, height: 1.4)),
      const SizedBox(height: 20),
      if (reussi) ...[
        TextField(
          controller: _nom,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Colors.white, fontSize: 17),
          decoration: InputDecoration(
            labelText: 'Ton nom et prénom',
            labelStyle: const TextStyle(color: texteDouxBarro),
            filled: true,
            fillColor: vertClairBarro,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: orBarro, width: 2)),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: boutonOr.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 16))),
          onPressed: _attestation,
          icon: const Icon(Icons.workspace_premium_rounded),
          label: const Text('Obtenir mon attestation'),
        ),
      ] else ...[
        for (final t in aRevoir)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              const Icon(Icons.menu_book_rounded, color: orBarro, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(t, style: const TextStyle(color: Colors.white))),
            ]),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: boutonOr.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 16))),
          onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
              builder: (_) => EcranExamen(
                  lecons: widget.lecons, parcours: widget.parcours, titreParcours: widget.titreParcours))),
          icon: const Icon(Icons.replay_rounded),
          label: const Text('Recommencer l\'examen'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(style: boutonClair, onPressed: () => Navigator.pop(context), child: const Text('Revoir les leçons')),
      ],
    ]);
  }
}

/// L'attestation BARRO : une image à garder et à partager.
class EcranAttestation extends StatefulWidget {
  const EcranAttestation(
      {super.key, required this.nom, required this.titreParcours, required this.score, required this.total, required this.date});
  final String nom;
  final String titreParcours;
  final int score;
  final int total;
  final DateTime date;

  @override
  State<EcranAttestation> createState() => _EcranAttestationState();
}

class _EcranAttestationState extends State<EcranAttestation> {
  final _cle = GlobalKey();
  bool _envoi = false;

  String get _numero {
    final s = '${widget.nom}|${widget.titreParcours}|${widget.date.toIso8601String()}|${widget.score}';
    var h = 0;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return 'BARRO-${widget.date.year}-${h.toRadixString(36).toUpperCase().padLeft(6, '0').substring(0, 6)}';
  }

  Future<void> _partager() async {
    setState(() => _envoi = true);
    try {
      final rendu = _cle.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await rendu.toImage(pixelRatio: 3);
      final octets = await image.toByteData(format: ui.ImageByteFormat.png);
      final dossier = await getTemporaryDirectory();
      final f = File('${dossier.path}/attestation-barro.png');
      await f.writeAsBytes(octets!.buffer.asUint8List());
      await Share.shareXFiles([XFile(f.path)],
          text: "J'ai réussi l'examen « ${widget.titreParcours} » sur BARRO ! Apprendre · Comprendre · Créer");
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Le partage n\'a pas marché, réessaie.')));
      }
    }
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vertBarro,
      appBar: AppBar(backgroundColor: vertBarro, foregroundColor: Colors.white, title: const Text('Mon attestation')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.all(18), children: [
              RepaintBoundary(key: _cle, child: _carte()),
              const SizedBox(height: 18),
              FilledButton.icon(
                style: boutonOr.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 16))),
                onPressed: _envoi ? null : _partager,
                icon: const Icon(Icons.share_rounded),
                label: Text(_envoi ? 'Préparation…' : 'Partager sur WhatsApp'),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _carte() {
    const encre = Color(0xFF1B1B1B);
    return AspectRatio(
      aspectRatio: 0.72,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: vertBarro, borderRadius: BorderRadius.circular(18)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFDF6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: orBarro, width: 3),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 340,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/logo/embleme.png', height: 74, errorBuilder: (_, __, ___) => const SizedBox(height: 74)),
                const SizedBox(height: 6),
                const Text('BARRO', style: TextStyle(color: vertBarro, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 6)),
                const Text('Apprendre · Comprendre · Créer', style: TextStyle(color: Color(0xFF9A7420), fontSize: 11)),
                const SizedBox(height: 16),
                Container(height: 2, width: 60, color: orBarro),
                const SizedBox(height: 14),
                const Text('ATTESTATION DE RÉUSSITE',
                    style: TextStyle(color: vertBarro, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1.6)),
                const SizedBox(height: 14),
                const Text('BARRO atteste que', style: TextStyle(color: encre, fontSize: 13)),
                const SizedBox(height: 8),
                Text(widget.nom,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: vertBarro, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
                const SizedBox(height: 10),
                const Text("a réussi l'examen final du parcours", style: TextStyle(color: encre, fontSize: 13)),
                const SizedBox(height: 6),
                Text(widget.titreParcours,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: encre, fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Text('avec ${widget.score} bonnes réponses sur ${widget.total}',
                    style: const TextStyle(color: Color(0xFF9A7420), fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 18),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Le ${dateFrancaise(widget.date)}', style: const TextStyle(color: encre, fontSize: 11.5)),
                      const SizedBox(height: 3),
                      Text('N° $_numero', style: const TextStyle(color: Color(0xFF6B6B6B), fontSize: 10.5)),
                    ]),
                  ),
                  const Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('Pierre Clavers BARRO',
                        style: TextStyle(color: vertBarro, fontSize: 13, fontWeight: FontWeight.w700, fontStyle: FontStyle.italic)),
                    Text('Fondateur de BARRO', style: TextStyle(color: Color(0xFF6B6B6B), fontSize: 10.5)),
                  ]),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
