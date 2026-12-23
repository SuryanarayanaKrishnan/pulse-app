// A tiny film for tests only: three short chapters on placeholder scenes,
// plus a host that sets the system accessibility settings a test needs.
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/film/film_chapter.dart';
import 'package:pulse/features/film/film_kit.dart';

/// Each demo chapter plays for this long.
const demoChapterLength = Duration(seconds: 4);

/// What each demo scene was last built with, by chapter id.
final demoSceneLog = <String, ({double progress, bool settled})>{};

/// Titles, captions and descriptions of the demo film, in order.
const demoTitles = ['Payments arrive', 'Cards in one place', 'Your number'];
const demoCaptions = [
  'Bank texts and receipts become payments by themselves.',
  'Every card, its limit and its due date together.',
  'What is safe to spend today, after bills.',
];
const demoDescriptions = [
  'Three payments slide into a list.',
  'Two cards stack on top of each other.',
  'A large figure counts down to its final value.',
];

/// The demo film. [length] overrides each chapter's duration.
List<FilmChapter> demoFilm({
  int count = 3,
  Duration length = demoChapterLength,
}) => [
  for (var i = 0; i < count; i++)
    FilmChapter(
      id: 'demo_$i',
      title: demoTitles[i % demoTitles.length],
      caption: demoCaptions[i % demoCaptions.length],
      description: demoDescriptions[i % demoDescriptions.length],
      duration: length,
      scene: (context, progress, settled) {
        demoSceneLog['demo_$i'] = (progress: progress.value, settled: settled);
        return FilmPlaceholderScene(
          progress: progress,
          settled: settled,
          icon: Icons.receipt_long_outlined,
          label: 'Demo $i',
        );
      },
    ),
];

// One theme object for every pump: a fresh ThemeData would start the app's
// AnimatedTheme, which is not what these tests look at.
final _light = PulseTheme.light;
final _dark = PulseTheme.dark;

/// A phone-sized test screen with the system settings under test.
Widget filmHost(
  Widget child, {
  bool reduceMotion = false,
  bool screenReader = false,
  double textScale = 1,
  ThemeMode mode = ThemeMode.light,
  TextDirection direction = TextDirection.ltr,
}) {
  PulseTheme.useGoogleFonts = false;
  return MaterialApp(
    theme: _light,
    darkTheme: _dark,
    themeMode: mode,
    builder: (context, nav) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduceMotion,
        accessibleNavigation: screenReader,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Directionality(textDirection: direction, child: nav!),
    ),
    home: Scaffold(body: SafeArea(child: child)),
  );
}
