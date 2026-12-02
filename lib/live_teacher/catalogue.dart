import 'package:flutter/material.dart';

/// Les 13 catégories de BARRO (cahier des charges, décembre 2026), rangées par pilier.
class Categorie {
  const Categorie(this.id, this.titre, this.resume, this.icone, this.pilier);
  final String id;
  final String titre;
  final String resume;
  final IconData icone;
  final String pilier;
}

const categoriesBarro = <Categorie>[
  Categorie('metiers', 'Apprendre un métier', 'Élevage, agriculture, artisanat', Icons.agriculture_rounded, 'APPRENDRE'),
  Categorie('formations', 'Formations pro et numériques', 'Informatique, marketing, bureautique', Icons.laptop_chromebook_rounded, 'APPRENDRE'),
  Categorie('lycee', 'Cours du lycée', 'Maths, physique-chimie, SVT, français', Icons.school_rounded, 'APPRENDRE'),
  Categorie('decouverte', 'Découverte', 'Culture, histoire, géographie, sciences', Icons.explore_rounded, 'COMPRENDRE'),
  Categorie('comment', 'Comment ça marche ?', 'Objets, phénomènes, systèmes', Icons.settings_suggest_rounded, 'COMPRENDRE'),
  Categorie('pratique', 'Pratique', 'Diagnostic, réparation, exercices', Icons.build_rounded, 'COMPRENDRE'),
  Categorie('laboratoire', 'Laboratoire scientifique', 'Expériences et manipulations en 3D', Icons.science_rounded, 'COMPRENDRE'),
  Categorie('atelier', 'Atelier de création', 'Fabriquer, formuler, concevoir', Icons.handyman_rounded, 'CRÉER'),
  Categorie('projets', 'Projets et invention', 'Projets personnels et prototypes', Icons.lightbulb_rounded, 'CRÉER'),
  Categorie('entreprendre', 'Entrepreneuriat et gestion', 'Business, budget, lancement', Icons.storefront_rounded, 'CRÉER'),
  Categorie('simulation', 'Simulation et gestion', 'Apprendre en simulant le réel', Icons.videogame_asset_rounded, 'CRÉER'),
  Categorie('examens', 'Révision et examens', 'Examens BARRO, BEPC, BAC', Icons.emoji_events_rounded, 'POUR TOUS'),
  Categorie('bibliotheque', 'Bibliothèque du savoir', 'Fiches et ressources', Icons.local_library_rounded, 'POUR TOUS'),
];

const _titresParcours = {
  'poulet-chair': 'Élevage de poulets de chair',
  'maraichage': 'Maraîchage : produire et vendre ses légumes',
  'telephone': 'Réparer un téléphone : les bases',
};

const _titresModules = {
  'poulet-chair': {1: 'Préparer et démarrer', 2: 'Nourrir et faire grandir', 3: 'Santé, coûts et vente'},
  'maraichage': {1: 'Préparer son jardin', 2: 'Cultiver et soigner', 3: 'Récolter et vendre'},
  'telephone': {1: 'Connaître le téléphone', 2: 'Les pannes courantes', 3: 'Ouvrir son atelier'},
};

String titreParcours(String p) =>
    _titresParcours[p] ?? (p.isEmpty ? 'Parcours' : p[0].toUpperCase() + p.substring(1).replaceAll('-', ' '));

String titreModule(String parcours, int m) => _titresModules[parcours]?[m] ?? 'Module $m';

/// Les expériences du Laboratoire scientifique (pages 3D dans assets/labo).
class Experience {
  const Experience(this.id, this.titre, this.resume, this.asset, this.icone);
  final String id;
  final String titre;
  final String resume;
  final String asset;
  final IconData icone;
}

const experiencesLabo = <Experience>[
  Experience('salle', 'Entrer dans le laboratoire', 'La salle en 3D : biologie, chimie, physique et sécurité', 'assets/labo/salle.html',
      Icons.meeting_room_rounded),
  Experience('microscope', 'Le microscope', 'Cellules, mitose et formation de l\'embryon', 'assets/labo/microscope.html',
      Icons.biotech_rounded),
  Experience('meb', 'Microscope électronique', 'Pollen, sel, œil de mouche : voir l\'invisible', 'assets/labo/meb.html',
      Icons.blur_on_rounded),
  Experience('germination', 'Germination', 'Eau, chaleur, lumière : fais germer des graines jour après jour', 'assets/labo/germination.html',
      Icons.grass_rounded),
  Experience('chimie', 'Poste de chimie', 'Mélanges, réactions guidées et plaque chauffante', 'assets/labo/chimie.html',
      Icons.science_rounded),
];
