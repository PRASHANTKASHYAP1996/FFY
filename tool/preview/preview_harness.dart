// Dev-only screen preview harness. Renders a widget to a PNG so a screen can be
// reviewed without a connected device. Not part of the app or the test suite:
// run a preview with `flutter test tool/preview/<name>_preview_test.dart`.
//
// Previews load the same bundled Poppins files the app ships, so type is
// rendered as it will appear on a device.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/core/theme/app_palette.dart';
import 'package:friendify/app.dart' show rootNavigatorKey;

const String previewFontFamily = 'Poppins';

Future<void> loadPreviewFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      r'C:\flutter_windows_3.41.4-stable\flutter';
  final dir = '$flutterRoot/bin/cache/artifacts/material_fonts';

  Future<ByteData> read(String name) async {
    final bytes = await File('$dir/$name').readAsBytes();
    return ByteData.view(bytes.buffer);
  }

  final text = FontLoader(previewFontFamily);
  for (final file in const [
    'Poppins-Regular.ttf',
    'Poppins-Medium.ttf',
    'Poppins-SemiBold.ttf',
    'Poppins-Bold.ttf',
  ]) {
    final bytes = await File('assets/fonts/$file').readAsBytes();
    text.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  }
  await text.load();

  final icons = FontLoader('MaterialIcons')
    ..addFont(read('materialicons-regular.otf'));
  await icons.load();
}

/// Mirrors the production theme closely enough for layout review.
ThemeData previewTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppPalette.blue,
    brightness: Brightness.light,
    surface: AppPalette.card,
    onSurface: AppPalette.textPrimary,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppPalette.pageBg,
    fontFamily: previewFontFamily,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        backgroundColor: AppPalette.blue,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: previewFontFamily,
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.feedBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      labelStyle: const TextStyle(
        color: AppPalette.textSecondary,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(
        color: AppPalette.textMuted,
        fontWeight: FontWeight.w500,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppPalette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppPalette.blue, width: 1.4),
      ),
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: AppPalette.card,
      foregroundColor: AppPalette.textPrimary,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: previewFontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: AppPalette.textPrimary,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      dense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      iconColor: AppPalette.textSecondary,
    ),
  );
}

/// Pumps [child] at a phone-sized viewport and writes a PNG to [outPath].
Future<void> capture(
  WidgetTester tester, {
  required Widget child,
  required String outPath,
  Size logicalSize = const Size(390, 844),
  double pixelRatio = 2.0,
  Future<void> Function(WidgetTester tester)? afterPump,
}) async {
  // Stress mode: PREVIEW_SMALL=1 renders on a 360x640 phone and
  // PREVIEW_TEXT_SCALE (e.g. 1.3) mimics a large system font.
  if (Platform.environment['PREVIEW_SMALL'] == '1') {
    logicalSize = Size(360, logicalSize.height * 640 / 844);
  }
  final textScale =
      double.tryParse(Platform.environment['PREVIEW_TEXT_SCALE'] ?? '');
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  tester.view.physicalSize = logicalSize * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);

  // flutter_test paints shadows as solid slabs by default; previews need the
  // real blurred shadows.
  debugDisableShadows = false;

  final photo = previewNetworkPhoto;
  if (photo != null) HttpOverrides.global = _PhotoHttpOverrides(photo);

  // Accessibility mode: PREVIEW_A11Y=1 also writes <name>.a11y.txt with the
  // results of Flutter's tap-size, label and text-contrast checks.
  final a11y = Platform.environment['PREVIEW_A11Y'] == '1';
  final semantics = a11y ? tester.ensureSemantics() : null;

  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        debugShowCheckedModeBanner: false,
        theme: previewTheme(),
        home: child,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  if (afterPump != null) await afterPump(tester);

  // Decode any asset images before the frame is captured.
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = element.widget as Image;
      // Network images load only when a sample photo is installed.
      if (image.image is! AssetBundleImageProvider &&
          previewNetworkPhoto == null) {
        continue;
      }
      try {
        await precacheImage(image.image, element);
      } catch (_) {}
    }
  });
  await tester.pump(const Duration(milliseconds: 100));

  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(outPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
  });

  if (a11y) {
    final report = StringBuffer();
    for (final (name, guideline) in <(String, AccessibilityGuideline)>[
      ('TAP SIZE', androidTapTargetGuideline),
      ('LABELS', labeledTapTargetGuideline),
      ('CONTRAST', textContrastGuideline),
    ]) {
      final result = await guideline.evaluate(tester);
      report.writeln('== $name: ${result.passed ? 'ok' : 'FAIL'}');
      if (!result.passed) report.writeln(result.reason);
    }
    await tester.runAsync(() => File(outPath.replaceAll('.png', '.a11y.txt'))
        .writeAsString(report.toString()));
    semantics!.dispose();
  }

  // Restore before the framework verifies debug invariants.
  debugDisableShadows = true;
}

/// When set, every network image in a preview resolves to these bytes, so
/// photo-led layouts can be reviewed without a network.
Uint8List? previewNetworkPhoto;

class _PhotoHttpOverrides extends HttpOverrides {
  _PhotoHttpOverrides(this.bytes);
  final Uint8List bytes;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _PhotoClient(bytes);
}

class _PhotoClient implements HttpClient {
  _PhotoClient(this.bytes);
  final Uint8List bytes;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PhotoRequest(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoRequest implements HttpClientRequest {
  _PhotoRequest(this.bytes);
  final Uint8List bytes;

  @override
  final HttpHeaders headers = _PhotoHeaders();

  @override
  Future<HttpClientResponse> close() async => _PhotoResponse(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  _PhotoResponse(this.bytes);
  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(bytes).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
