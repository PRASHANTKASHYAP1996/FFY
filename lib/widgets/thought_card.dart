import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';

/// How a text-only post ("a thought") is shown in place of a photo.
class ThoughtCard extends StatelessWidget {
  const ThoughtCard({
    super.key,
    required this.text,
    required this.ownerName,
    this.aspectRatio = 4 / 3,
  });

  final String text;
  final String ownerName;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final name = ownerName.trim();
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        color: AppPalette.blueTint,
        padding: const EdgeInsets.fromLTRB(28, 18, 28, 18),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Text(
                '\u201c',
                style: TextStyle(
                  fontSize: 64,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.blue.withValues(alpha: 0.28),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppPalette.blue,
                      fontSize: 21,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'A thought from $name',
                      style: const TextStyle(
                        color: AppPalette.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
