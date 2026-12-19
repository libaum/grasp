import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/library_provider.dart';
import '../services/backup.dart';
import '../theme/app_theme.dart';

/// Das Menü oben rechts: alles als Datei sichern oder eine Sicherung
/// einspielen. Die Daten liegen nur auf dem Gerät – das hier ist der eine
/// Weg, sie nicht mit dem Browser oder dem Handy zu verlieren.
class BackupMenu extends StatelessWidget {
  const BackupMenu({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_Action>(
      tooltip: 'Sichern',
      icon: const Icon(Icons.more_vert_rounded),
      color: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppTheme.roundedSmall),
      onSelected: (action) => switch (action) {
        _Action.export => _export(context),
        _Action.import => _import(context),
      },
      itemBuilder: (_) => [
        _item(_Action.export, Icons.download_rounded, 'Alles sichern'),
        _item(_Action.import, Icons.upload_rounded, 'Sicherung einspielen'),
      ],
    );
  }

  PopupMenuItem<_Action> _item(_Action value, IconData icon, String label) =>
      PopupMenuItem(
        value: value,
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppTheme.muted),
            const SizedBox(width: 12),
            Text(label, style: AppTheme.body.copyWith(fontSize: 15)),
          ],
        ),
      );
}

enum _Action { export, import }

void _tell(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _export(BuildContext context) async {
  final library = context.read<LibraryProvider>();
  final now = DateTime.now();
  try {
    final json = await library.exportBackup(at: now);
    final saved = await FilePicker.saveFile(
      fileName: Backup.fileName(now),
      bytes: Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      dialogTitle: 'Sicherung speichern',
    );
    if (!context.mounted) return;
    // Auf dem Gerät heißt null: im Dialog abgebrochen. Im Browser landet die
    // Datei als Download, eine Adresse kommt dort nicht immer zurück.
    if (saved == null && !kIsWeb) return;
    _tell(
      context,
      kIsWeb
          ? 'Sicherung liegt in deinen Downloads. Die Schlüssel sind nicht dabei.'
          : 'Gesichert: ${library.threads.length} Threads. Die Schlüssel sind '
              'nicht dabei.',
    );
  } on Object catch (e) {
    if (context.mounted) _tell(context, 'Sichern ging nicht: $e');
  }
}

Future<void> _import(BuildContext context) async {
  final library = context.read<LibraryProvider>();
  final picked = await FilePicker.pickFiles(type: FileType.any);
  final file = picked.firstOrNull;
  if (file == null || !context.mounted) return;
  try {
    final raw = utf8.decode(await file.readAsBytes());
    final threads = await compute(Backup.decode, raw);
    final result = await library.importBackup(threads);
    if (context.mounted) _tell(context, 'Eingespielt: ${result.summary}');
  } on FormatException catch (e) {
    if (context.mounted) _tell(context, e.message);
  } on Object catch (e) {
    if (context.mounted) _tell(context, 'Einspielen ging nicht: $e');
  }
}
