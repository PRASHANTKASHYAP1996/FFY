import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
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
          color: AppPalette.pageBg,
          borderRadius: BorderRadius.circular(14),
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

/// Soft green band behind the top of a profile.
class ProfileBand extends StatelessWidget {
  const ProfileBand({super.key, this.height = 190});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height + MediaQuery.paddingOf(context).top,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5E9E8F), Color(0xFFA9CFC3), AppPalette.pageBg],
          stops: [0, 0.6, 1],
        ),
      ),
    );
  }
}

/// Header card: photo over the top edge, name, details line, pills,
/// stats and the main buttons.
class ProfileHeaderCard extends StatelessWidget {
  const ProfileHeaderCard({
    super.key,
    required this.avatar,
    required this.name,
    required this.details,
    required this.pills,
    required this.stats,
    required this.actions,
  });

  /// Round photo, about 96 wide.
  final Widget avatar;
  final String name;
  final String details;
  final List<Widget> pills;
  final List<(String, String)> stats;
  final Widget actions;

  static const double _avatarSize = 104;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          margin: const EdgeInsets.only(top: _avatarSize / 2),
          padding: const EdgeInsets.fromLTRB(16, _avatarSize / 2 + 10, 16, 16),
          decoration: AppPalette.elevatedCardDecoration(radius: AppRadius.hero),
          child: Column(
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppType.h1.copyWith(fontSize: 24),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  details,
                  key: const ValueKey('profile_details_line'),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: AppType.bodySmall
                      .copyWith(color: AppPalette.textSecondary),
                ),
              ],
              if (pills.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: pills,
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0)
                      Container(
                          width: 1, height: 32, color: AppPalette.divider),
                    Expanded(
                      child: Column(
                        children: [
                          Text(stats[i].$1,
                              style: AppType.numeral.copyWith(fontSize: 20)),
                          const SizedBox(height: 2),
                          Text(stats[i].$2, style: AppType.caption),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              actions,
            ],
          ),
        ),
        Container(
          width: _avatarSize,
          height: _avatarSize,
          padding: const EdgeInsets.all(4),
          decoration: const BoxDecoration(
            color: AppPalette.card,
            shape: BoxShape.circle,
            boxShadow: AppPalette.cardShadow,
          ),
          child: ClipOval(child: avatar),
        ),
      ],
    );
  }
}

/// Small rounded pill with a coloured dot or icon, for the header.
class ProfilePill extends StatelessWidget {
  const ProfilePill(
      {super.key, required this.text, required this.color, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppPalette.pageBg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppPalette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 15, color: color)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppPalette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// White section card with a title and optional action on the right.
class ProfileSection extends StatelessWidget {
  const ProfileSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppSpace.md),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child:
                        Text(title, style: AppType.h2.copyWith(fontSize: 18)),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// About card: bio, then "Basic info" tiles.
class ProfileAboutSection extends StatelessWidget {
  const ProfileAboutSection({super.key, required this.user, required this.bio});

  final AppUserModel user;
  final String bio;

  @override
  Widget build(BuildContext context) {
    final facts = ProfileFactsGrid(user: user);
    return ProfileSection(
      key: const ValueKey('profile_about'),
      title: 'About',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bio.trim().isNotEmpty) ...[
            Text(bio,
                style: AppType.body.copyWith(color: AppPalette.textSecondary)),
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppPalette.divider),
            const SizedBox(height: 12),
          ],
          const Text('Basic info',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.textPrimary)),
          const SizedBox(height: 10),
          facts,
        ],
      ),
    );
  }
}

/// Talks about (topics) and Languages.
class ProfileInterestsSection extends StatelessWidget {
  const ProfileInterestsSection(
      {super.key, required this.topics, required this.languages});

  final List<String> topics;
  final List<String> languages;

  Widget _chips(List<String> items, {required bool soft}) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: soft ? AppPalette.pageBg : AppPalette.blueTint,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: soft ? Border.all(color: AppPalette.border) : null,
            ),
            child: Text(
              t,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: soft ? AppPalette.textPrimary : AppPalette.blue,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = topics.where((e) => e.trim().isNotEmpty).toList();
    final l = languages.where((e) => e.trim().isNotEmpty).toList();
    if (t.isEmpty && l.isEmpty) return const SizedBox.shrink();
    return ProfileSection(
      key: const ValueKey('profile_interests'),
      title: 'Talks about',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (t.isNotEmpty) _chips(t, soft: false),
          if (l.isNotEmpty) ...[
            if (t.isNotEmpty) const SizedBox(height: 14),
            const Text('Languages',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.textPrimary)),
            const SizedBox(height: 8),
            _chips(l, soft: true),
          ],
        ],
      ),
    );
  }
}

/// Posts shown on a profile (stories left out), newest first.
List<SocialPostModel> profilePosts(List<SocialPostModel>? all) =>
    (all ?? const <SocialPostModel>[]).where((p) => !p.isStory).toList();

/// "Posts · N" card with a 3-column grid of the latest 6 posts.
class ProfilePostsSection extends StatelessWidget {
  const ProfilePostsSection({
    super.key,
    required this.posts,
    required this.ownerName,
    this.onNew,
  });

  final List<SocialPostModel> posts;
  final String ownerName;

  /// Your own profile: shows "+ New".
  final VoidCallback? onNew;

  static const List<Color> _tints = [
    AppPalette.blueTint,
    AppPalette.sand,
    AppPalette.lavender,
    Color(0xFFE2ECF6),
    Color(0xFFF6E4E8),
    Color(0xFFECF0DC),
  ];

  @override
  Widget build(BuildContext context) {
    return ProfileSection(
      key: const ValueKey('profile_posts'),
      title: posts.isEmpty ? 'Posts' : 'Posts  \u00B7  ${posts.length}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onNew != null)
            TextButton.icon(
              key: const ValueKey('profile_new_post'),
              onPressed: onNew,
              style: TextButton.styleFrom(
                backgroundColor: AppPalette.blueTint,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New'),
            ),
          if (posts.length > 6)
            TextButton(
              key: const ValueKey('profile_posts_see_all'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      ProfileAllPostsScreen(posts: posts, ownerName: ownerName),
                ),
              ),
              child: const Text('See all'),
            ),
        ],
      ),
      child: posts.isEmpty
          ? (onNew != null
              ? _OwnPostsPlaceholder(onNew: onNew!)
              : _OtherPostsPlaceholder(ownerName: ownerName))
          : ProfilePostsGrid(posts: posts.take(6).toList(), tints: _tints),
    );
  }
}

/// Square post tiles, 3 per row: photo, or caption on a soft colour.
class ProfilePostsGrid extends StatelessWidget {
  const ProfilePostsGrid({super.key, required this.posts, required this.tints});

  final List<SocialPostModel> posts;
  final List<Color> tints;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var start = 0; start < posts.length; start += 3)
          Padding(
            padding: EdgeInsets.only(top: start == 0 ? 0 : 8),
            child: Row(
              children: [
                for (var k = 0; k < 3; k++) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(
                    child: start + k < posts.length
                        ? _tile(context, posts[start + k],
                            tints[(start + k) % tints.length])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
      ],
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
                if (post.likeCount > 0)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.favorite_rounded,
                              size: 11, color: AppPalette.rose),
                          const SizedBox(width: 3),
                          Text('${post.likeCount}',
                              style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.textPrimary)),
                        ],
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

/// All of someone's posts in a grid.
class ProfileAllPostsScreen extends StatelessWidget {
  const ProfileAllPostsScreen(
      {super.key, required this.posts, required this.ownerName});

  final List<SocialPostModel> posts;
  final String ownerName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.pageBg,
      appBar: AppBar(
        backgroundColor: AppPalette.pageBg,
        scrolledUnderElevation: 0,
        title: Text(ownerName.isEmpty ? 'Posts' : '$ownerName\'s posts'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ProfilePostsGrid(posts: posts, tints: ProfilePostsSection._tints),
        ],
      ),
    );
  }
}

/// Profile strength bar with chips for what is missing. Hidden at 100%.
class ProfileStrengthCard extends StatelessWidget {
  const ProfileStrengthCard({
    super.key,
    required this.percent,
    required this.missing,
    required this.onTapMissing,
  });

  final int percent;
  final List<String> missing;
  final VoidCallback onTapMissing;

  @override
  Widget build(BuildContext context) {
    if (percent >= 100 || missing.isEmpty) return const SizedBox.shrink();
    return ProfileSection(
      key: const ValueKey('profile_strength'),
      title: 'Profile strength',
      trailing: Text('$percent%',
          style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppPalette.blue)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent / 100,
              minHeight: 6,
              color: AppPalette.blue,
              backgroundColor: AppPalette.divider,
            ),
          ),
          const SizedBox(height: 10),
          const Text('Add these to be shown to more people:',
              style: AppType.bodySmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              for (final m in missing)
                ActionChip(
                  label: Text('+ $m'),
                  onPressed: onTapMissing,
                  backgroundColor: AppPalette.pageBg,
                  side: const BorderSide(color: AppPalette.border),
                  labelStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.blue),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Soft row with a round icon, a title and a short line.
class ProfileEmptyNote extends StatelessWidget {
  const ProfileEmptyNote({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor = AppPalette.blue,
    this.iconBackground = AppPalette.blueTint,
    this.background = AppPalette.pageBg,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color iconColor;
  final Color iconBackground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration:
                BoxDecoration(color: iconBackground, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppType.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed rounded border.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(14)));
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}

/// Your profile with no posts: "Add first post" plus two guide tiles.
class _OwnPostsPlaceholder extends StatelessWidget {
  const _OwnPostsPlaceholder({required this.onNew});

  final VoidCallback onNew;

  Widget _tile({
    required Key key,
    required IconData icon,
    required String label,
    required bool main,
  }) {
    return Expanded(
      child: AspectRatio(
        aspectRatio: 1,
        child: CustomPaint(
          foregroundPainter: _DashedBorderPainter(
            main ? AppPalette.blue.withValues(alpha: 0.45) : AppPalette.border,
          ),
          child: Material(
            color: main ? AppPalette.blueTint : AppPalette.pageBg,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: key,
              onTap: onNew,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (main)
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                            color: AppPalette.blue, shape: BoxShape.circle),
                        child: Icon(icon, color: Colors.white, size: 24),
                      )
                    else
                      Icon(icon, color: AppPalette.textMuted, size: 28),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        fontWeight: main ? FontWeight.w600 : FontWeight.w500,
                        color:
                            main ? AppPalette.blue : AppPalette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('profile_posts_empty_own'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _tile(
              key: const ValueKey('profile_add_first_post'),
              icon: Icons.add_rounded,
              label: 'Add first post',
              main: true,
            ),
            const SizedBox(width: 8),
            _tile(
              key: const ValueKey('profile_post_photo_hint'),
              icon: Icons.image_outlined,
              label: 'Share a photo',
              main: false,
            ),
            const SizedBox(width: 8),
            _tile(
              key: const ValueKey('profile_post_thought_hint'),
              icon: Icons.format_quote_rounded,
              label: 'Write a thought',
              main: false,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Profiles with posts get more followers.',
            style: AppType.bodySmall),
      ],
    );
  }
}

/// Someone else's profile with no posts: faded tiles with a note.
class _OtherPostsPlaceholder extends StatelessWidget {
  const _OtherPostsPlaceholder({required this.ownerName});

  final String ownerName;

  Widget _ghost() {
    return Expanded(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          decoration: BoxDecoration(
            color: AppPalette.pageBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: 0.8,
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: AppPalette.divider,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: 0.55,
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: AppPalette.divider,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final who = ownerName.trim().isEmpty ? 'They' : ownerName.trim();
    return Column(
      key: const ValueKey('profile_posts_empty_other'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            ExcludeSemantics(
              child: Row(
                children: [
                  _ghost(),
                  const SizedBox(width: 8),
                  _ghost(),
                  const SizedBox(width: 8),
                  _ghost(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                decoration: BoxDecoration(
                  color: AppPalette.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppPalette.border),
                  boxShadow: AppPalette.cardShadow,
                ),
                child: const ProfileEmptyNote(
                  icon: Icons.add_photo_alternate_outlined,
                  title: 'No posts yet',
                  subtitle: 'Follow to see them first',
                  background: Colors.transparent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('$who hasn\u2019t shared anything yet.', style: AppType.bodySmall),
      ],
    );
  }
}
