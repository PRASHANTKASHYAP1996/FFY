import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../repositories/social_repository.dart';
import '../shared/models/app_user_model.dart';
import '../shared/models/social_post_model.dart';
import '../shared/profile_basics.dart';
import 'post_detail_screen.dart';

/// What [me] and [other] share: languages, topics, and city or state.
/// Worked out on the phone from both profiles.
List<String> profileInCommon(AppUserModel me, AppUserModel other) {
  String norm(String s) => s.trim().toLowerCase();
  final out = <String>[];
  final myLangs = me.languages.map(norm).toSet();
  for (final l in other.languages) {
    if (l.trim().isNotEmpty && myLangs.contains(norm(l))) {
      out.add('Speaks ${l.trim()}');
    }
  }
  final myTopics = me.topics.map(norm).toSet();
  for (final t in other.topics) {
    if (t.trim().isNotEmpty && myTopics.contains(norm(t))) out.add(t.trim());
  }
  if (norm(me.city).isNotEmpty && norm(me.city) == norm(other.city)) {
    out.add('Also in ${other.city.trim()}');
  } else if (norm(me.state).isNotEmpty && norm(me.state) == norm(other.state)) {
    out.add('Also in ${other.state.trim()}');
  }
  return out.take(5).toList();
}

/// Green box: "In common with you" and small chips. Hidden when empty.
class ProfileInCommonCard extends StatelessWidget {
  const ProfileInCommonCard({super.key, required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('profile_in_common'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppPalette.blueTint,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'In common with you',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppPalette.blue,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in items)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppPalette.card,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    item,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppPalette.blue,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Two-column tiles: Age, Zodiac, I am a, Place, Speaks, Joined.
/// Only tiles with data are shown.
class ProfileFactsGrid extends StatelessWidget {
  const ProfileFactsGrid({super.key, required this.user});

  final AppUserModel user;

  static const List<String> _months = ProfileBasics.months;

  @override
  Widget build(BuildContext context) {
    final dob = ProfileBasics.parseStored(user.birthDate);
    final age =
        dob != null ? ProfileBasics.ageOn(dob, DateTime.now()) : user.publicAge;
    final place = [user.city.trim(), user.country.trim()]
        .where((e) => e.isNotEmpty)
        .join(', ');
    final langs = user.languages.where((l) => l.trim().isNotEmpty).join(', ');
    final joined = user.createdAt;
    final facts = <(IconData, String, String)>[
      if (age != null && age >= ProfileBasics.minimumAge)
        (Icons.cake_rounded, 'Age', '$age yrs'),
      if (user.zodiac.trim().isNotEmpty)
        (Icons.auto_awesome_rounded, 'Zodiac', user.zodiac.trim()),
      if (user.occupation.trim().isNotEmpty)
        (Icons.work_rounded, 'I am a', user.occupation.trim()),
      if (place.isNotEmpty) (Icons.location_on_outlined, 'Place', place),
      if (langs.isNotEmpty) (Icons.translate_rounded, 'Speaks', langs),
      if (joined != null)
        (
          Icons.event_available_rounded,
          'Joined',
          '${_months[joined.month - 1]} ${joined.year}'
        ),
    ];
    if (facts.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('profile_facts'),
      children: [
        for (var i = 0; i < facts.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(child: _tile(facts[i])),
                const SizedBox(width: 8),
                Expanded(
                  child: i + 1 < facts.length
                      ? _tile(facts[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tile((IconData, String, String) fact) {
    final (icon, label, value) = fact;
    return Semantics(
      label: '$label, $value',
      excludeSemantics: true,
      child: Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppPalette.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppPalette.border),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: AppPalette.blueTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: AppPalette.blue),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 11, color: AppPalette.textSecondary)),
                  // Shrinks long values like "Working professional" to fit.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Recent posts": their last 3 posts as square tiles. Hidden when none.
class ProfileRecentPosts extends StatefulWidget {
  const ProfileRecentPosts({super.key, required this.ownerId});

  final String ownerId;

  @override
  State<ProfileRecentPosts> createState() => _ProfileRecentPostsState();
}

class _ProfileRecentPostsState extends State<ProfileRecentPosts> {
  late final Stream<List<SocialPostModel>> _posts =
      SocialRepository.instance.watchUserPosts(widget.ownerId, limit: 3);

  static const List<Color> _tints = [
    AppPalette.blueTint,
    AppPalette.sand,
    AppPalette.lavender,
  ];

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SocialPostModel>>(
      stream: _posts,
      builder: (context, snap) {
        final posts = (snap.data ?? const <SocialPostModel>[]).take(3).toList();
        if (posts.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.xxl),
          child: Column(
            key: const ValueKey('profile_recent_posts'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recent posts', style: AppType.h2),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: i < posts.length
                          ? _tile(context, posts[i], _tints[i])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(BuildContext context, SocialPostModel post, Color tint) {
    final hasImage = post.imageURL.trim().isNotEmpty;
    final caption = post.caption.trim();
    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: tint,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PostDetailScreen(initialPost: post),
          )),
          child: Semantics(
            button: true,
            label: caption.isEmpty ? 'Open post' : 'Post: $caption',
            excludeSemantics: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasImage)
                  Image.network(
                    post.imageURL.trim(),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                if (!hasImage && caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        caption,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.25,
                          fontWeight: FontWeight.w500,
                          color: AppPalette.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
