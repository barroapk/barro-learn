import 'dart:math' as math;

import 'tableau.dart' show ElementTableau, dureeEfface;

/// Moteur de mise en page du tableau : générique, aucun réglage propre à un cours.
/// Il range les éléments de haut en bas, numérote les notions, et tourne la page
/// quand la place manque. Tout se calcule à partir de la scène : même résultat à chaque lecture.

const ecartRangee = 6.0; // entre deux éléments d'une même notion
const ecartNotion = 14.0; // avant une nouvelle notion

String zoneDe(ElementTableau e) {
  if (e.zone == 'titre') return 'titre';
  if (e.zone == 'brouillon') return 'brouillon';
  if (e.zone == 'recit') return 'recit';
  return 'principal';
}

class Rangee {
  Rangee(this.genre, this.zone, this.tDebut);
  final String genre; // images, ligne, seul
  final String zone; // principal, brouillon
  final int tDebut;
  final ids = <String>[];
  int numero = 0; // numéro de notion affiché (0 = aucun)
  bool retrait = false; // sous une notion : léger décalage
  double hauteur = 0;
  double largeurNaturelle = 0; // pour une ligne : largeur de tous ses éléments
  bool empile = false; // ligne trop longue : un élément par ligne
  double hauteurNaturelle = 0;
  int? tFin; // instant où la rangée a disparu du tableau
}

/// Range les éléments dans l'ordre où le professeur les écrit.
List<Rangee> construireRangees(Iterable<ElementTableau> tous, {bool numeroter = true}) {
  final tries = tous.where((e) => zoneDe(e) != 'titre' && zoneDe(e) != 'recit').toList()
    ..sort((a, b) => a.tApparition.compareTo(b.tApparition));
  final rangees = <Rangee>[];
  final parId = <String, Rangee>{};
  final parGroupe = <String, Rangee>{};
  var n = 0;
  var dansNotion = false;
  for (final e in tries) {
    final z = zoneDe(e);
    Rangee? r;
    if (e.genre == 'image' && e.aCote != null && parId[e.aCote]?.genre == 'images') {
      r = parId[e.aCote];
    } else if (e.groupe != null) {
      r = parGroupe['$z:${e.groupe}'];
    }
    if (r == null) {
      r = Rangee(e.genre == 'image' ? 'images' : (e.groupe != null ? 'ligne' : 'seul'), z, e.tApparition);
      if (z == 'principal' && numeroter) {
        if (e.notion) {
          n++;
          r.numero = n;
          dansNotion = true;
        } else {
          r.retrait = dansNotion;
        }
      }
      rangees.add(r);
      if (e.groupe != null) parGroupe['$z:${e.groupe}'] = r;
    }
    r.ids.add(e.id);
    parId[e.id] = r;
  }
  return rangees;
}

double _ecart(Rangee r, bool premiere) => premiere ? 0.0 : (r.numero > 0 ? ecartNotion : ecartRangee);

/// Tourne la page quand la place manque : la brosse efface toute la zone, puis l'écriture reprend en haut.
/// Renvoie l'instant d'effacement automatique de chaque élément concerné.
Map<String, int> paginer(List<Rangee> rangees, Map<String, ElementTableau> tous, double Function(String zone) hauteurDispo) {
  final auto = <String, int>{};
  for (final zone in const ['principal', 'brouillon']) {
    final actives = <Rangee>[];
    var dernierT = 0;
    for (final r in rangees.where((x) => x.zone == zone)) {
      final t = r.tDebut;
      actives.removeWhere((a) => a.tFin != null && a.tFin! <= t);
      var h = 0.0;
      for (var i = 0; i < actives.length; i++) {
        h += _ecart(actives[i], i == 0) + actives[i].hauteur;
      }
      h += _ecart(r, actives.isEmpty) + r.hauteur;
      if (actives.isNotEmpty && h > hauteurDispo(zone)) {
        final ids = [
          for (final a in actives)
            for (final id in a.ids)
              if (tous[id]?.tEfface == null) id,
        ];
        final int total = dureeEfface + 120 * (ids.length > 1 ? ids.length - 1 : 0);
        final debut = math.max(dernierT + 200, t - 150 - total);
        for (var i = 0; i < ids.length; i++) {
          auto[ids[i]] = debut + 120 * i;
        }
        final fin = debut + total;
        for (final a in actives) {
          a.tFin = math.min(a.tFin ?? fin, fin);
        }
        actives.clear();
      }
      var finExplicite = 0;
      for (final id in r.ids) {
        final te = tous[id]?.tEfface;
        if (te == null) {
          finExplicite = -1;
          break;
        }
        finExplicite = math.max(finExplicite, te + dureeEfface);
      }
      if (finExplicite > 0) r.tFin = finExplicite;
      actives.add(r);
      dernierT = t;
    }
  }
  return auto;
}
