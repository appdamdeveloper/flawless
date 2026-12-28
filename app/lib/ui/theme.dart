import 'package:material_ui/material_ui.dart';

const _blue = Color(0xFF2A8CFF);
const _violet = Color(0xFF8A4DFF);
const _night = Color(0xFF1C1A30);
const _card = Color(0xFF28254A);

/// The logo's colors, for the few things that must stand out.
const flawlessGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [_blue, _violet],
);

ThemeData flawlessTheme(Brightness brightness) {
  final colors = ColorScheme.fromSeed(seedColor: _violet, brightness: brightness)
      .copyWith(
        primary: const Color(0xFF9B7BFF),
        onPrimary: const Color(0xFF14102A),
        secondaryContainer: const Color(0xFF37336A),
        onSecondaryContainer: const Color(0xFFF1EEFF),
        tertiary: const Color(0xFFFF8FB8),
        surface: _night,
        surfaceContainerLowest: _card,
        surfaceContainerHigh: _card,
        outlineVariant: const Color(0xFF454170),
      );
  const pill = StadiumBorder();
  const size = Size(64, 52);
  const label = TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w500);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    colorScheme: colors,
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: pill,
        minimumSize: size,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        minimumSize: size,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: pill, textStyle: label),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surface,
      border: border(colors.outlineVariant),
      enabledBorder: border(colors.outlineVariant),
      focusedBorder: border(colors.primary, 2),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: _card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearMinHeight: 10,
      borderRadius: BorderRadius.circular(10),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}

/// A big square button: an icon over its name. It sinks a little under the
/// finger.
class ActionTile extends StatefulWidget {
  const ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Painted with the logo's colors.
  final bool highlight;

  @override
  State<ActionTile> createState() => _ActionTileState();
}

class _ActionTileState extends State<ActionTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(22);
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: AnimatedScale(
        scale: _down ? .95 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedOpacity(
          opacity: enabled ? 1 : .4,
          duration: const Duration(milliseconds: 250),
          child: Material(
            color: Colors.transparent,
            child: Ink(
              height: 112,
              decoration: BoxDecoration(
                gradient: widget.highlight ? flawlessGradient : null,
                color: widget.highlight ? null : colors.secondaryContainer,
                borderRadius: radius,
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: widget.onPressed,
                onHighlightChanged: (down) => setState(() => _down = down),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(widget.icon, size: 32, color: Colors.white),
                      const SizedBox(height: 10),
                      Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The logo and the name, for the app bar.
class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/logo.png', width: 36, height: 36),
        const SizedBox(width: 10),
        Image.asset('assets/wordmark.png', height: 26, semanticLabel: 'Flawless'),
      ],
    );
  }
}

/// A rounded card that rises into place when it first shows.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, t, card) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: card),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// Fades and slides to the new child. Give each state its own key.
class Swap extends StatelessWidget {
  const Swap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .03),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
