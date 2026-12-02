import 'dart:io';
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
import 'examen.dart';
import 'catalogue.dart';
import 'labo.dart';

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
  final Map<String, String> _examens = {};
  String? _cat;
  String? _parc;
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
    _examens.clear();
    for (final pa in l.map((x) => x.parcours).toSet()) {
      final e = p.getString(cleExamen(pa));
      if (e != null) _examens[pa] = e;
    }
    _precharger(l);
    return l;
  }

  bool _prechargement = false;
  final Set<int> _ouverts = {};

  /// Pendant que l'élève regarde l'accueil, les deux prochaines leçons se téléchargent en silence.
  Future<void> _precharger(List<Lecon> l) async {
    if (_prechargement) return;
    _prechargement = true;
    for (final x in l.where((x) => _etats[x.id] != 'finie').take(2)) {
      try {
        await prechargerLecon(x.scene, x.quiz, x.questions);
      } catch (_) {}
    }
    _prechargement = false;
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
        precacheImage(url.startsWith('/') ? FileImage(File(url)) as ImageProvider : NetworkImage(url), context);
      }
      await _player.setAudioSource(ConcatenatingAudioSource(
        children: [for (final s in scene.segments) sourceAudio(s.audioUrl)],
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
      body: PopScope(
        canPop: s == null && _cat == null && _parc == null,
        onPopInvokedWithResult: (fait, _) {
          if (fait) return;
          if (_scene != null) {
            _quitter();
          } else {
            _remonter();
          }
        },
        child: SafeArea(child: s == null ? _accueil() : _cours(s)),
      ),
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
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  _entete(),
                  const SizedBox(height: 22),
                  if (_erreur != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(_erreur!, style: const TextStyle(color: Color(0xFFFFB4A9))),
                    ),
                  if (lecons == null || _chargement)
                    const Padding(
                      padding: EdgeInsets.all(48),
                      child: Center(child: CircularProgressIndicator(color: _or)),
                    )
                  else
                    ..._contenu(lecons),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _entete() {
    final h = DateTime.now().hour;
    return Row(children: [
      GestureDetector(
        onLongPress: _demos,
        child: Container(
          width: 48,
          height: 48,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.asset('assets/logo/embleme.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Center(
                    child: Text('B', style: TextStyle(color: _vert, fontSize: 22, fontWeight: FontWeight.w900)))),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(h < 12 ? 'Bonjour' : (h < 18 ? 'Bon après-midi' : 'Bonsoir'),
              style: const TextStyle(color: _texteDoux, fontSize: 13)),
          const SizedBox(height: 2),
          const Text('BARRO', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 3)),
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
          ListTile(
            leading: const Icon(Icons.emoji_events_rounded, color: _or),
            title: const Text("Examen final (test)", style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(c);
              _lecons.then((l) => _passerExamen(l.where((x) => x.parcours == 'poulet-chair').toList()));
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _passerExamen(List<Lecon> lecons) async {
    if (lecons.isEmpty) return;
    final pa = lecons.first.parcours;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EcranExamen(lecons: lecons, parcours: pa, titreParcours: titreParcours(pa))));
    if (mounted) setState(() => _lecons = _chargerLecons());
  }

  void _voirAttestation(String pa) {
    final x = (_examens[pa] ?? '').split('|');
    if (x.length < 4) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EcranAttestation(
            nom: x[0],
            titreParcours: titreParcours(pa),
            score: int.tryParse(x[2]) ?? 0,
            total: int.tryParse(x[3]) ?? nbQuestionsExamen,
            date: DateTime.tryParse(x[1]) ?? DateTime.now())));
  }

  /// Examen final : verrouillé tant que toutes les leçons ne sont pas finies.
  Widget _carteExamen(List<Lecon> lecons) {
    final restantes = lecons.where((l) => _etats[l.id] != 'finie').length;
    final ouvert = restantes == 0;
    final reussi = _examens[lecons.first.parcours] != null;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: ouvert ? null : _vertClair,
        gradient: ouvert ? const LinearGradient(colors: [Color(0xFFF7CB6B), _or]) : null,
        border: Border.all(color: ouvert ? _or : _trait),
      ),
      child: Row(children: [
        Icon(reussi ? Icons.workspace_premium_rounded : (ouvert ? Icons.emoji_events_rounded : Icons.lock_rounded),
            color: ouvert ? _vert : _texteDoux, size: 34),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('EXAMEN FINAL',
                style: TextStyle(
                    color: ouvert ? _orFonce : _texteDoux, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
            const SizedBox(height: 3),
            Text(
                reussi
                    ? 'Réussi ! Ton attestation t\'attend'
                    : (ouvert
                        ? '15 questions · attestation BARRO'
                        : 'Termine encore ${restantes == 1 ? '1 leçon' : '$restantes leçons'} pour le débloquer'),
                style: TextStyle(
                    color: ouvert ? const Color(0xFF2A1C00) : Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
        ),
        if (ouvert) ...[
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: _vert,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: () => reussi ? _voirAttestation(lecons.first.parcours) : _passerExamen(lecons),
            child: Text(reussi ? 'Voir' : 'Commencer'),
          ),
        ],
      ]),
    );
  }

  void _remonter() => setState(() {
        if (_parc != null) {
          _parc = null;
        } else {
          _cat = null;
        }
      });

  /// Accueil : catégories → parcours → modules et leçons.
  List<Widget> _contenu(List<Lecon> lecons) {
    if (lecons.isEmpty) return [];
    if (_parc != null) {
      final ls = lecons.where((l) => l.parcours == _parc).toList();
      if (ls.isEmpty) return [_retour('Retour')];
      return [
        _retour(categoriesBarro.firstWhere((c) => c.id == _cat, orElse: () => categoriesBarro.first).titre),
        _carteContinuer(ls),
        const SizedBox(height: 14),
        _bilan(ls),
        const SizedBox(height: 26),
        const Text('TON PARCOURS', style: TextStyle(color: _or, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2.2)),
        const SizedBox(height: 4),
        Text(titreParcours(_parc!), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        ..._modules(ls),
        _carteExamen(ls),
      ];
    }
    if (_cat != null) {
      final c = categoriesBarro.firstWhere((x) => x.id == _cat);
      final parcours = <String, List<Lecon>>{};
      for (final l in lecons) {
        if (c.id == 'examens' || l.categorie == c.id) parcours.putIfAbsent(l.parcours, () => []).add(l);
      }
      return [
        _retour('Accueil'),
        Row(children: [
          Icon(c.icone, color: _or, size: 30),
          const SizedBox(width: 12),
          Expanded(child: Text(c.titre, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 6),
        Text(c.resume, style: const TextStyle(color: _texteDoux)),
        const SizedBox(height: 20),
        if (c.id == 'laboratoire')
          for (final e in experiencesLabo) _carteExperience(e)
        else if (parcours.isEmpty)
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(color: _vertClair, borderRadius: BorderRadius.circular(18), border: Border.all(color: _trait)),
            child: const Column(children: [
              Icon(Icons.hourglass_top_rounded, color: _or, size: 34),
              SizedBox(height: 10),
              Text('Bientôt disponible', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Les premiers cours de cette catégorie sont en préparation.',
                  textAlign: TextAlign.center, style: TextStyle(color: _texteDoux)),
            ]),
          )
        else if (c.id == 'examens')
          for (final e in parcours.entries) ...[
            Text(titreParcours(e.key), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            _carteExamen(e.value),
            const SizedBox(height: 16),
          ]
        else
          for (final e in parcours.entries) _carteParcours(e.key, e.value),
      ];
    }
    final piliers = <String, List<Categorie>>{};
    for (final c in categoriesBarro) {
      piliers.putIfAbsent(c.pilier, () => []).add(c);
    }
    return [
      _carteContinuer(lecons),
      const SizedBox(height: 14),
      _bilan(lecons),
      for (final p in piliers.entries) ...[
        const SizedBox(height: 26),
        Text(p.key, style: const TextStyle(color: _or, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2.2)),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width > 520 ? 3 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.25,
          children: [for (final c in p.value) _tuileCategorie(c, lecons)],
        ),
      ],
    ];
  }

  Widget _retour(String vers) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: _texteDoux, padding: const EdgeInsets.only(right: 12, bottom: 8)),
          onPressed: _remonter,
          icon: const Icon(Icons.arrow_back_rounded, size: 20),
          label: Text(vers),
        ),
      );

  Widget _tuileCategorie(Categorie c, List<Lecon> lecons) {
    final n = c.id == 'laboratoire'
        ? experiencesLabo.length
        : c.id == 'examens'
        ? lecons.map((l) => l.parcours).toSet().length
        : lecons.where((l) => l.categorie == c.id).map((l) => l.parcours).toSet().length;
    final actif = n > 0;
    return Material(
      color: actif ? _vertClair : _vertClair.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() {
          _cat = c.id;
          _parc = null;
        }),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: actif ? _or : _trait)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(c.icone, color: actif ? _or : _texteDoux, size: 28),
            const Spacer(),
            Text(c.titre,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 4),
            Text(actif ? (c.id == 'laboratoire' ? (n == 1 ? '1 expérience' : '$n expériences') : (n == 1 ? '1 parcours' : '$n parcours')) : 'Bientôt',
                style: TextStyle(color: actif ? _or : _texteDoux, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }

  Widget _carteExperience(Experience e) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: _vertClair,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EcranLabo(id: e.id, asset: e.asset))),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: _or, borderRadius: BorderRadius.circular(14)),
                  child: Icon(e.icone, color: _vert, size: 30),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.titre, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(e.resume, style: const TextStyle(color: _texteDoux, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    const Text('3D · MISSION GUIDÉE', style: TextStyle(color: _or, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  ]),
                ),
                const Icon(Icons.play_circle_fill_rounded, color: _or, size: 34),
              ]),
            ),
          ),
        ),
      );

  Widget _carteParcours(String pa, List<Lecon> ls) {
    final finies = ls.where((l) => _etats[l.id] == 'finie').length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: _vertClair,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() {
            _parc = pa;
            _ouverts.clear();
          }),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titreParcours(pa), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('${ls.map((l) => l.module).toSet().length} modules · ${ls.length} leçons',
                      style: const TextStyle(color: _texteDoux, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: finies / ls.length, minHeight: 5, color: _or, backgroundColor: _trait),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.chevron_right_rounded, color: _or, size: 30),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _carteContinuer(List<Lecon> lecons) {
    final toutFini = lecons.every((l) => _etats[l.id] == 'finie');
    final suivante = lecons.firstWhere((l) => _etats[l.id] == 'en_cours',
        orElse: () => lecons.firstWhere((l) => _etats[l.id] != 'finie', orElse: () => lecons.first));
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
        Text('${titreParcours(suivante.parcours)} · Module ${suivante.module} · Leçon ${suivante.ordre}',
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

  Widget _bilan(List<Lecon> lecons) {
    final finies = lecons.where((l) => _etats[l.id] == 'finie').length;
    final p = lecons.isEmpty ? 0.0 : finies / lecons.length;
    final parcours = lecons.map((l) => l.parcours).toSet().length;
    final modules = parcours > 1 ? parcours : lecons.map((l) => l.module).toSet().length;
    Widget chiffre(String v, String l) => Expanded(
          child: Column(children: [
            Text(v, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(l, style: const TextStyle(color: _texteDoux, fontSize: 12)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
          color: _vertClair, borderRadius: BorderRadius.circular(18), border: Border.all(color: _trait)),
      child: Row(children: [
        chiffre('${(p * 100).round()} %', 'progression'),
        Container(width: 1, height: 34, color: _trait),
        chiffre('$finies / ${lecons.length}', 'leçons'),
        Container(width: 1, height: 34, color: _trait),
        chiffre('$modules', parcours > 1 ? 'parcours' : 'modules'),
      ]),
    );
  }

  List<Widget> _modules(List<Lecon> lecons) {
    final parModule = <int, List<Lecon>>{};
    for (final l in lecons) {
      parModule.putIfAbsent(l.module, () => []).add(l);
    }
    final suivante = lecons.firstWhere((l) => _etats[l.id] != 'finie', orElse: () => lecons.first);
    if (_ouverts.isEmpty) _ouverts.add(suivante.module);
    return [for (final e in parModule.entries) _carteModule(e.key, e.value, suivante)];
  }

  Widget _carteModule(int m, List<Lecon> ls, Lecon suivante) {
    final finies = ls.where((l) => _etats[l.id] == 'finie').length;
    final ouvert = _ouverts.contains(m);
    final fini = finies == ls.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: _vertClair,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          InkWell(
            onTap: () => setState(() {
              if (ouvert) {
                _ouverts.remove(m);
              } else {
                _ouverts.add(m);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: fini ? _or : _vert, borderRadius: BorderRadius.circular(12)),
                  child: fini
                      ? const Icon(Icons.check_rounded, color: _orFonce)
                      : Text('$m', style: const TextStyle(color: _or, fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('MODULE $m', style: const TextStyle(color: _texteDoux, fontSize: 11, letterSpacing: 1.2)),
                    const SizedBox(height: 2),
                    Text(titreModule(ls.first.parcours, m),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                          value: ls.isEmpty ? 0 : finies / ls.length, minHeight: 4, color: _or, backgroundColor: _trait),
                    ),
                  ]),
                ),
                const SizedBox(width: 10),
                Text('$finies/${ls.length}', style: const TextStyle(color: _texteDoux, fontSize: 12.5)),
                Icon(ouvert ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: _texteDoux),
              ]),
            ),
          ),
          if (ouvert) ...[
            Container(height: 1, color: _trait),
            for (final l in ls) _ligneLecon(l, l.id == suivante.id),
            const SizedBox(height: 6),
          ],
        ]),
      ),
    );
  }

  Widget _ligneLecon(Lecon l, bool prochaine) {
    final etat = _etats[l.id];
    final finie = etat == 'finie';
    return InkWell(
      onTap: () => _ouvrir(l),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: finie ? _or : Colors.transparent,
              border: Border.all(color: finie || prochaine ? _or : _trait, width: 2),
            ),
            child: finie
                ? const Icon(Icons.check_rounded, color: _orFonce, size: 16)
                : Text('${l.ordre}',
                    style: TextStyle(color: prochaine ? _or : _texteDoux, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(l.titre,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: prochaine ? FontWeight.w700 : FontWeight.w500,
                    height: 1.25)),
          ),
          const SizedBox(width: 8),
          if (etat == 'en_cours')
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Text('En cours', style: TextStyle(color: _or, fontSize: 11.5)),
            ),
          Icon(finie ? Icons.replay_rounded : Icons.play_circle_fill_rounded,
              color: finie ? _texteDoux : (prochaine ? _or : _texteDoux), size: prochaine ? 28 : 24),
        ]),
      ),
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
