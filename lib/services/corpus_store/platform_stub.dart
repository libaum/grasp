import 'corpus_store.dart';

/// Ohne dart:io (Web) gibt es keinen Dateispeicher – der Aufrufer nimmt
/// dann den [PrefsCorpusStore].
Future<CorpusStore?> openPlatformCorpusStore() async => null;
