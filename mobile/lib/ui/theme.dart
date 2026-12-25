import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/models.dart';
import 'bird.dart';

/// Hummingbird. Green is where you are and what comes next; ruby only means
/// late or ringing. Everything you tap is a leaf: round, with one tight corner.
const museGreen = Color(0xFF0C5A45), museRuby = Color(0xFFD3124A);

BorderRadius leaf(double round, [double? tight]) => BorderRadius.circular(round).copyWith(bottomLeft: Radius.circular(tight ?? round * .3));
RoundedRectangleBorder leafShape(double round, {double? tight, BorderSide side = BorderSide.none}) => RoundedRectangleBorder(borderRadius: leaf(round, tight), side: side);

/// One word and one icon per type, the same on every screen.
extension TypeStyle on EntryType {
  String get word => switch (this) { EntryType.task => 'Task', EntryType.event => 'Event', EntryType.alarm => 'Alarm', EntryType.note => 'Note' };
  String get hint => switch (this) {
        EntryType.task => 'Something to do',
        EntryType.event => 'Something that happens at a time',
        EntryType.alarm => 'Rings until you stop it',
        EntryType.note => 'Something to remember',
      };
}

/// The green at the top of Today. Part of the theme, so that it fades with everything else.
class Sky extends ThemeExtension<Sky> {
  const Sky(this.color, this.dim);
  final Color color, dim; // dim: the quieter text on it
  static const light = Sky(museGreen, Color(0xFFBFE3D2)), dark = Sky(Color(0xFF104C3C), Color(0xFFA9D4C1));
  static Sky of(BuildContext context) => Theme.of(context).extension<Sky>() ?? light;

  @override
  Sky copyWith({Color? color, Color? dim}) => Sky(color ?? this.color, dim ?? this.dim);
  @override
  Sky lerp(Sky? other, double t) => other == null ? this : Sky(Color.lerp(color, other.color, t)!, Color.lerp(dim, other.dim, t)!);
}

const themeFade = Duration(milliseconds: 500);
final museLight = museTheme(Brightness.light), museDark = museTheme(Brightness.dark);

ThemeData museTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  Color c(int light, int night) => Color(dark ? night : light);
  final page = c(0xFFFFFFFF, 0xFF0A1512), text = c(0xFF10231D, 0xFFEDF6F1), quiet = c(0xFF56695F, 0xFF9BB1A8), line = c(0xFFDDE7E2, 0xFF20332D), soft = c(0xFFE6F3EC, 0xFF16302A), key = c(0xFF0C5A45, 0xFF6FDCA0), onKey = c(0xFFFFFFFF, 0xFF0A1512), ruby = c(0xFFD3124A, 0xFFFF6289);
  final scheme = ColorScheme.fromSeed(seedColor: museGreen, brightness: brightness).copyWith(
    primary: key, onPrimary: onKey, primaryContainer: soft, onPrimaryContainer: text, secondary: key, onSecondary: onKey, secondaryContainer: soft, onSecondaryContainer: text, tertiary: key, onTertiary: onKey, tertiaryContainer: soft, onTertiaryContainer: text,
    error: ruby, onError: c(0xFFFFFFFF, 0xFF22030D), surface: page, onSurface: text, onSurfaceVariant: quiet, outline: quiet, outlineVariant: line, surfaceTint: Colors.transparent,
    surfaceContainerLowest: page, surfaceContainerLow: page, surfaceContainer: page, surfaceContainerHigh: c(0xFFF4FAF7, 0xFF10211C), surfaceContainerHighest: soft, inverseSurface: c(0xFF10231D, 0xFFDDEEE5), onInverseSurface: c(0xFFEDF6F1, 0xFF10231D), inversePrimary: c(0xFF6FDCA0, 0xFF0C5A45),
  );
  final button = leafShape(27, tight: 9), field = UnderlineInputBorder(borderRadius: leaf(24, 7), borderSide: BorderSide.none);
  const strong = TextStyle(fontFamily: 'Muse', fontSize: 18, fontWeight: FontWeight.w700);
  return ThemeData(
    colorScheme: scheme, fontFamily: 'Muse', scaffoldBackgroundColor: page,
    extensions: [dark ? Sky.dark : Sky.light],
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(systemOverlayStyle: bars(brightness), backgroundColor: page, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontFamily: 'Muse', fontSize: 28, letterSpacing: -.8, fontWeight: FontWeight.w700, color: text)),
    listTileTheme: ListTileThemeData(contentPadding: const EdgeInsets.symmetric(horizontal: 2), titleTextStyle: TextStyle(fontFamily: 'Muse', fontSize: 17, fontWeight: FontWeight.w600, color: text), subtitleTextStyle: TextStyle(fontFamily: 'Muse', fontSize: 15, height: 1.3, color: quiet)),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: soft, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14), border: field, enabledBorder: field, focusedBorder: field, hintStyle: TextStyle(color: quiet), labelStyle: TextStyle(color: quiet)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: button, textStyle: strong)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: button, side: BorderSide(color: key, width: 2), textStyle: strong.copyWith(fontSize: 17))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: leafShape(18, tight: 6), textStyle: strong.copyWith(fontSize: 17, fontWeight: FontWeight.w600))),
    segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(shape: button, side: BorderSide(color: line, width: 1), selectedBackgroundColor: key, selectedForegroundColor: onKey, textStyle: strong.copyWith(fontSize: 16, fontWeight: FontWeight.w600))),
    chipTheme: ChipThemeData(
      shape: leafShape(18, tight: 6), side: BorderSide.none, showCheckmark: false, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      color: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? key : soft),
      labelStyle: TextStyle(fontFamily: 'Muse', fontSize: 16, fontWeight: FontWeight.w600, color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? onKey : text)),
    ),
    switchTheme: SwitchThemeData(trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? key : quiet)),
    dialogTheme: DialogThemeData(backgroundColor: page, shape: leafShape(28, tight: 9), titleTextStyle: TextStyle(fontFamily: 'Muse', fontSize: 24, letterSpacing: -.4, fontWeight: FontWeight.w700, color: text)),
    datePickerTheme: DatePickerThemeData(backgroundColor: page, shape: leafShape(28, tight: 9), dayShape: WidgetStatePropertyAll(leafShape(20, tight: 7))),
    timePickerTheme: TimePickerThemeData(backgroundColor: page, shape: leafShape(28, tight: 9), hourMinuteShape: leafShape(24, tight: 7)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: page, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: leafShape(24, tight: 7), contentTextStyle: TextStyle(fontFamily: 'Muse', fontSize: 16, color: c(0xFFEDF6F1, 0xFF10231D))),
  );
}

/// Dark or light clock and battery at the top of the screen.
SystemUiOverlayStyle bars(Brightness brightness, {bool onSky = false}) {
  final dark = brightness == Brightness.dark;
  return (dark || onSky ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent, systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark);
}

/// The big name at the top of a screen.
class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.actions = const []});
  final Widget title;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 8, 6),
        child: Row(children: [
          Expanded(child: DefaultTextStyle.merge(maxLines: 1, style: TextStyle(fontFamily: 'Muse', fontSize: 32, height: 1.1, letterSpacing: -1, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface), child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: Semantics(header: true, child: title))))),
          ...actions,
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
      header: true, container: true,
      child: Padding(padding: const EdgeInsets.fromLTRB(0, 22, 0, 4), child: Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary))));
}

/// Rows with a line under each, instead of a box around them.
class Lines extends StatelessWidget {
  const Lines(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(type: MaterialType.transparency, child: Column(children: [for (final c in children) ...[c, const Divider()]]));
}

/// The box that finishes a task.
class LeafCheck extends StatelessWidget {
  const LeafCheck(this.done, {super.key, required this.onPressed});
  final bool done;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: done ? 'Mark as not done' : 'Mark as done', onPressed: onPressed,
      icon: AnimatedContainer(
        duration: const Duration(milliseconds: 180), width: 26, height: 26,
        decoration: BoxDecoration(color: done ? scheme.primary : scheme.primary.withValues(alpha: 0), borderRadius: leaf(13, 5), border: Border.all(color: scheme.primary, width: 2)),
        child: done ? Icon(Icons.check_rounded, size: 19, color: scheme.surface) : null,
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.pose, this.title, this.text, {super.key});
  final BirdPose pose;
  final String title, text;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Bird.onPage(context, pose, width: 230)),
          const SizedBox(height: 20),
          Text(title, style: const TextStyle(fontSize: 27, height: 1.1, letterSpacing: -.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(text, style: TextStyle(fontSize: 17, color: scheme.onSurfaceVariant, height: 1.4)),
        ]));
  }
}
