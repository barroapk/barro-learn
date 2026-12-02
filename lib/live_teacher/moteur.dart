import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:flutter/services.dart' show rootBundle;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Moteur Live Teacher : relie la scène, les voix (barro-voix) et les images (barro-images).
/// Voix unique de tout le projet BARRO (ElevenLabs).
const voixProfesseur = 'nicolas';
const nomProfesseur = 'Nicolas';
const cdnVoix = 'https://cdn.jsdelivr.net/gh/barroapk/barro-voix@main';
const cdnImages = 'https://cdn.jsdelivr.net/gh/barroapk/barro-images@main';

/// Les catalogues changent souvent : lus directement sur GitHub (mémoire de 5 min),
/// alors que jsDelivr peut garder une ancienne version jusqu'à 12 h.
const catalogueVoix = '$cdnBarro/voix/catalogue.json';
const catalogueImages = '$cdnBarro/images/catalogue.json';

Future<String> _telecharger(String url) async {
  try {
    return await _telechargerUne(url);
  } catch (_) {
    final s = _secours(url);
    if (s == url) rethrow;
    return _telechargerUne(s);
  }
}

Future<String> _telechargerUne(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(Uri.parse(url));
    final rep = await req.close();
    if (rep.statusCode != 200) {
      throw Exception('Téléchargement impossible (${rep.statusCode})');
    }
    return await rep.transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}

/// Leçons publiées par l'usine : liste et fichiers lus sur GitHub, gardés en mémoire (hors ligne).
const depotLecons = '$cdnBarro/lecons';

/// Un fichier de leçon : dans l'app (assets/...) ou en ligne (https://...).
Future<dynamic> lireSource(String chemin) async {
  if (chemin.startsWith('http')) return lireJsonWeb(chemin);
  return jsonDecode(await rootBundle.loadString(chemin));
}

class Lecon {
  Lecon({required this.id, required this.titre, required this.module, required this.ordre,
      required this.scene, this.quiz, this.questions, this.categorie = 'metiers', this.parcours = 'poulet-chair'});
  final String id;
  final String titre;
  final int module;
  final int ordre;
  final String scene;
  final String? quiz;
  final String? questions;
  final String categorie;
  final String parcours;

  factory Lecon.depuis(Map m) {
    final f = (m['fichiers'] ?? {}) as Map;
    String? lien(String k) => f[k] == null ? null : '$depotLecons/${f[k]}';
    return Lecon(
      id: m['id'] as String,
      titre: m['titre'] as String,
      module: (m['module'] as num?)?.toInt() ?? 0,
      ordre: (m['ordre'] as num?)?.toInt() ?? 0,
      scene: lien('scene')!,
      quiz: lien('quiz'),
      questions: lien('questions'),
      categorie: (m['categorie'] as String?) ?? 'metiers',
      parcours: (m['parcours'] as String?) ?? 'poulet-chair',
    );
  }
}

/// Les leçons visibles : celles que l'usine a publiées (voix et images prêtes).
Future<List<Lecon>> listeLecons() async {
  final d = await lireJsonWeb('$depotLecons/index.json') as Map;
  return [for (final m in d['lecons'] as List) Lecon.depuis(m as Map)];
}

/// Voix, images et leçons servies par Cloudflare Pages (gratuit, rapide en Afrique de l'Ouest).
/// Si Cloudflare ne répond pas, l'app retente directement sur GitHub.
const cdnBarro = 'https://barro-medias.pages.dev';
const _depots = {'barro-voix': 'voix', 'barro-images': 'images', 'barro-lecons': 'lecons'};
final _anciennes = RegExp(r'https://(?:cdn\.jsdelivr\.net/gh/barroapk/([a-z-]+)@main|raw\.githubusercontent\.com/barroapk/([a-z-]+)/main)/');
String _versCdn(String u) => u.replaceAllMapped(_anciennes, (m) {
      final d = m[1] ?? m[2]!;
      return _depots.containsKey(d) ? '$cdnBarro/${_depots[d]}/' : m[0]!;
    });
String _secours(String u) {
  for (final e in _depots.entries) {
    if (u.startsWith('$cdnBarro/${e.value}/')) {
      return u.replaceFirst('$cdnBarro/${e.value}/', 'https://raw.githubusercontent.com/barroapk/${e.key}/main/');
    }
  }
  return u;
}
dynamic _direct(dynamic d) {
  if (d is String) return _versCdn(d);
  if (d is List) return [for (final x in d) _direct(x)];
  if (d is Map) return <String, dynamic>{for (final e in d.entries) e.key as String: _direct(e.value)};
  return d;
}

Directory? _dossierCache;
Future<Directory> _cache() async {
  if (_dossierCache != null) return _dossierCache!;
  final base = await getApplicationSupportDirectory();
  final d = Directory('${base.path}/medias');
  if (!d.existsSync()) d.createSync(recursive: true);
  return _dossierCache = d;
}

String _nomCache(String url) =>
    url.replaceFirst(RegExp(r'^https?://[^/]+/'), '').replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

/// Un média (voix, image) est téléchargé une seule fois, puis lu depuis le téléphone : rapide et hors ligne.
Future<String> enCache(String url) async {
  if (!url.startsWith('http')) return url;
  final d = await _cache();
  final fichier = File('${d.path}/${_nomCache(url)}');
  if (fichier.existsSync() && fichier.lengthSync() > 0) return fichier.path;
  Future<void> charger(String u) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final rep = await (await client.getUrl(Uri.parse(u))).close();
      if (rep.statusCode != 200) throw Exception('Téléchargement impossible (${rep.statusCode})');
      final tmp = File('${fichier.path}.part');
      await rep.pipe(tmp.openWrite());
      await tmp.rename(fichier.path);
    } finally {
      client.close();
    }
  }

  try {
    await charger(url);
  } catch (_) {
    final s = _secours(url);
    if (s == url) rethrow;
    await charger(s);
  }
  return fichier.path;
}

/// Le fichier du téléphone s'il existe déjà, sinon l'adresse en ligne.
String local(String url) {
  final d = _dossierCache;
  if (d == null || !url.startsWith('http')) return url;
  final fichier = File('${d.path}/${_nomCache(url)}');
  return fichier.existsSync() ? fichier.path : url;
}

AudioSource sourceAudio(String url) {
  final l = local(url);
  return l.startsWith('/') ? AudioSource.file(l) : AudioSource.uri(Uri.parse(l));
}

Future<void> _parPaquets(List<String> urls, [int n = 6]) async {
  for (var i = 0; i < urls.length; i += n) {
    await Future.wait([for (final u in urls.skip(i).take(n)) enCache(u).catchError((_) => u)]);
  }
}

/// Télécharge en arrière-plan toute une leçon (cours, quiz, questions) pendant que l'élève est sur l'accueil.
Future<void> prechargerLecon(String scene, String? quiz, String? questions) async {
  final sources = [scene, if (quiz != null) quiz, if (questions != null) questions];
  final voix = await voixDeLaLecon(sources);
  await preparerScene(scene, voix);
  final cat = await lireJsonWeb(catalogueVoix) as List;
  final urls = <String>[];
  for (final src in sources.skip(1)) {
    final d = await lireSource(src) as Map;
    for (final c in cat) {
      if (c['scene'] == d['scene'] && c['voix'] == voix && c['actif'] == true) urls.add(c['audio'] as String);
    }
  }
  await _parPaquets(urls);
}

Future<ScenePrete> _localiser(ScenePrete s) async {
  final urls = [for (final x in s.segments) x.audioUrl, ...s.images.values.where((u) => !u.endsWith('.json'))];
  try {
    await _parPaquets(urls);
  } catch (_) {}
  return ScenePrete(
    s.titre,
    [for (final x in s.segments) SegmentPret(x.id, local(x.audioUrl), x.debutMs, x.dureeMs, texte: x.texte, mots: x.mots)],
    s.evenements,
    {for (final e in s.images.entries) e.key: e.value.endsWith('.json') ? e.value : local(e.value)},
    s.dessins,
  );
}

/// Lecture avec mémoire sur le téléphone.
/// immuable = fichier versionné (ne change jamais) : jamais re-téléchargé.
/// Sinon (catalogues) : ouvert depuis la mémoire, mis à jour en arrière-plan pour la fois suivante.
Future<dynamic> lireJsonWeb(String url, {bool immuable = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final cle = 'cache:$url';
  final cache = prefs.getString(cle);
  if (cache != null) {
    if (!immuable) {
      _telecharger(url).then((t) => prefs.setString(cle, t)).catchError((_) => false);
    }
    return _direct(jsonDecode(cache));
  }
  final texte = await _telecharger(url);
  await prefs.setString(cle, texte);
  return _direct(jsonDecode(texte));
}

/// Télécharge la version la plus récente et met la mémoire à jour.
Future<dynamic> lireJsonFrais(String url) async {
  final texte = await _telecharger(url);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('cache:$url', texte);
  return _direct(jsonDecode(texte));
}

/// Même normalisation que le vérificateur d'ancres : minuscules, sans accents ni ponctuation.
String normaliser(String s) {
  const accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o', 'ö': 'o', 'ó': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
    'ÿ': 'y', 'œ': 'oe', 'æ': 'ae', '’': "'",
  };
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(accents[ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp(r"[^a-z0-9']"), '');
}

class Evenement {
  Evenement(this.tMs, this.ordre, this.cmd);
  final int tMs;
  final int ordre;
  final Map<String, dynamic> cmd;
}

/// Un mot prononcé, avec son instant de début dans la leçon (pour les sous-titres).
class MotDit {
  const MotDit(this.texte, this.debutMs);
  final String texte;
  final int debutMs;
}

class SegmentPret {
  SegmentPret(this.id, this.audioUrl, this.debutMs, this.dureeMs, {this.texte = '', this.mots = const []});
  final String texte;
  final List<MotDit> mots;
  final String id;
  final String audioUrl;
  final int debutMs;
  final int dureeMs;
}

class ScenePrete {
  ScenePrete(this.titre, this.segments, this.evenements, this.images, [this.dessins = const {}]);
  final String titre;
  final List<SegmentPret> segments;
  final List<Evenement> evenements;
  final Map<String, String> images;
  final Map<String, Dessin> dessins;
  int get dureeMs => segments.isEmpty ? 0 : segments.last.debutMs + segments.last.dureeMs;
}

/// Voix de relais (gratuite) tant que Nicolas n'a pas enregistré toute la leçon.
const voixRelais = 'henri';

/// Voix d'une leçon : Nicolas si tous ses segments (cours, quiz, questions) existent avec sa voix,
/// sinon Henri pour toute la leçon. Jamais deux voix dans une même leçon.
Future<String> voixDeLaLecon(List<String> assets) async {
  final besoins = <String>[];
  for (final a in assets) {
    final d = await lireSource(a) as Map;
    for (final seg in d['segments'] as List) {
      besoins.add('${d['scene']}|${seg['id']}');
    }
  }
  bool complet(List cat) {
    final dispo = {
      for (final c in cat)
        if (c['voix'] == voixProfesseur && c['actif'] == true) '${c['scene']}|${c['segment']}',
    };
    return besoins.every(dispo.contains);
  }

  if (complet(await lireJsonWeb(catalogueVoix) as List)) return voixProfesseur;
  try {
    if (complet(await lireJsonFrais(catalogueVoix) as List)) return voixProfesseur;
  } catch (_) {}
  return voixRelais;
}

/// Prépare la scène. Si le catalogue en cache est périmé (nouvelle version de la voix),
/// on recommence une fois avec le catalogue frais : jamais d'erreur après une mise à jour.
Future<ScenePrete> preparerScene(String asset, String voix) async {
  final scene = Map<String, dynamic>.from(await lireSource(asset) as Map);
  final cats = await Future.wait([lireJsonWeb(catalogueVoix), lireJsonWeb(catalogueImages)]);
  ScenePrete s;
  try {
    s = await _assembler(scene, voix, cats[0] as List, cats[1] as List);
  } catch (_) {
    final frais = await Future.wait([lireJsonFrais(catalogueVoix), lireJsonFrais(catalogueImages)]);
    s = await _assembler(scene, voix, frais[0] as List, frais[1] as List);
  }
  return _localiser(s);
}

Future<ScenePrete> _assembler(Map<String, dynamic> scene, String voix, List catVoix, List catImages) async {
  final images = <String, String>{};
  for (final c in catImages) {
    if (c['actif'] == true) images[c['id'] as String] = c['url'] as String;
  }
  for (final seg in scene['segments'] as List) {
    for (final cmd in seg['commandes'] as List) {
      for (final cle in const ['media', 'dessin']) {
        final id = cmd[cle];
        if (id != null && images[id] == null) throw Exception('Image absente du catalogue : $id');
      }
    }
  }
  final segments = <SegmentPret>[];
  final evenements = <Evenement>[];
  var debut = 0;
  var ordre = 0;
  final segs = scene['segments'] as List;
  final entrees = <Map>[];
  for (final seg in segs) {
    Map? entree;
    for (final c in catVoix) {
      if (c['scene'] == scene['scene'] && c['segment'] == seg['id'] && c['voix'] == voix && c['actif'] == true) {
        entree = c as Map;
      }
    }
    if (entree == null) throw Exception('Voix introuvable pour le segment ${seg['id']}');
    entrees.add(entree);
  }
  final tousReperes = await Future.wait([for (final en in entrees) lireJsonWeb(en['reperes'] as String, immuable: true)]);
  for (var si = 0; si < segs.length; si++) {
    final seg = segs[si];
    final entree = entrees[si];
    final donnees = tousReperes[si] as Map;
    final reperes = donnees['reperes'] as List;
    final mots = [for (final r in reperes) normaliser(r['texte'] as String)];
    for (final cmd in seg['commandes'] as List) {
      (cmd as Map)['_seg'] = si;
      var t = -1;
      final ancre = cmd['ancre'];
      if (ancre == null) t = 0;
      if (ancre != null) {
        final cible = normaliser(ancre['mot'] as String);
        final n = (ancre['n'] ?? 1) as int;
        var vu = 0;
        for (var i = 0; i < mots.length; i++) {
          if (mots[i] == cible) {
            vu++;
            if (vu == n) {
              t = reperes[i]['debut_ms'] as int;
              break;
            }
          }
        }
      }
      if (t < 0) throw Exception('Ancre introuvable : ${ancre['mot']} (segment ${seg['id']})');
      evenements.add(Evenement(debut + t, ordre++, Map<String, dynamic>.from(cmd as Map)));
    }
    final duree = donnees['duree_ms'] as int;
    segments.add(SegmentPret(seg['id'] as String, entree['audio'] as String, debut, duree,
        texte: (seg['texte'] ?? '') as String,
        mots: [for (final r in reperes) MotDit(r['texte'] as String, debut + (r['debut_ms'] as int))]));
    debut += duree;
  }
  evenements.sort((a, b) => a.tMs != b.tMs ? a.tMs.compareTo(b.tMs) : a.ordre.compareTo(b.ordre));
  for (var i = 0; i < evenements.length; i++) {
    evenements[i].cmd['_suivant'] = i + 1 < evenements.length ? evenements[i + 1].tMs : evenements[i].tMs + 5000;
  }
  final dessins = <String, Dessin>{};
  for (final seg in scene['segments'] as List) {
    for (final cmd in seg['commandes'] as List) {
      final id = cmd['dessin'] as String?;
      if (id != null && images[id] != null && !dessins.containsKey(id)) {
        dessins[id] = Dessin.fromJson(await lireJsonWeb(images[id]!, immuable: true) as Map);
      }
    }
  }
  return ScenePrete(scene['titre'] as String, segments, evenements, images, dessins);
}

/// Un dessin au trait : traits ordonnés, que la main parcourt du premier au dernier.
class Dessin {
  Dessin(this.largeur, this.hauteur, this.traits) {
    longueurs = [for (final t in traits) _longueur(t)];
    total = longueurs.fold(0.0, (a, b) => a + b);
  }
  factory Dessin.fromJson(Map j) => Dessin(
        (j['largeur'] as num).toDouble(),
        (j['hauteur'] as num).toDouble(),
        [
          for (final t in j['traits'] as List)
            [for (final p in t as List) Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())]
        ],
      );
  final double largeur;
  final double hauteur;
  final List<List<Offset>> traits;
  late final List<double> longueurs;
  late final double total;

  static double _longueur(List<Offset> t) {
    var s = 0.0;
    for (var i = 1; i < t.length; i++) {
      s += (t[i] - t[i - 1]).distance;
    }
    return s;
  }

  /// Les traits déjà dessinés pour une progression p (0..1), le dernier partiellement.
  List<List<Offset>> partiel(double p) {
    var reste = p.clamp(0.0, 1.0) * total;
    final out = <List<Offset>>[];
    for (var i = 0; i < traits.length; i++) {
      final t = traits[i];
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

  /// Position de la pointe du feutre.
  Offset pointe(double p) {
    final parts = partiel(p);
    if (parts.isEmpty) return traits.isEmpty ? Offset.zero : traits.first.first;
    return parts.last.last;
  }
}
