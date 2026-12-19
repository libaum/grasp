import 'package:flutter/material.dart';

/// Die festen Einstiegskategorien. Bewusst breit und alltagssprachlich – sie
/// sollen Lust machen, nicht ein Curriculum abbilden.
class LearningCategory {
  const LearningCategory(this.icon, this.name, this.hint);

  final IconData icon;
  final String name;
  final String hint;

  static const List<LearningCategory> all = [
    LearningCategory(Icons.public_rounded, 'Geschichte & Konflikte',
        'Wie es dazu kam, dass die Welt so aussieht'),
    LearningCategory(Icons.science_outlined, 'Wissenschaft & Natur',
        'Warum die Dinge funktionieren, wie sie funktionieren'),
    LearningCategory(Icons.account_balance_outlined, 'Politik & Gesellschaft',
        'Wer entscheidet was, und warum ausgerechnet so'),
    LearningCategory(Icons.savings_outlined, 'Wirtschaft & Geld',
        'Woher Wohlstand kommt und wohin er verschwindet'),
    LearningCategory(Icons.psychology_outlined, 'Psychologie & Verhalten',
        'Warum Menschen tun, was sie tun'),
    LearningCategory(Icons.lightbulb_outline_rounded, 'Philosophie & Denken',
        'Fragen, an denen sich Kluge seit Jahrhunderten reiben'),
    LearningCategory(Icons.memory_rounded, 'Technik & KI',
        'Was hinter den Maschinen steckt, die alles verändern'),
    LearningCategory(Icons.palette_outlined, 'Kunst & Kultur',
        'Warum Menschen Dinge machen, die niemand braucht'),
  ];
}
