import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'moteur.dart';
import 'question.dart';
import 'quiz.dart';
import 'tableau.dart';

const sceneAsset = 'assets/live_teacher/poulet-chair-scene-01.json';
const demoAsset = 'assets/live_teacher/demo-gestes.json'; // APK de test seulement
const demoRecitAsset = 'assets/live_teacher/demo-recit.json'; // APK de test seulement

class LiveTeacherScreen extends StatefulWidget {
  const LiveTeacherScreen({super.key});

  @override
  State<LiveTeacherScreen> createState() => _LiveTeacherScreenState();
}

class _LiveTeacherScreenState extends State<LiveTeacherScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _player = AudioPlayer();
  late final Ticker _ticker = createTicker((_) => _tick());
  ScenePrete? _scene;
  Map<String, ElementTableau>? _plan;
  String? _voix;
  String? _erreur;
  bool _chargement = false;
  bool _fini = false;
  int _t = 0;
  bool _quizFini = false;
  String _asset = sceneAsset;
  bool _avecQuiz = true;
  String _quizSource = quizAsset;
  String _questionsSource = questionsAsset;
  late Future<List<Lecon>> _lecons = _chargerLecons();

  Map<String, String> _etats = {};
  String? _leconId;

  /// Leçons publiées par l'usine ; sans réseau ni mémoire : la leçon pilote intégrée.
  Future<List<Lecon>> _chargerLecons() async {
    var l = <Lecon>[];
    try {
      l = await listeLecons();
    } catch (_) {}
    if (l.isEmpty) {
      l = [
        Lecon(id: 'metiers.elevage.poulet-chair.m01.l01', titre: "Qu'est-ce qu'un poulet de chair ?", module: 1, ordre: 1,
            scene: sceneAsset, quiz: quizAsset, questions: questionsAsset),
      ];
    }
    final p = await SharedPreferences.getInstance();
    _etats = {
      for (final x in l)
        if (p.getString('lecon:etat:${x.id}') != null) x.id: p.getString('lecon:etat:${x.id}')!,
    };
    return l;
  }

  Future<void> _marquer(String? id, String etat) async {
    if (id == null) return;
    final p = await SharedPreferences.getInstance();
    if (etat == 'en_cours' && p.getString('lecon:etat:$id') == 'finie') return;
    await p.setString('lecon:etat:$id', etat);
  }

  void _ouvrir(Lecon l) {
    _leconId = l.id;
    _marquer(l.id, 'en_cours');
    _lancer(asset: l.scene, quiz: l.quiz != null, quizSrc: l.quiz ?? quizAsset, questionsSrc: l.questions ?? questionsAsset);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sauver();
    _ticker.dispose();
    _player.dispose();
    super.dispose();
  }

  /// Règle absolue : aucun son quand l'élève quitte l'écran ou l'application.
  @override
  void didChangeAppLifecycleState(AppLifecycleState etat) {
    if (etat != AppLifecycleState.resumed && _player.playing) {
      _player.pause();
      _sauver();
      if (mounted) setState(() {});
    }
  }

  int _derniereSauvegarde = 0;

  /// Sauvegarde du segment et de la position exacte (le tableau se reconstruit à partir du temps).
  Future<void> _sauver() async {
    final voix = _voix;
    if (_scene == null || voix == null) return;
    final fini = _fini;
    final index = _player.currentIndex ?? 0;
    final position = _player.position.inMilliseconds;
    final prefs = await SharedPreferences.getInstance();
    final cle = 'live_teacher:position:$_asset:$voix';
    if (fini) {
      await prefs.remove(cle);
    } else {
      await prefs.setString(cle, jsonEncode({'index': index, 'position_ms': position}));
    }
  }

  /// Nicolas si la leçon entière existe avec sa voix, sinon Henri en relais.
  Future<void> _lancer({String asset = sceneAsset, bool quiz = true,
      String quizSrc = quizAsset, String questionsSrc = questionsAsset}) async {
    setState(() {
      _asset = asset;
      _avecQuiz = quiz;
      _quizSource = quizSrc;
      _questionsSource = questionsSrc;
      _chargement = true;
      _erreur = null;
    });
    var voix = voixProfesseur;
    try {
      voix = await voixDeLaLecon(quiz ? [asset, quizSrc, questionsSrc] : [asset]);
    } catch (_) {}
    await _demarrer(voix);
  }

  Future<void> _demarrer(String voix) async {
    setState(() {
      _voix = voix;
      _chargement = true;
      _erreur = null;
      _fini = false;
      _quizFini = false;
      _t = 0;
    });
    try {
      final scene = await preparerScene(_asset, voix);
      if (!mounted) return;
      for (final url in scene.images.values.where((u) => !u.endsWith('.json'))) {
        precacheImage(NetworkImage(url), context);
      }
      await _player.setAudioSource(ConcatenatingAudioSource(
        children: [for (final s in scene.segments) AudioSource.uri(Uri.parse(s.audioUrl))],
      ));
      final prefs = await SharedPreferences.getInstance();
      final sauve = prefs.getString('live_teacher:position:$_asset:$voix');
      if (sauve != null) {
        final p = jsonDecode(sauve) as Map;
        final index = (p['index'] as int).clamp(0, scene.segments.length - 1);
        await _player.seek(Duration(milliseconds: math.max(0, (p['position_ms'] as int) - 1500)), index: index);
      }
      setState(() {
        _scene = scene;
        _plan = etatTableau(scene, 1 << 40);
        _chargement = false;
      });
      if (!_ticker.isActive) _ticker.start();
      _player.play();
    } catch (e) {
      setState(() {
        _chargement = false;
        _erreur = 'Impossible de charger le cours : $e';
      });
    }
  }

  void _tick() {
    final s = _scene;
    if (s == null) return;
    if (_player.processingState == ProcessingState.completed) {
      if (!_fini) {
        setState(() {
          _fini = true;
          _t = s.dureeMs + 60000;
        });
        _sauver();
      }
      return;
    }
    final i = (_player.currentIndex ?? 0).clamp(0, s.segments.length - 1);
    final t = s.segments[i].debutMs + _player.position.inMilliseconds;
    if (_player.playing && (t - _derniereSauvegarde).abs() > 3000) {
      _derniereSauvegarde = t;
      _sauver();
    }
    if (t != _t) setState(() => _t = t);
  }

  void _basculer() {
    _player.playing ? _player.pause() : _player.play();
    setState(() {});
  }

  /// Comme un statut WhatsApp : gauche = revenir, droite = suivant, centre = pause.
  void _toucher(TapUpDetails d) {
    if (_scene == null || _fini) return;
    final x = d.globalPosition.dx / MediaQuery.of(context).size.width;
    if (x < 0.25) {
      _sauter(-1);
    } else if (x > 0.75) {
      _sauter(1);
    } else {
      _basculer();
    }
  }

  Future<void> _sauter(int sens) async {
    final s = _scene!;
    final i = _player.currentIndex ?? 0;
    var cible = i + sens;
    if (sens < 0 && _player.position.inMilliseconds > 1500) cible = i;
    if (cible < 0) cible = 0;
    if (cible >= s.segments.length) return;
    await _player.seek(Duration.zero, index: cible);
  }

  /// L'élève interrompt le cours : pause, sauvegarde, question, puis reprise 1 s avant l'arrêt.
  Future<void> _poserQuestion() async {
    final s = _scene;
    final voix = _voix;
    if (s == null || voix == null) return;
    await _player.pause();
    await _sauver();
    if (!mounted) return;
    final idx = (_player.currentIndex ?? 0).clamp(0, s.segments.length - 1);
    final vus = [for (final seg in s.segments.take(idx + 1)) seg.id];
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionEleve(voix: voix, segmentsVus: vus, source: _questionsSource)));
    if (!mounted) return;
    final pos = _player.position.inMilliseconds;
    await _player.seek(Duration(milliseconds: math.max(0, pos - 1000)), index: idx);
    _player.play();
    setState(() {});
  }

  Future<void> _recommencer() async {
    setState(() {
      _fini = false;
      _quizFini = false;
      _t = 0;
    });
    await _player.seek(Duration.zero, index: 0);
    _player.play();
  }

  /// Retour à l'accueil : le cours est mis en pause et la position sauvegardée.
  Future<void> _quitter() async {
    await _player.pause();
    await _sauver();
    if (mounted) {
      setState(() {
        _scene = null;
        _lecons = _chargerLecons();
      });
    }
  }

  static const _vert = Color(0xFF0E3B2E);
  static const _vertClair = Color(0xFF185C47);
  static const _trait = Color(0xFF2C6B57);
  static const _or = Color(0xFFF2B544);
  static const _orFonce = Color(0xFF5A3A00);
  static const _texteDoux = Color(0xFFCFE8DD);

  @override
  Widget build(BuildContext context) {
    final s = _scene;
    return Scaffold(
      backgroundColor: _vert,
      body: SafeArea(child: s == null ? _accueil() : _cours(s)),
    );
  }

  Widget _accueil() {
    return RefreshIndicator(
      color: _or,
      onRefresh: () async {
        try {
          await lireJsonFrais('$depotLecons/index.json');
        } catch (_) {}
        final l = _chargerLecons();
        setState(() => _lecons = l);
        await l;
      },
      child: FutureBuilder<List<Lecon>>(
        future: _lecons,
        builder: (context, snap) {
          final lecons = snap.data;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                children: [
                  _entete(),
                  const SizedBox(height: 24),
                  if (_erreur != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(_erreur!, style: const TextStyle(color: Color(0xFFFFB4A9))),
                    ),
                  if (lecons == null || _chargement)
                    const Padding(
                      padding: EdgeInsets.all(48),
                      child: Center(child: CircularProgressIndicator(color: _or)),
                    )
                  else ...[
                    _carteContinuer(lecons),
                    const SizedBox(height: 18),
                    _carteParcours(lecons),
                    const SizedBox(height: 28),
                    ..._chemin(lecons),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _entete() {
    return Row(children: [
      GestureDetector(
        onLongPress: _demos,
        child: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _or, borderRadius: BorderRadius.circular(13)),
          child: const Text('B', style: TextStyle(color: _orFonce, fontSize: 23, fontWeight: FontWeight.w900)),
        ),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('BARRO', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 3)),
          SizedBox(height: 2),
          Text('Apprendre un métier, pas à pas', style: TextStyle(color: _texteDoux, fontSize: 12.5)),
        ]),
      ),
    ]);
  }

  /// Démos réservées aux tests : appui long sur le logo.
  void _demos() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _vert,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.gesture_rounded, color: _or),
            title: const Text('Démo des gestes', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(c);
              _leconId = null;
              _lancer(asset: demoAsset, quiz: false);
            },
          ),
          ListTile(
            leading: const Icon(Icons.auto_stories_rounded, color: _or),
            title: const Text('Démo du récit', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(c);
              _leconId = null;
              _lancer(asset: demoRecitAsset, quiz: false);
            },
          ),
        ]),
      ),
    );
  }

  Widget _carteContinuer(List<Lecon> lecons) {
    final toutFini = lecons.every((l) => _etats[l.id] == 'finie');
    final suivante = lecons.firstWhere((l) => _etats[l.id] != 'finie', orElse: () => lecons.first);
    final enCours = _etats[suivante.id] == 'en_cours';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
            colors: [Color(0xFFF7CB6B), _or], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(toutFini ? 'BRAVO, TOUT EST TERMINÉ' : (enCours ? 'REPRENDS OÙ TU T\'ES ARRÊTÉ' : 'TA PROCHAINE LEÇON'),
            style: const TextStyle(color: _orFonce, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
        const SizedBox(height: 10),
        Text(suivante.titre,
            style: const TextStyle(color: Color(0xFF2A1C00), fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
        const SizedBox(height: 4),
        Text('Module ${suivante.module} · Leçon ${suivante.ordre}',
            style: const TextStyle(color: _orFonce, fontSize: 13, fontWeight: FontWeight.w500)),
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _vert,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          onPressed: () => _ouvrir(suivante),
          icon: Icon(toutFini ? Icons.replay_rounded : Icons.play_arrow_rounded),
          label: Text(toutFini ? 'Revoir' : (enCours ? 'Continuer' : 'Commencer')),
        ),
      ]),
    );
  }

  Widget _carteParcours(List<Lecon> lecons) {
    final finies = lecons.where((l) => _etats[l.id] == 'finie').length;
    final p = lecons.isEmpty ? 0.0 : finies / lecons.length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: _vertClair, borderRadius: BorderRadius.circular(20), border: Border.all(color: _trait)),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: _vert, borderRadius: BorderRadius.circular(14)),
          child: const Icon(Icons.agriculture_rounded, color: _or, size: 26),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Élevage de poulets de chair',
                style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: p, minHeight: 6, color: _or, backgroundColor: _trait),
            ),
            const SizedBox(height: 6),
            Text('$finies sur ${lecons.length} leçon${lecons.length > 1 ? 's' : ''} terminée${finies > 1 ? 's' : ''}',
                style: const TextStyle(color: _texteDoux, fontSize: 12.5)),
          ]),
        ),
      ]),
    );
  }

  List<Widget> _chemin(List<Lecon> lecons) {
    final out = <Widget>[];
    int? module;
    final suivante = lecons.indexWhere((l) => _etats[l.id] != 'finie');
    for (var i = 0; i < lecons.length; i++) {
      final l = lecons[i];
      if (l.module != module) {
        module = l.module;
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('MODULE ${l.module}',
              style: const TextStyle(color: _or, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2.2)),
        ));
      }
      final etat = _etats[l.id] ?? (i == suivante ? 'suivante' : 'nouvelle');
      out.add(_etape(l, etat, i == lecons.length - 1));
    }
    return out;
  }

  Widget _etape(Lecon l, String etat, bool derniere) {
    final finie = etat == 'finie';
    final active = etat == 'en_cours' || etat == 'suivante';
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 42,
          child: Column(children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: finie ? _or : (active ? _vertClair : _vert),
                border: Border.all(color: finie || active ? _or : _trait, width: 2.5),
              ),
              child: finie
                  ? const Icon(Icons.check_rounded, color: _orFonce, size: 22)
                  : Text('${l.ordre}',
                      style: TextStyle(color: active ? _or : _texteDoux, fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            if (!derniere)
              Expanded(
                child: Container(
                  width: 3,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(color: finie ? _or : _trait, borderRadius: BorderRadius.circular(2)),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Material(
              color: active ? _vertClair : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _ouvrir(l),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.titre,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.25)),
                        const SizedBox(height: 4),
                        Text(finie ? 'Terminée' : (etat == 'en_cours' ? 'En cours' : 'Leçon ${l.ordre}'),
                            style: TextStyle(color: finie ? _or : _texteDoux, fontSize: 12.5)),
                      ]),
                    ),
                    Icon(finie ? Icons.replay_rounded : Icons.play_circle_fill_rounded,
                        color: finie ? _texteDoux : _or, size: active ? 32 : 26),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// Sous-titres : la phrase en cours, le mot prononcé surligné.
  Widget _sousTitre(ScenePrete s) {
    var i = 0;
    for (var k = 0; k < s.segments.length; k++) {
      if (s.segments[k].debutMs <= _t) i = k;
    }
    final seg = s.segments[i];
    final jetons = seg.texte.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final estMot = RegExp(r"[0-9A-Za-zÀ-ÿœŒ]");
    final rang = <int>[];
    var n = 0;
    for (final j in jetons) {
      rang.add(estMot.hasMatch(j) ? n++ : -1);
    }
    var courant = -1;
    if (n == seg.mots.length) {
      for (var k = 0; k < seg.mots.length; k++) {
        if (seg.mots[k].debutMs <= _t) courant = k;
      }
    }
    final phrases = <List<int>>[[]];
    for (var k = 0; k < jetons.length; k++) {
      phrases.last.add(k);
      if (RegExp(r'[.!?:]$').hasMatch(jetons[k]) && k < jetons.length - 1) phrases.add([]);
    }
    var phrase = phrases.first;
    for (final ph in phrases) {
      if (ph.any((k) => rang[k] >= 0 && rang[k] <= courant)) phrase = ph;
    }
    return RichText(
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: const TextStyle(color: _texteDoux, fontSize: 15, height: 1.35),
        children: [
          for (final k in phrase) ...[
            TextSpan(
              text: jetons[k],
              style: rang[k] >= 0 && rang[k] == courant
                  ? TextStyle(color: Colors.white, background: Paint()..color = _vertClair)
                  : null,
            ),
            if (k != phrase.last) const TextSpan(text: ' '),
          ],
        ],
      ),
    );
  }

  Widget _rond(IconData icone, String libelle, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: libelle,
      child: Tooltip(
        message: libelle,
        child: InkResponse(
          onTap: onTap,
          radius: 30,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _trait, width: 1.4)),
            child: Icon(icone, color: _texteDoux, size: 19),
          ),
        ),
      ),
    );
  }

  Widget _cours(ScenePrete s) {
    final etat = etatTableau(s, _t + 400);
    final avance = s.dureeMs == 0 ? 0.0 : (_t / s.dureeMs).clamp(0.0, 1.0).toDouble();
    final enPause = !_player.playing && !_fini;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 12, 0),
        child: Row(children: [
          IconButton(
            onPressed: _quitter,
            tooltip: 'Quitter le cours',
            icon: const Icon(Icons.chevron_left_rounded, color: _texteDoux, size: 28),
          ),
          Expanded(
            child: Text(s.titre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(minHeight: 3, value: avance, color: _or, backgroundColor: _trait),
        ),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: _fini && !_quizFini && _avecQuiz
              ? QuizVue(key: ValueKey('quiz-$_voix'), voix: _voix!, source: _quizSource, onFin: () {
                    _marquer(_leconId, 'finie');
                    setState(() => _quizFini = true);
                  })
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: _toucher,
                  child: Stack(children: [
                    Positioned.fill(
                      child: LiveBoard(
                        elements: etat,
                        t: _t,
                        plan: _plan,
                        dessins: s.dessins,
                      ),
                    ),
                    if (enPause)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Center(child: Icon(Icons.play_arrow_rounded, size: 64, color: Colors.white)),
                          ),
                        ),
                      ),
                  ]),
                ),
        ),
      ),
      if (!_fini) ...[
        SizedBox(
          height: 50,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Center(child: _sousTitre(s)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _rond(Icons.replay_rounded, 'Revenir au passage précédent', () => _sauter(-1)),
            const SizedBox(width: 22),
            Semantics(
              button: true,
              label: enPause ? 'Reprendre' : 'Pause',
              child: InkResponse(
                onTap: _basculer,
                radius: 38,
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: _or),
                  child: Icon(enPause ? Icons.play_arrow_rounded : Icons.pause_rounded, color: _orFonce, size: 28),
                ),
              ),
            ),
            const SizedBox(width: 22),
            _rond(Icons.back_hand_outlined, 'Poser une question', _poserQuestion),
          ]),
        ),
      ] else if (_quizFini || !_avecQuiz)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _or,
              side: const BorderSide(color: _or),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            ),
            onPressed: _recommencer,
            icon: const Icon(Icons.replay_rounded),
            label: const Text('Revoir le cours'),
          ),
        )
      else
        const SizedBox(height: 12),
    ]);
  }
}
