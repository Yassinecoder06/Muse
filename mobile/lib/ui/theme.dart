import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/models.dart';

const museViolet = Color(0xFF7C3AED);

/// One colour, one icon and one word per type, the same on every screen.
extension TypeStyle on EntryType {
  String get word => switch (this) { EntryType.task => 'Task', EntryType.event => 'Event', EntryType.alarm => 'Alarm', EntryType.note => 'Note' };
  String get hint => switch (this) {
        EntryType.task => 'Something to do',
        EntryType.event => 'Something that happens at a time',
        EntryType.alarm => 'Rings until you stop it',
        EntryType.note => 'Something to remember',
      };
  IconData get icon => switch (this) { EntryType.task => Icons.check_circle_outline, EntryType.event => Icons.event, EntryType.alarm => Icons.alarm, EntryType.note => Icons.sticky_note_2_outlined };

  Color color(BuildContext context) => (Theme.of(context).extension<TypeColors>() ?? TypeColors.light).of[this]!;
}

/// Part of the theme, so that these fade with everything else.
class TypeColors extends ThemeExtension<TypeColors> {
  const TypeColors(this.of);
  final Map<EntryType, Color> of;

  static const light = TypeColors({EntryType.task: Color(0xFF1D5FD1), EntryType.event: Color(0xFF0B7A66), EntryType.alarm: Color(0xFFC2410C), EntryType.note: museViolet});
  static const dark = TypeColors({EntryType.task: Color(0xFF7DB2FF), EntryType.event: Color(0xFF4FD1B5), EntryType.alarm: Color(0xFFFF9D66), EntryType.note: Color(0xFFBFA3FF)});

  @override
  TypeColors copyWith({Map<EntryType, Color>? of}) => TypeColors(of ?? this.of);
  @override
  TypeColors lerp(TypeColors? other, double t) => other == null ? this : TypeColors({for (final type in EntryType.values) type: Color.lerp(of[type], other.of[type], t)!});
}

const themeFade = Duration(milliseconds: 500);
final museLight = museTheme(Brightness.light), museDark = museTheme(Brightness.dark);

ThemeData museTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: museViolet, brightness: brightness).copyWith(primary: dark ? const Color(0xFFBFA3FF) : museViolet, onPrimary: dark ? const Color(0xFF24104F) : Colors.white, surface: dark ? const Color(0xFF14131B) : const Color(0xFFFAF9FC), surfaceContainerLow: dark ? const Color(0xFF1D1B26) : Colors.white);
  return ThemeData(
    colorScheme: scheme,
    extensions: [dark ? TypeColors.dark : TypeColors.light],
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent, systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark), backgroundColor: scheme.surface, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: scheme.onSurface)),
    cardTheme: CardThemeData(elevation: 0, margin: EdgeInsets.zero, color: scheme.surfaceContainerLow, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .5)))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: scheme.surfaceContainerLow, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Semantics(
      header: true,
      child: Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 8), child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant))));
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.title, this.text, {super.key});
  final IconData icon;
  final String title, text;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
        child: Column(children: [
          Icon(icon, size: 44, color: scheme.outline),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4)),
        ]));
  }
}
