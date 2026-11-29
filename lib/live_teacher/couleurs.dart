import 'package:flutter/material.dart';

/// Identité visuelle BARRO Live : vert profond, or, tableau blanc.
const vertBarro = Color(0xFF0E3B2E);
const vertClairBarro = Color(0xFF185C47);
const traitBarro = Color(0xFF2C6B57);
const orBarro = Color(0xFFF2B544);
const orFonceBarro = Color(0xFF5A3A00);
const texteDouxBarro = Color(0xFFCFE8DD);

final boutonOr = FilledButton.styleFrom(
  backgroundColor: orBarro,
  foregroundColor: orFonceBarro,
  textStyle: const TextStyle(fontWeight: FontWeight.w600),
);
final boutonClair = OutlinedButton.styleFrom(foregroundColor: texteDouxBarro, side: const BorderSide(color: traitBarro));

/// Sous le tableau : rien de technique, seulement « En pause » quand c'est le cas.
Widget indicateurPause(bool enLecture) => SizedBox(
      height: 22,
      child: enLecture
          ? null
          : const Center(child: Text('En pause', style: TextStyle(color: texteDouxBarro, fontSize: 13))),
    );
