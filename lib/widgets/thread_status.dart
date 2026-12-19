import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sr_state.dart';
import '../models/thread.dart';
import '../providers/library_provider.dart';
import '../theme/app_theme.dart';

/// Die eine Zeile, die sagt, wo ein Thread steht – auf der Kachel wie in
/// der Übersicht dieselbe.
String threadSubline(Thread thread) {
  if (!thread.corpusComplete) return 'Abgerissen – nochmal schreiben';
  if (thread.isBook && !thread.isReady) return 'Noch nichts gelesen';
  if (!thread.isReady) return 'Noch ohne Stoff';
  if (thread.pending != null) return 'Angefangen – weiter?';
  if (thread.blind && thread.history.isEmpty) {
    return 'Wartet auf dich – blind, ungelesen';
  }
  if (thread.history.isEmpty) return 'Der Stoff liegt bereit';

  final explained = thread.history.length == 1
      ? '1 Faden erklärt'
      : '${thread.history.length} Fäden erklärt';
  if (thread.isDue()) return '$explained · dran';

  final days = thread.sr.dueDate.difference(dateOnly(DateTime.now())).inDays;
  return days == 1 ? '$explained · morgen' : '$explained · in $days Tagen';
}

/// Nachfragen, dann löschen. Gibt true zurück, wenn der Thread weg ist.
Future<bool> confirmDeleteThread(BuildContext context, Thread thread) async {
  final library = context.read<LibraryProvider>();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppTheme.surfaceHigh,
      title: Text('„${thread.title}" löschen?', style: AppTheme.title),
      content: Text(
        'Der Corpus und alles, was du dazu erklärt hast, sind dann weg.',
        style: AppTheme.bodyMuted,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'Behalten',
            style: AppTheme.body.copyWith(color: AppTheme.muted),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            'Löschen',
            style: AppTheme.body.copyWith(color: AppTheme.thread),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await library.deleteThread(thread.id);
  return true;
}
