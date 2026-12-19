import 'package:flutter/material.dart';

/// Alle Farben, Abstände und Textstile der App. Nie Inline-Farben in Widgets
/// benutzen.
///
/// Hell und ruhig: warmes Papier als Grund, weiße Karten, eine weiche
/// Lavendel-Tinte als Akzent und Pastelltöne nur als Flächen – nie als
/// Schriftfarbe, dafür sind sie zu blass.
class AppTheme {
  // ── Grund ────────────────────────────────────────────────────────────────
  /// Hintergrund: warmes, leicht gebrochenes Weiß.
  static const Color bg = Color(0xFFF7F5F2);

  /// Karten und Felder.
  static const Color surface = Color(0xFFFFFFFF);

  /// Gedrückte/eingelassene Flächen (Eingabefelder, Fortschrittsspur).
  static const Color surfaceHigh = Color(0xFFF0EDE8);

  /// Haarlinien um Karten.
  static const Color line = Color(0xFFE8E4DE);

  // ── Schrift ──────────────────────────────────────────────────────────────
  static const Color text = Color(0xFF2A2833);
  static const Color muted = Color(0xFF6E6A78);
  static const Color faint = Color(0xFFB4AFBB);

  /// Schrift auf gefüllten Akzentflächen.
  static const Color onAccent = Color(0xFFFFFFFF);

  // ── Akzente ──────────────────────────────────────────────────────────────
  /// Akzent für den „Faden" – Hauptaktion, das Mikrofon, Links.
  static const Color thread = Color(0xFF6A62C4);

  /// Dieselbe Farbe als Fläche: getönte Buttons, Auswahl, Chips.
  static const Color threadSoft = Color(0xFFECEAFB);

  /// Die Lücke („ein Faden fehlte noch"): Pfirsich. Warm, nicht alarmierend.
  static const Color gap = Color(0xFFB4643D);
  static const Color gapSoft = Color(0xFFFCEEE4);

  /// Bestätigung („das saß"). Bewusst gedämpft – keine Belohnungsfarbe.
  static const Color confirm = Color(0xFF4C8466);
  static const Color confirmSoft = Color(0xFFE6F2EA);

  /// Fehler – gedämpftes Rosé statt Alarmrot.
  static const Color error = Color(0xFFB4485A);
  static const Color errorSoft = Color(0xFFFBE9EC);

  /// Pastellflächen für die Kategorien, der Reihe nach vergeben.
  static const List<Color> pastels = [
    Color(0xFFFCE9DF), // Pfirsich
    Color(0xFFE5F0FA), // Himmel
    Color(0xFFECE8FA), // Lavendel
    Color(0xFFE6F2EA), // Salbei
    Color(0xFFFAF1D9), // Butter
    Color(0xFFF9E6EE), // Rosé
    Color(0xFFE2F2F1), // Minze
    Color(0xFFF1ECE4), // Sand
  ];

  static Color pastel(int i) => pastels[i % pastels.length];

  // ── Maße ─────────────────────────────────────────────────────────────────
  /// Seitenrand aller Screens.
  static const double gutter = 24;

  static const double radius = 20;
  static const double radiusSmall = 14;

  /// Höhe der großen Buttons.
  static const double buttonHeight = 56;

  static BorderRadius get rounded => BorderRadius.circular(radius);
  static BorderRadius get roundedSmall => BorderRadius.circular(radiusSmall);

  /// Weicher Schatten für schwebende Flächen (Karten, Mikrofon).
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x0A2A2833),
      blurRadius: 18,
      offset: Offset(0, 4),
    ),
  ];

  /// Die Standardkarte: weiß, Haarlinie, weicher Schatten.
  static BoxDecoration card({Color color = surface, bool shadow = true}) =>
      BoxDecoration(
        color: color,
        borderRadius: rounded,
        border: color == surface ? Border.all(color: line) : null,
        boxShadow: shadow ? softShadow : null,
      );

  // ── Schrift ──────────────────────────────────────────────────────────────
  static const String _font = 'DMSans';

  static TextStyle _base(FontWeight w) =>
      const TextStyle(fontFamily: _font).copyWith(fontWeight: w);

  static TextStyle get light => _base(FontWeight.w300);
  static TextStyle get regular => _base(FontWeight.w400);
  static TextStyle get medium => _base(FontWeight.w500);
  static TextStyle get semibold => _base(FontWeight.w600);

  /// Große Überschrift eines Screens.
  static TextStyle get display => medium.copyWith(
        fontSize: 28,
        color: text,
        height: 1.2,
        letterSpacing: -0.4,
      );

  /// Die Frage im Loop – das Wichtigste auf dem Bildschirm.
  static TextStyle get question => regular.copyWith(
        fontSize: 24,
        color: text,
        height: 1.35,
        letterSpacing: -0.2,
      );

  static TextStyle get title => semibold.copyWith(
        fontSize: 18,
        color: text,
        height: 1.3,
        letterSpacing: -0.1,
      );

  static TextStyle get body =>
      regular.copyWith(fontSize: 16, color: text, height: 1.6);

  static TextStyle get bodyMuted => body.copyWith(color: muted);

  /// Abschnittsüberschrift: klein, gesperrt, Großbuchstaben (im Text selbst).
  static TextStyle get label => semibold.copyWith(
        fontSize: 11.5,
        color: muted,
        letterSpacing: 1.3,
        height: 1.2,
      );

  static TextStyle get caption =>
      regular.copyWith(fontSize: 13.5, color: muted, height: 1.4);

  /// Beschriftung von Buttons.
  static TextStyle get button => semibold.copyWith(
        fontSize: 16,
        height: 1.2,
        letterSpacing: 0.1,
      );

  static ThemeData get theme {
    final scheme = ColorScheme.fromSeed(
      seedColor: thread,
      brightness: Brightness.light,
    ).copyWith(
      primary: thread,
      onPrimary: onAccent,
      primaryContainer: threadSoft,
      onPrimaryContainer: thread,
      secondary: confirm,
      surface: bg,
      onSurface: text,
      onSurfaceVariant: muted,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surface,
      surfaceContainerHighest: surfaceHigh,
      outline: line,
      outlineVariant: line,
      error: error,
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: roundedSmall);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      fontFamily: _font,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 8,
        titleTextStyle: title,
        iconTheme: const IconThemeData(color: text),
        actionsIconTheme: const IconThemeData(color: muted),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: thread,
          textStyle: button.copyWith(fontSize: 15),
          shape: buttonShape,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: thread,
          foregroundColor: onAccent,
          disabledBackgroundColor: surfaceHigh,
          disabledForegroundColor: faint,
          textStyle: button,
          shape: buttonShape,
          minimumSize: const Size(64, buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          textStyle: button.copyWith(fontSize: 15),
          shape: buttonShape,
          side: const BorderSide(color: line),
          backgroundColor: surface,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: muted),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: thread,
        foregroundColor: onAccent,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: rounded),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: bodyMuted.copyWith(color: faint),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: roundedSmall,
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: roundedSmall,
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: roundedSmall,
          borderSide: const BorderSide(color: thread, width: 1.5),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: thread,
        selectionColor: thread.withValues(alpha: 0.2),
        selectionHandleColor: thread,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: thread,
        linearTrackColor: surfaceHigh,
        circularTrackColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: faint,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: rounded),
        titleTextStyle: title,
        contentTextStyle: bodyMuted,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: text,
        contentTextStyle: body.copyWith(fontSize: 14, color: bg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: roundedSmall),
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 1),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? thread : null,
        ),
      ),
      splashFactory: InkRipple.splashFactory,
    );
  }
}
