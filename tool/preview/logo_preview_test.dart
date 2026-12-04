// Renders the in-app brand mark to a transparent 1024px PNG. Used to refresh
// assets/branding/friendify_icon_1024.png and the Android launcher mipmaps.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/widgets/friendify_mark.dart';

import 'preview_harness.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  setUpAll(loadPreviewFonts);

  testWidgets('logo 1024', (tester) async {
    await capture(
      tester,
      child: const FriendifyMark(size: 512),
      outPath: '$outDir/friendify_icon_1024.png',
      logicalSize: const Size(512, 512),
    );
  });
}
