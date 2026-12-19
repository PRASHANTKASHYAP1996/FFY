import '../../shared/profile_basics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_palette.dart';
import '../../repositories/call_repository.dart';
import '../../repositories/history_repository.dart';
import '../../repositories/social_repository.dart';
import '../../repositories/user_repository.dart';
import '../../shared/chat_unread.dart';
import '../../shared/discover_ranking.dart';
import '../../shared/level_utils.dart';
import '../../shared/people_match.dart';
import '../../shared/relative_time.dart';
import '../../shared/models/app_user_model.dart';
import '../../shared/models/social_post_model.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../widgets/friendify_mark.dart';
import '../../widgets/ui/app_ui.dart';
import '../call_history_screen.dart';
import '../chat_conversation_screen.dart';
import '../help_support_screen.dart';
import '../listener_profile_screen.dart';
import '../notifications_center_screen.dart';
import '../post_detail_screen.dart';
import '../profile_screen.dart';
import '../wallet_details_screen.dart';
import 'call_setup_screen.dart';
import 'saved_listeners_screen.dart';
import 'settings_screen.dart';
import '../../shared/wallet_amount_formatter.dart';

/// The app's main shell: a 5-tab IndexedStack (Discover, Chats, Call center,
/// Feed, Me) on the light-blue theme. Reached via MainShellScreen once the
/// user is signed in.
class RedesignShell extends StatefulWidget {
  const RedesignShell({super.key});

  static final ValueNotifier<int> _tabRequest = ValueNotifier<int>(-1);

  /// Closes any screens pushed on top of the shell and opens Explore.
  static void showExplore(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _tabRequest.value = -1;
    _tabRequest.value = 1;
  }

  @override
  State<RedesignShell> createState() => _RedesignShellState();
}

class _RedesignShellState extends State<RedesignShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    RedesignShell._tabRequest.addListener(_onTabRequest);
  }

  @override
  void dispose() {
    RedesignShell._tabRequest.removeListener(_onTabRequest);
    super.dispose();
  }

  void _onTabRequest() {
    final tab = RedesignShell._tabRequest.value;
    if (tab >= 0 && mounted) setState(() => _index = tab);
  }

  // Built each frame so _FeedPage can carry a tab-switch callback. IndexedStack
  // keeps each child's State alive (same runtime type per slot), so rebuilding
  // the list does not reset any tab.
  // New nav direction: Home · Explore · Talk · Chats · You.
  // (Home = the social feed, Explore = people discovery, Talk = the call hub.)
  List<Widget> get _pages => <Widget>[
        _FeedPage(onGoToExplore: () => setState(() => _index = 1)),
        const _DiscoverPage(),
        const _CallPage(),
        const _ChatsPage(),
        const _MePage(),
      ];

  final Stream<List<Map<String, dynamic>>> _sessions =
      CallRepository.instance.watchCurrentUserChatSessions();
  final String _myUid = UserRepository.instance.myUidOrNull ?? '';

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppPalette.overlayLight,
      child: Scaffold(
        backgroundColor: AppPalette.pageBg,
        body: IndexedStack(index: _index, children: _pages),
        bottomNavigationBar: StreamBuilder<List<Map<String, dynamic>>>(
          stream: _sessions,
          builder: (context, snap) => _BottomNav(
            index: _index,
            onTap: (i) => setState(() => _index = i),
            chatsUnread: ChatUnread.conversationsWithUnread(
              snap.data ?? const <Map<String, dynamic>>[],
              _myUid,
            ),
          ),
        ),
      ),
    );
  }
}

/// Jade "Go to Explore" button used by empty states.
class GoToExploreButton extends StatelessWidget {
  const GoToExploreButton({super.key, this.label = 'Go to Explore'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('go_to_explore'),
      onPressed: () => RedesignShell.showExplore(context),
      style: FilledButton.styleFrom(
        backgroundColor: AppPalette.blue,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.explore_rounded, size: 18),
      label: Text(
        label,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.index,
    required this.onTap,
    this.chatsUnread = 0,
  });

  final int index;
  final ValueChanged<int> onTap;
  final int chatsUnread;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppPalette.card,
        border: Border(top: BorderSide(color: AppPalette.divider, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              _navItem(0, Icons.home_outlined, 'Home'),
              _navItem(1, Icons.explore_outlined, 'Explore'),
              _navItem(2, Icons.call_outlined, 'Talk'),
              _navItem(3, Icons.chat_bubble_outline_rounded, 'Chats',
                  badge: chatsUnread),
              _navItem(4, Icons.person_outline_rounded, 'You'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int i, IconData icon, String label, {int badge = 0}) {
    final selected = index == i;
    final color = selected ? AppPalette.blue : AppPalette.textMuted;
    return Expanded(
      child: InkWell(
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 23, color: color),
                if (badge > 0)
                  Positioned(
                    right: -8,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 15),
                      decoration: BoxDecoration(
                        color: AppPalette.rose,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        badge > 99 ? '99+' : '$badge',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Discover (front door)
// ---------------------------------------------------------------------------

String _initialsFromName(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  // One word = one letter, matching avatars elsewhere in the app.
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

/// Explore filter chips, matching the prototype (For you / Mutuals / Hindi /
/// Rising).
enum _ExploreFilter { forYou, mutuals, hindi, rising }

const Map<_ExploreFilter, String> _exploreFilterLabels =
    <_ExploreFilter, String>{
  _ExploreFilter.forYou: 'For you',
  _ExploreFilter.mutuals: 'Mutuals',
  _ExploreFilter.hindi: 'Hindi',
  _ExploreFilter.rising: 'Rising',
};

class _DiscoverPage extends StatefulWidget {
  const _DiscoverPage();

  @override
  State<_DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<_DiscoverPage> {
  Stream<List<AppUserModel>> _stream =
      UserRepository.instance.watchAvailableListeners();
  final Stream<AppUserModel?> _me = UserRepository.instance.watchMe();

  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _ExploreFilter _exFilter = _ExploreFilter.forYou;

  bool get _filtersActive =>
      _query.trim().isNotEmpty || _exFilter != _ExploreFilter.forYou;

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _exFilter = _ExploreFilter.forYou;
    });
  }

  int _matchWith(AppUserModel me, AppUserModel u) => PeopleMatch.percent(
        myTopics: me.topics,
        myLanguages: me.languages,
        theirTopics: u.topics,
        theirLanguages: u.languages,
      );

  /// Applies the active Explore chip to the (already search-filtered) [base].
  /// Filters that need the follow graph or match use [me].
  /// - For you: everyone, best match first.
  /// - Mutuals: people I already follow (real follow data; the "who follows me"
  ///   side isn't in the public projection — reported as a limitation).
  /// - Hindi: Hindi speakers.
  /// - Rising: rising-level people (level 1–2).
  List<AppUserModel> _applyExploreFilter(
      List<AppUserModel> base, AppUserModel? me) {
    final myUid = me?.uid ?? '';
    final following = me?.following.toSet() ?? const <String>{};
    final people = base.where((u) => u.uid != myUid);
    switch (_exFilter) {
      case _ExploreFilter.forYou:
        final list = people.toList();
        if (me != null) {
          // Decorate-sort-undecorate: compute each match% once, not O(n log n)
          // times inside the comparator on every keystroke.
          final scored = [for (final u in list) (u, _matchWith(me, u))];
          scored.sort((a, b) => b.$2.compareTo(a.$2));
          return [for (final e in scored) e.$1];
        }
        return list;
      case _ExploreFilter.mutuals:
        return people
            .where((u) => following.contains(u.uid))
            .toList(growable: false);
      case _ExploreFilter.hindi:
        return people
            .where((u) =>
                u.languages.any((l) => l.trim().toLowerCase() == 'hindi'))
            .toList(growable: false);
      case _ExploreFilter.rising:
        return people
            .where((u) => LevelUtils.levelForFollowers(u.followersCount) <= 2)
            .toList(growable: false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // uids with an in-flight favorite toggle, to swallow rapid double-taps.
  final Set<String> _favBusy = <String>{};

  Future<void> _toggleFavorite(String uid, bool isFavoriteNow) async {
    final id = uid.trim();
    if (id.isEmpty || _favBusy.contains(id)) return;
    setState(() => _favBusy.add(id));
    try {
      await UserRepository.instance.toggleFavoriteListener(
        listenerId: id,
        isFavoriteNow: isFavoriteNow,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update favorites. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _favBusy.remove(id));
    }
  }

  // uids with an in-flight follow toggle.
  final Set<String> _followBusy = <String>{};

  Future<void> _toggleFollow(String uid, bool isFollowingNow) async {
    final id = uid.trim();
    if (id.isEmpty || _followBusy.contains(id)) return;
    setState(() => _followBusy.add(id));
    try {
      if (isFollowingNow) {
        await UserRepository.instance.unfollowUser(id);
      } else {
        await UserRepository.instance.followUser(id);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update follow. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _followBusy.remove(id));
    }
  }

  void _openProfile(AppUserModel user) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListenerProfileScreen(
          listenerId: user.uid,
          initialUser: user,
        ),
      ),
    );
  }

  Widget _noMatches() {
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        children: [
          const Icon(Icons.search_off_rounded,
              size: 34, color: AppPalette.textMuted),
          const SizedBox(height: 12),
          const Text(
            'No listeners match your filters.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: AppPalette.textSecondary,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: _clearFilters,
            child: const Text('Clear filters'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          Expanded(
            child: StreamBuilder<List<AppUserModel>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const AppSkeletonList(
                    count: 4,
                    kind: AppSkeletonKind.person,
                  );
                }
                if (snapshot.hasError && !snapshot.hasData) {
                  return AppErrorState(
                    title: "Couldn't load listeners",
                    onRetry: () => setState(() => _stream =
                        UserRepository.instance.watchAvailableListeners()),
                  );
                }
                final all = snapshot.data ?? const <AppUserModel>[];
                if (all.isEmpty) {
                  return const _DiscoverMessage(
                    "No one's around right now.\n"
                    'Check back in a little while.',
                  );
                }
                final base = DiscoverRanking.applyFilters(all, query: _query);
                return StreamBuilder<AppUserModel?>(
                  stream: _me,
                  builder: (context, meSnap) {
                    final me = meSnap.data;
                    final favUids =
                        me?.favoriteListeners.toSet() ?? const <String>{};
                    final followUids =
                        me?.following.toSet() ?? const <String>{};
                    final listeners = _applyExploreFilter(base, me);
                    final String statusText;
                    if (_filtersActive) {
                      final n = listeners.length;
                      statusText = n == 0
                          ? 'No matches'
                          : '$n ${n == 1 ? 'person' : 'people'}';
                    } else {
                      statusText = '${listeners.length} suggested for you';
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpace.gutter, 12, AppSpace.gutter, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const _OnlineDot(),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  statusText,
                                  style: AppType.label,
                                ),
                              ),
                              if (_filtersActive && listeners.isNotEmpty)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _clearFilters,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 2),
                                    child: Text(
                                      'Clear',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppPalette.blue,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (listeners.isEmpty)
                            _noMatches()
                          else
                            Column(
                              children: listeners.map((u) {
                                final fav = favUids.contains(u.uid);
                                final following = followUids.contains(u.uid);
                                final match = me == null
                                    ? 0
                                    : PeopleMatch.percent(
                                        myTopics: me.topics,
                                        myLanguages: me.languages,
                                        theirTopics: u.topics,
                                        theirLanguages: u.languages,
                                      );
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: _ListenerCard(
                                    user: u,
                                    onTap: () => _openProfile(u),
                                    isFavorite: fav,
                                    onToggleFavorite: me == null
                                        ? null
                                        : () => _toggleFavorite(u.uid, fav),
                                    isFollowing: following,
                                    matchPercent: match,
                                    onToggleFollow: me == null
                                        ? null
                                        : () => _toggleFollow(u.uid, following),
                                    followBusy: _followBusy.contains(u.uid),
                                  ),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter, 14, AppSpace.gutter, AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Explore', style: AppType.h1),
          const SizedBox(height: 2),
          const Text(
            'Find someone who gets what you are going through.',
            style: AppType.bodySmall,
          ),
          const SizedBox(height: AppSpace.lg),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.control),
              boxShadow: AppPalette.cardShadow,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              style:
                  const TextStyle(fontSize: 14, color: AppPalette.textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: AppPalette.card,
                hintText: 'Search name, topic or language',
                hintStyle:
                    const TextStyle(fontSize: 14, color: AppPalette.textMuted),
                prefixIcon: const Icon(Icons.search_rounded,
                    size: 20, color: AppPalette.textMuted),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded,
                            size: 18, color: AppPalette.textMuted),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide:
                      const BorderSide(color: AppPalette.blue, width: 1.4),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _ExploreFilter.values.map((f) {
              final selected = _exFilter == f;
              return AppTapArea(
                  onTap: () => setState(() => _exFilter = f),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() => _exFilter = f),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 9),
                      decoration: BoxDecoration(
                        color: selected ? AppPalette.blue : AppPalette.card,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected ? AppPalette.blue : AppPalette.border,
                        ),
                      ),
                      child: Text(
                        _exploreFilterLabels[f]!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected
                              ? Colors.white
                              : AppPalette.textSecondary,
                        ),
                      ),
                    ),
                  ));
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _ListenerCard extends StatelessWidget {
  const _ListenerCard({
    required this.user,
    required this.onTap,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.isFollowing = false,
    this.matchPercent = 0,
    this.onToggleFollow,
    this.followBusy = false,
  });
  final AppUserModel user;
  final VoidCallback onTap;
  final bool isFavorite;

  /// Null while the current user is still loading — the heart is hidden then.
  final VoidCallback? onToggleFavorite;

  final bool isFollowing;
  final int matchPercent;

  /// Null while the current user is still loading — the Follow button hides.
  final VoidCallback? onToggleFollow;
  final bool followBusy;

  bool get _online => user.isAvailable && !user.isOnCall;

  Widget _followButton() {
    const label = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
    const size = Size(96, AppSize.buttonSmall);
    if (isFollowing) {
      return OutlinedButton(
        onPressed: followBusy ? null : onToggleFollow,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppPalette.textSecondary,
          side: const BorderSide(color: AppPalette.border),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: const StadiumBorder(),
          minimumSize: size,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: const Text('Following', style: label),
      );
    }
    return FilledButton(
      onPressed: followBusy ? null : onToggleFollow,
      style: FilledButton.styleFrom(
        backgroundColor: AppPalette.blue,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: const StadiumBorder(),
        minimumSize: size,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: const Text('Follow', style: label),
    );
  }

  Widget _tag(String text, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }

  Widget _metaChip(IconData icon, String text, {Color? iconColor}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: iconColor ?? AppPalette.textSecondary),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppPalette.textPrimary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final topic = user.topics.isNotEmpty
        ? user.topics.first
        : (user.languages.isNotEmpty ? user.languages.first : '');
    final hasRating = user.ratingCount > 0;
    final footer = <String>[
      if (topic.isNotEmpty) topic,
      '${formatCompactCount(user.followersCount)} followers',
    ].join(' · ');

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        decoration: AppPalette.cardDecoration(radius: AppRadius.card),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _Avatar(
                      initials: _initialsFromName(user.safeDisplayName),
                      photoUrl: user.photoURL,
                      size: 56,
                    ),
                    if (_online)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            color: AppPalette.online,
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: AppPalette.card, width: 2.5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.safeDisplayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.title,
                      ),
                      if (_cardDetails(user).isNotEmpty)
                        Text(
                          _cardDetails(user),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _metaChip(
                            Icons.star_rounded,
                            hasRating
                                ? user.ratingAvg.toStringAsFixed(1)
                                : 'New',
                            iconColor: AppPalette.star,
                          ),
                          if (user.isListener && user.listenerRate > 0)
                            _metaChip(
                              Icons.call_outlined,
                              '₹${user.listenerRate}/min',
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _tag(
                            LevelUtils.levelTag(user.followersCount),
                            AppPalette.blueTint,
                            AppPalette.blue,
                          ),
                          if (matchPercent > 0)
                            _tag(
                              '$matchPercent% match',
                              AppPalette.lavender,
                              const Color(0xFF6650B0),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onToggleFavorite != null)
                  MergeSemantics(
                    child: Semantics(
                      button: true,
                      label: isFavorite ? 'Remove from saved' : 'Save',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggleFavorite,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 22,
                            color: isFavorite
                                ? AppPalette.rose
                                : AppPalette.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, color: AppPalette.divider),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    footer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.bodySmall,
                  ),
                ),
                const SizedBox(width: 10),
                if (onToggleFollow != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: _followButton(),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppPalette.blueTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: AppPalette.blue),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppPalette.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: AppPalette.textSecondary,
                height: 1.45,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class _DiscoverMessage extends StatelessWidget {
  const _DiscoverMessage(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            height: 1.5,
            color: AppPalette.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Me (own profile + wallet + settings hub)
// ---------------------------------------------------------------------------

class _MePage extends StatefulWidget {
  const _MePage();

  @override
  State<_MePage> createState() => _MePageState();
}

class _MePageState extends State<_MePage> {
  final Stream<AppUserModel?> _me = UserRepository.instance.watchMe();
  final String _myUid = UserRepository.instance.myUidOrNull ?? '';
  // Broadcast: the You tab subscribes from two StreamBuilders at once (the
  // stats post-count and the posts grid). watchUserPosts' signed-in path is a
  // single-subscription Firestore stream, so a second listen would throw.
  late final Stream<List<SocialPostModel>> _myPosts =
      SocialRepository.instance.watchUserPosts(_myUid).asBroadcastStream();

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: StreamBuilder<AppUserModel?>(
        stream: _me,
        builder: (context, snapshot) {
          final me = snapshot.data;
          final name = me?.safeDisplayName ?? '...';
          final followers = me?.followersCount ?? 0;
          final following = me?.following.length ?? 0;
          final bio = (me?.bio ?? '').trim();
          return ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter, 14, AppSpace.gutter, 28),
            children: [
              Row(
                children: [
                  const Expanded(child: Text('You', style: AppType.h1)),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => showSettingsSheet(context),
                    icon: const Icon(Icons.settings_outlined,
                        color: AppPalette.textPrimary, size: 24),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                decoration:
                    AppPalette.elevatedCardDecoration(radius: AppRadius.hero),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppPalette.blue.withValues(alpha: 0.35),
                          width: 2,
                        ),
                      ),
                      child: _Avatar(
                        initials: _initialsFromName(name),
                        photoUrl: me?.photoURL,
                        size: 84,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.h2,
                    ),
                    if (me != null && profileDetailsLine(me).isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        profileDetailsLine(me),
                        key: const ValueKey('profile_details_line'),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: AppType.bodySmall
                            .copyWith(color: AppPalette.textSecondary),
                      ),
                    ],
                    if (bio.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        bio,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppType.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 10),
                    _LevelBadge(followers),
                    const SizedBox(height: 18),
                    const Divider(height: 1, color: AppPalette.divider),
                    const SizedBox(height: 16),
                    StreamBuilder<List<SocialPostModel>>(
                      stream: _myPosts,
                      builder: (context, postsSnap) {
                        final postCount =
                            (postsSnap.data ?? const <SocialPostModel>[])
                                .length;
                        return Row(
                          children: [
                            _stat('Posts', '$postCount'),
                            _statDivider(),
                            _stat('Followers', formatCompactCount(followers)),
                            _statDivider(),
                            _stat('Following', formatCompactCount(following)),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _open(const ProfileScreen()),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, AppSize.button),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit profile'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.xl),
              Container(
                decoration: AppPalette.cardDecoration(radius: AppRadius.card),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _shortcut(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Wallet',
                      trailing:
                          me == null ? null : formatWalletAmount(me.credits),
                      onTap: () => _open(const WalletDetailsScreen()),
                    ),
                    _shortcutDivider(),
                    _shortcut(
                      icon: Icons.history_rounded,
                      title: 'Call history',
                      onTap: () => _open(const CallHistoryScreen()),
                    ),
                    _shortcutDivider(),
                    _shortcut(
                      icon: Icons.favorite_border_rounded,
                      title: 'Saved listeners',
                      background: const Color(0xFFFDE8EE),
                      foreground: AppPalette.rose,
                      onTap: () => _open(const SavedListenersScreen()),
                    ),
                    _shortcutDivider(),
                    _shortcut(
                      icon: Icons.help_outline_rounded,
                      title: 'Help and support',
                      background: AppPalette.lavender,
                      foreground: const Color(0xFF6650B0),
                      onTap: () => _open(const HelpSupportScreen()),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.xxl),
              const Text('My posts', style: AppType.h2),
              const SizedBox(height: AppSpace.md),
              _myPostsGrid(),
            ],
          );
        },
      ),
    );
  }

  Widget _shortcut({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    String? trailing,
    Color background = AppPalette.blueTint,
    Color foreground = AppPalette.blue,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: AppSize.iconTile,
              height: AppSize.iconTile,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(AppRadius.tile),
              ),
              child: Icon(icon, size: 20, color: foreground),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(title, style: AppType.title)),
            if (trailing != null)
              Text(
                trailing,
                style: AppType.title.copyWith(color: AppPalette.blue),
              ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded,
                color: AppPalette.textMuted, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _shortcutDivider() {
    return const Divider(
      height: 1,
      indent: 70,
      endIndent: 16,
      color: AppPalette.divider,
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: AppType.numeral.copyWith(fontSize: 20),
          ),
          const SizedBox(height: 2),
          Text(label, style: AppType.caption),
        ],
      ),
    );
  }

  Widget _statDivider() {
    return Container(
      width: 1,
      height: 30,
      color: AppPalette.divider,
    );
  }

  Widget _myPostsGrid() {
    return StreamBuilder<List<SocialPostModel>>(
      stream: _myPosts,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    color: AppPalette.blue, strokeWidth: 2.5),
              ),
            ),
          );
        }
        final posts = snap.data ?? const <SocialPostModel>[];
        if (posts.isEmpty) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: AppPalette.cardDecoration(radius: AppRadius.card),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: AppPalette.blueTint,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.add_photo_alternate_outlined,
                    color: AppPalette.blue,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('No posts yet', style: AppType.title),
                const SizedBox(height: 4),
                const Text(
                  'Share a thought or a photo so people can get to know you.',
                  textAlign: TextAlign.center,
                  style: AppType.bodySmall,
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () =>
                      _open(const ProfileScreen(openComposer: true)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, AppSize.buttonSmall),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Create a post'),
                ),
              ],
            ),
          );
        }
        return GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: posts
              .map((p) => GestureDetector(
                    onTap: () => _open(PostDetailScreen(initialPost: p)),
                    child: Container(
                      color: AppPalette.feedBg,
                      child: Image.network(
                        p.imageURL,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.image_not_supported_outlined,
                          color: AppPalette.textMuted,
                        ),
                      ),
                    ),
                  ))
              .toList(),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

class _ChatsPage extends StatefulWidget {
  const _ChatsPage();

  @override
  State<_ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<_ChatsPage> {
  Stream<List<Map<String, dynamic>>> _sessions =
      CallRepository.instance.watchCurrentUserChatSessions();
  final String _myUid = UserRepository.instance.myUidOrNull ?? '';
  // Cache the Future itself: concurrent rows asking for the same uid share one
  // fetch, and the stable Future identity stops FutureBuilder re-firing on
  // every list rebuild.
  final Map<String, Future<AppUserModel?>> _userFutures =
      <String, Future<AppUserModel?>>{};

  Future<AppUserModel?> _resolve(String uid) => _userFutures.putIfAbsent(
        uid,
        () => UserRepository.instance.getUser(uid),
      );

  String _str(dynamic v) => v is String ? v : '';

  void _openChat(Map<String, dynamic> s, AppUserModel? other) {
    final speakerId = _str(s['speakerId']);
    final listenerId = _str(s['listenerId']);
    if (speakerId.isEmpty || listenerId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatConversationScreen(
          speakerId: speakerId,
          listenerId: listenerId,
          actualListenerId: _str(s['actualListenerId']),
          iAmListener: _myUid == listenerId,
          initialOtherUser: other,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
                AppSpace.gutter, 14, AppSpace.gutter, AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chats', style: AppType.h1),
                SizedBox(height: 2),
                Text(
                  'Your conversations with listeners.',
                  style: AppType.bodySmall,
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _sessions,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const AppSkeletonList();
                }
                if (snapshot.hasError && !snapshot.hasData) {
                  return AppErrorState(
                    title: "Couldn't load your chats",
                    onRetry: () => setState(() => _sessions =
                        CallRepository.instance.watchCurrentUserChatSessions()),
                  );
                }
                final sessions =
                    (snapshot.data ?? const <Map<String, dynamic>>[])
                        .where((s) =>
                            _str(s['speakerId']).isNotEmpty &&
                            _str(s['listenerId']).isNotEmpty)
                        .toList();
                if (sessions.isEmpty) {
                  return const _EmptyState(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'No chats yet',
                    body: "Open a listener's profile and tap Chat to "
                        'start your first conversation.',
                    action: GoToExploreButton(),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpace.gutter, 4, AppSpace.gutter, 24),
                  children: [
                    Container(
                      decoration:
                          AppPalette.cardDecoration(radius: AppRadius.card),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (final (i, session) in sessions.indexed) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 82,
                                endIndent: 16,
                                color: AppPalette.divider,
                              ),
                            _chatRow(session),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _chatRow(Map<String, dynamic> s) {
    final speakerId = _str(s['speakerId']);
    final listenerId = _str(s['listenerId']);
    final otherUid = speakerId == _myUid ? listenerId : speakerId;
    final lastMessage = _str(s['lastMessageText']);
    // Same tested source of truth as the Chats-tab badge.
    final unread = ChatUnread.unreadFor(s, _myUid);
    final wantsCall =
        s['callRequestOpen'] == true && _str(s['pendingFor']) == _myUid;

    return FutureBuilder<AppUserModel?>(
      future: _resolve(otherUid),
      builder: (context, snap) {
        final other = snap.data;
        final name = other?.safeDisplayName ?? 'Someone';
        final hasUnread = unread > 0;
        final online = other?.isAvailable == true && other?.isOnCall == false;
        final rawAt = s['lastMessageAtMs'] ?? s['updatedAtMs'];
        final when = rawAt is num ? RelativeTime.format(rawAt.toInt()) : '';
        return InkWell(
          onTap: () => _openChat(s, other),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _Avatar(
                      initials: _initialsFromName(name),
                      photoUrl: other?.photoURL,
                      size: 52,
                    ),
                    if (online)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: AppPalette.online,
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: AppPalette.card, width: 2.5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.title.copyWith(
                                fontWeight: hasUnread
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (wantsCall)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppPalette.blueTint,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'Wants to call',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.blue,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        lastMessage.isEmpty ? 'Say hello' : lastMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.bodySmall.copyWith(
                          color: hasUnread
                              ? AppPalette.textPrimary
                              : AppPalette.textSecondary,
                          fontWeight:
                              hasUnread ? FontWeight.w500 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (when.isNotEmpty)
                      Text(
                        when,
                        style: AppType.caption.copyWith(
                          color: hasUnread
                              ? AppPalette.blue
                              : AppPalette.textMuted,
                        ),
                      ),
                    if (hasUnread) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppPalette.blue,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Talk (call hub: weekly totals, online contacts, call history)
// ---------------------------------------------------------------------------

enum _CallHistoryFilter { all, paid, earned }

class _CallPage extends StatefulWidget {
  const _CallPage();

  @override
  State<_CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<_CallPage> {
  final Stream<AppUserModel?> _me = UserRepository.instance.watchMe();
  final Stream<List<AppUserModel>> _listeners =
      UserRepository.instance.watchAvailableListeners(limit: 200);
  Stream<List<CallHistoryItem>> _history =
      HistoryRepository.instance.watchMyCallHistory(limit: 200);
  bool _historyFailed = false;
  bool _historyLoading = false;

  void _retryHistory() => setState(() =>
      _history = HistoryRepository.instance.watchMyCallHistory(limit: 200));

  _CallHistoryFilter _filter = _CallHistoryFilter.all;

  void _openProfile(AppUserModel u) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ListenerProfileScreen(listenerId: u.uid, initialUser: u),
      ),
    );
  }

  void _openSetup(AppUserModel me, AppUserModel listener) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallSetupScreen(listener: listener, me: me),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: StreamBuilder<AppUserModel?>(
        stream: _me,
        builder: (context, meSnap) {
          final me = meSnap.data;
          return StreamBuilder<List<AppUserModel>>(
            stream: _listeners,
            builder: (context, listSnap) {
              final listeners = listSnap.data ?? const <AppUserModel>[];
              return StreamBuilder<List<CallHistoryItem>>(
                stream: _history,
                builder: (context, histSnap) {
                  final history = histSnap.data ?? const <CallHistoryItem>[];
                  _historyFailed = histSnap.hasError && !histSnap.hasData;
                  _historyLoading = !histSnap.hasData && !histSnap.hasError;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpace.gutter, 14, AppSpace.gutter, 28),
                    children: [
                      const Text('Talk', style: AppType.h1),
                      const SizedBox(height: 2),
                      const Text(
                        'Call people you follow and see your past calls.',
                        style: AppType.bodySmall,
                      ),
                      const SizedBox(height: AppSpace.lg),
                      _weekCards(history, loading: _historyLoading),
                      const SizedBox(height: AppSpace.xxl),
                      _onlineSection(me, listeners),
                      const SizedBox(height: AppSpace.xxl),
                      _historySection(history),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  // ---- Paid / Earned this week ----
  Widget _weekCards(List<CallHistoryItem> history, {bool loading = false}) {
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - 7 * 24 * 60 * 60 * 1000;
    var paid = 0;
    var earned = 0;
    var paidSeconds = 0;
    var earnedCalls = 0;
    for (final it in history) {
      if (it.amount <= 0 || it.endedAtMs < cutoff) continue;
      if (it.isIncoming) {
        earned += it.amount;
        earnedCalls += 1;
      } else {
        paid += it.amount;
        paidSeconds += it.seconds < 0 ? 0 : it.seconds;
      }
    }
    final paidMinutes = paidSeconds ~/ 60;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E8A70), AppPalette.blue, Color(0xFF0A3A31)],
        ),
        borderRadius: BorderRadius.circular(AppRadius.hero),
        boxShadow: [
          BoxShadow(
            color: AppPalette.blue.withValues(alpha: 0.24),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'THIS WEEK',
            style: AppType.overline.copyWith(
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _summaryStat(
                    'Paid',
                    formatWalletAmount(paid),
                    '$paidMinutes ${paidMinutes == 1 ? 'minute' : 'minutes'}',
                    Icons.call_made_rounded,
                    loading: loading,
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  color: Colors.white.withValues(alpha: 0.18),
                ),
                Expanded(
                  child: _summaryStat(
                    'Earned',
                    formatWalletAmount(earned),
                    '$earnedCalls ${earnedCalls == 1 ? 'call' : 'calls'} '
                        'taken',
                    Icons.call_received_rounded,
                    loading: loading,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryStat(
    String label,
    String value,
    String sub,
    IconData icon, {
    bool loading = false,
  }) {
    // While calls load, soft bars stand in for the numbers so the card does
    // not claim "₹0" before the real totals arrive.
    Widget placeholder(double width, double height, double boxHeight) =>
        SizedBox(
          height: boxHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(height / 2),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.82)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.82),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (loading)
          Semantics(label: 'Loading', child: placeholder(46, 22, 32))
        else
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.numeral.copyWith(fontSize: 28, color: Colors.white),
          ),
        const SizedBox(height: 2),
        if (loading)
          placeholder(70, 9, 16)
        else
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
      ],
    );
  }

  // ---- Online people I follow ----
  Widget _onlineSection(AppUserModel? me, List<AppUserModel> listeners) {
    final following = me?.following.toSet() ?? const <String>{};
    final online = listeners
        .where((u) =>
            u.uid != me?.uid &&
            following.contains(u.uid) &&
            u.isAvailable &&
            !u.isOnCall)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Online now', style: AppType.h2),
        const SizedBox(height: 2),
        const Text(
          'People you follow who can talk right now.',
          style: AppType.bodySmall,
        ),
        const SizedBox(height: 12),
        if (me == null)
          const SizedBox.shrink()
        else if (online.isEmpty)
          _onlineEmpty()
        else
          ...online.map((u) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _onlineTile(me, u),
              )),
      ],
    );
  }

  Widget _onlineEmpty() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppPalette.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'No one you follow is online right now.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppPalette.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            key: const ValueKey('talk_find_people'),
            onTap: () => RedesignShell.showExplore(context),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Find people in Explore  \u203a',
                style: TextStyle(
                  fontSize: 14,
                  color: AppPalette.blue,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _onlineTile(AppUserModel me, AppUserModel u) {
    final rate = u.listenerRate > 0 ? u.listenerRate : 5;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _openProfile(u),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _Avatar(
                  initials: _initialsFromName(u.safeDisplayName),
                  photoUrl: u.photoURL,
                  size: 48,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      color: AppPalette.online,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppPalette.card, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u.safeDisplayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.title,
                ),
                const SizedBox(height: 2),
                Text(
                  u.topics.isNotEmpty ? u.topics.first : 'Available to talk',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.bodySmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '₹$rate/min',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.blue,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => _openSetup(me, u),
            style: FilledButton.styleFrom(
              backgroundColor: AppPalette.blue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: const StadiumBorder(),
              minimumSize: const Size(0, AppSize.buttonSmall),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.call_rounded, size: 18),
            label: const Text('Call',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ---- Call history (All / Paid / Earned) ----
  List<CallHistoryItem> _applyFilter(List<CallHistoryItem> history) {
    switch (_filter) {
      case _CallHistoryFilter.all:
        return history;
      case _CallHistoryFilter.paid:
        return history
            .where((it) => !it.isIncoming && it.amount > 0)
            .toList(growable: false);
      case _CallHistoryFilter.earned:
        return history
            .where((it) => it.isIncoming && it.amount > 0)
            .toList(growable: false);
    }
  }

  Widget _historySection(List<CallHistoryItem> history) {
    final filtered = _applyFilter(history);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Call history', style: AppType.h2),
        const SizedBox(height: AppSpace.md),
        Row(
          children: [
            _filterTab('All', _CallHistoryFilter.all),
            const SizedBox(width: 8),
            _filterTab('Paid', _CallHistoryFilter.paid),
            const SizedBox(width: 8),
            _filterTab('Earned', _CallHistoryFilter.earned),
          ],
        ),
        const SizedBox(height: 12),
        if (_historyFailed)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            decoration: AppPalette.cardDecoration(radius: AppRadius.card),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    "Couldn't load calls.",
                    style: TextStyle(
                      fontSize: 13,
                      color: AppPalette.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('talk_history_retry'),
                  onPressed: _retryHistory,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (_historyLoading)
          const AppSkeletonCards()
        else if (filtered.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: AppPalette.cardDecoration(radius: AppRadius.card),
            child: const Text(
              'No calls to show here yet.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppPalette.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          )
        else
          Container(
            decoration: AppPalette.cardDecoration(radius: AppRadius.card),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (i, it) in filtered.take(40).indexed) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      indent: 74,
                      endIndent: 16,
                      color: AppPalette.divider,
                    ),
                  _historyTile(it),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _filterTab(String label, _CallHistoryFilter value) {
    final selected = _filter == value;
    return AppTapArea(
        onTap: () => setState(() => _filter = value),
        child: GestureDetector(
          onTap: () => setState(() => _filter = value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? AppPalette.blue : AppPalette.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? AppPalette.blue : AppPalette.border,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? Colors.white : AppPalette.textSecondary,
              ),
            ),
          ),
        ));
  }

  Widget _historyTile(CallHistoryItem it) {
    final earned = it.isIncoming;
    final hasAmount = it.amount > 0;
    // Same as Call history: the amount says paid (-) or earned (+); a call
    // without charge shows its status there instead.
    final String rightLabel;
    final Color rightColor;
    if (hasAmount) {
      rightLabel = earned
          ? '+${formatWalletAmount(it.amount)}'
          : '−${formatWalletAmount(it.amount)}';
      rightColor = earned ? AppPalette.online : AppPalette.textPrimary;
    } else if (it.wasAnswered) {
      rightLabel = 'Free';
      rightColor = AppPalette.textMuted;
    } else {
      rightLabel = 'Missed';
      rightColor = const Color(0xFFD92D20);
    }
    final name = it.name.trim().isEmpty ? 'Someone' : it.name.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          _Avatar(initials: _initialsFromName(name), size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.title,
                ),
                const SizedBox(height: 2),
                Text(
                  it.wasAnswered
                      ? '${RelativeTime.format(it.endedAtMs)} · '
                          '${_dur(it.seconds)}'
                      : '${RelativeTime.format(it.endedAtMs)} · No answer',
                  style: AppType.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            rightLabel,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: rightColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _dur(int seconds) {
    if (seconds <= 0) return '0s';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    if (m <= 0) return '${s}s';
    return '${m}m ${s}s';
  }
}

class _FeedPage extends StatefulWidget {
  const _FeedPage({required this.onGoToExplore});

  /// Jumps the shell to the Explore tab (empty-state CTA + "find people").
  final VoidCallback onGoToExplore;

  @override
  State<_FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<_FeedPage> {
  final Stream<AppUserModel?> _me = UserRepository.instance.watchMe();
  Stream<List<SocialPostModel>> _posts =
      SocialRepository.instance.watchFeedPosts();

  // Future-cache: one shared fetch per uid, used for post-owner levels and the
  // story circles. Stable identity stops FutureBuilders re-firing on rebuild.
  final Map<String, Future<AppUserModel?>> _userFutures =
      <String, Future<AppUserModel?>>{};
  Future<AppUserModel?> _resolveUser(String uid) => _userFutures.putIfAbsent(
        uid,
        () => UserRepository.instance.getUser(uid),
      );

  void _openComposer() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ProfileScreen(openComposer: true),
      ),
    );
  }

  void _openProfile(String uid) {
    if (uid.trim().isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ListenerProfileScreen(listenerId: uid)),
    );
  }

  Widget _emptyFeed() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(
                color: AppPalette.blueTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.groups_2_rounded,
                  color: AppPalette.blue, size: 36),
            ),
            const SizedBox(height: 16),
            const Text(
              'Nothing here yet',
              textAlign: TextAlign.center,
              style: AppType.h2,
            ),
            const SizedBox(height: 6),
            const Text(
              'Posts from people you follow show up here. '
              'Find people to follow in Explore.',
              textAlign: TextAlign.center,
              style: AppType.body,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: widget.onGoToExplore,
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.blue,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.explore_rounded, size: 18),
              label: const Text(
                'Go to Explore',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: StreamBuilder<AppUserModel?>(
        stream: _me,
        builder: (context, meSnap) {
          final me = meSnap.data;
          final meLoading =
              me == null && meSnap.connectionState == ConnectionState.waiting;
          final following = me?.following ?? const <String>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(me),
              Expanded(
                child: StreamBuilder<List<SocialPostModel>>(
                  stream: _posts,
                  builder: (context, snap) {
                    if (meLoading) {
                      return const AppSkeletonList(
                          count: 2, kind: AppSkeletonKind.post);
                    }
                    if (snap.connectionState == ConnectionState.waiting &&
                        !snap.hasData) {
                      // Greeting and banner show at once; a placeholder
                      // post stands in until the feed arrives.
                      return ListView(
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          if (me != null) _topSection(me),
                          const Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: AppSpace.gutter),
                            child: AppSkeletonCards(
                                count: 1, kind: AppSkeletonKind.post),
                          ),
                        ],
                      );
                    }
                    final all = snap.data ?? const <SocialPostModel>[];
                    // Only posts from people I follow (my own show under You).
                    final visible = all
                        .where((p) => following.contains(p.ownerId))
                        .toList(growable: false);
                    final stories =
                        me == null ? const SizedBox.shrink() : _topSection(me);
                    if (snap.hasError && !snap.hasData) {
                      return ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          stories,
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 340),
                            child: AppErrorState(
                              title: "Couldn't load posts",
                              onRetry: () => setState(() => _posts =
                                  SocialRepository.instance.watchFeedPosts()),
                            ),
                          ),
                        ],
                      );
                    }
                    if (visible.isEmpty) {
                      return ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          stories,
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 340),
                            child: _emptyFeed(),
                          ),
                        ],
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: visible.length + 1,
                      itemBuilder: (context, i) {
                        if (i == 0) return stories;
                        final post = visible[i - 1];
                        // Keyed by postId so card state never carries across
                        // posts when the list shifts.
                        return _FeedPostCard(
                          key: ValueKey(post.postId),
                          post: post,
                          resolveOwner: _resolveUser,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(AppUserModel? me) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.gutter, 10, 12, 6),
      child: Row(
        children: [
          const FriendifyMark(size: 30),
          const SizedBox(width: 9),
          const Expanded(
            child: Text(
              'Friendify',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: AppPalette.textPrimary,
              ),
            ),
          ),
          if (me != null)
            Semantics(
              button: true,
              label: 'Wallet balance ${formatWalletAmount(me.usableCredits)}',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const WalletDetailsScreen())),
              excludeSemantics: true,
              child: AppTapArea(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const WalletDetailsScreen())),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WalletDetailsScreen(),
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppPalette.card,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        boxShadow: AppPalette.cardShadow,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 16,
                            color: AppPalette.blue,
                          ),
                          const SizedBox(width: 6),
                          ExcludeSemantics(
                            child: Text(
                              formatWalletAmount(me.usableCredits),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )),
            ),
          _NotificationsBell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const NotificationsCenterScreen(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Everything above the posts: greeting, the "find a listener" card, the
  /// composer and the people row. Scrolls with the feed.
  Widget _topSection(AppUserModel me) {
    final name = me.safeDisplayName;
    final firstName = name.trim().split(RegExp(r'\s+')).first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpace.gutter, 10, AppSpace.gutter, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        firstName.isEmpty ? 'Welcome' : 'Hi, $firstName',
                        maxLines: 1,
                        style: AppType.h1,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  _ReceiveCallsPill(me: me),
                ],
              ),
              const SizedBox(height: 2),
              const Text('How are you feeling today?', style: AppType.body),
              const SizedBox(height: AppSpace.lg),
              _talkCard(),
              const SizedBox(height: AppSpace.lg),
              _composerRow(me),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xl),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpace.gutter),
          child: Text('YOUR PEOPLE', style: AppType.overline),
        ),
        _storyCircles(me),
      ],
    );
  }

  Widget _talkCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E8A70), AppPalette.blue, Color(0xFF0A3A31)],
        ),
        borderRadius: BorderRadius.circular(AppRadius.hero),
        boxShadow: [
          BoxShadow(
            color: AppPalette.blue.withValues(alpha: 0.24),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Need someone to talk to?',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Find a listener who understands.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: widget.onGoToExplore,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppPalette.blue,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Find a listener'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ],
      ),
    );
  }

  Widget _composerRow(AppUserModel me) {
    final name = me.safeDisplayName;
    return InkWell(
      onTap: _openComposer,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        decoration: BoxDecoration(
          color: AppPalette.card,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          boxShadow: AppPalette.cardShadow,
        ),
        child: Row(
          children: [
            _Avatar(
              initials: _initialsFromName(name.isEmpty ? 'U' : name),
              photoUrl: me.photoURL,
              size: 36,
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                "Share what's on your mind…",
                style: TextStyle(fontSize: 14, color: AppPalette.textMuted),
              ),
            ),
            const Icon(
              Icons.add_photo_alternate_outlined,
              size: 20,
              color: AppPalette.blue,
            ),
          ],
        ),
      ),
    );
  }

  /// Story circles: me first (tap → composer), then everyone I follow
  /// (tap → their profile). Ephemeral stories were dropped from the product,
  /// so these are follow shortcuts rendered in the familiar row.
  Widget _storyCircles(AppUserModel me) {
    final following =
        me.following.where((u) => u.trim().isNotEmpty).toList(growable: false);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: SizedBox(
        height: 86,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            _storyBubble(
              name: 'You',
              photoUrl: me.photoURL,
              initials: _initialsFromName(me.safeDisplayName),
              onTap: _openComposer,
              isSelf: true,
            ),
            for (final uid in following)
              FutureBuilder<AppUserModel?>(
                future: _resolveUser(uid),
                builder: (context, snap) {
                  final u = snap.data;
                  final nm = u?.safeDisplayName ?? '…';
                  return _storyBubble(
                    name: nm,
                    photoUrl: u?.photoURL,
                    initials: _initialsFromName(nm),
                    onTap: () => _openProfile(uid),
                    online: u?.isAvailable == true && u?.isOnCall == false,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _storyBubble({
    required String name,
    required String initials,
    required VoidCallback onTap,
    String? photoUrl,
    bool isSelf = false,
    bool online = false,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(right: 14),
        child: SizedBox(
          width: 60,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelf ? AppPalette.blueTint : null,
                      gradient: isSelf
                          ? null
                          : const LinearGradient(
                              colors: [AppPalette.blue, AppPalette.rose],
                            ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppPalette.card,
                      ),
                      child: _Avatar(
                        initials: initials,
                        photoUrl: photoUrl,
                        size: 48,
                      ),
                    ),
                  ),
                  if (isSelf)
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: AppPalette.blue,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppPalette.card, width: 2),
                        ),
                        child: const Icon(Icons.add_rounded,
                            size: 13, color: Colors.white),
                      ),
                    ),
                  if (online && !isSelf)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: AppPalette.online,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppPalette.card, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                isSelf ? 'You' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppPalette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small "Lv N" pill derived from a follower count. Reused across Home posts,
/// Explore people, and the You profile.
class _LevelBadge extends StatelessWidget {
  const _LevelBadge(this.followers);
  final int followers;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppPalette.blueTint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        LevelUtils.levelTag(followers),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppPalette.blue,
        ),
      ),
    );
  }
}

class _FeedPostCard extends StatefulWidget {
  const _FeedPostCard({
    super.key,
    required this.post,
    required this.resolveOwner,
  });
  final SocialPostModel post;

  /// Resolves the post owner (cached) so the card can show their level.
  final Future<AppUserModel?> Function(String uid) resolveOwner;

  @override
  State<_FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends State<_FeedPostCard> {
  final SocialRepository _social = SocialRepository.instance;
  bool? _likedOverride;
  bool _busy = false;

  // Created once per card (cards are keyed by postId): recreating the stream
  // on every rebuild would resubscribe the listener and flicker the heart.
  late final Stream<bool> _likedStream =
      _social.watchPostLikedByMe(widget.post.postId);

  SocialPostModel get _post => widget.post;

  void _openDetail() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PostDetailScreen(initialPost: _post)),
    );
  }

  void _openOwner() {
    if (_post.ownerId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListenerProfileScreen(listenerId: _post.ownerId),
      ),
    );
  }

  Future<void> _toggleLike(bool liked) async {
    if (_busy) return;
    setState(() {
      _likedOverride = !liked;
      _busy = true;
    });
    try {
      if (liked) {
        await _social.unlikePost(_post.postId);
      } else {
        await _social.likePost(_post.postId);
      }
    } catch (_) {
      if (mounted) setState(() => _likedOverride = liked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpace.gutter, 0, AppSpace.gutter, AppSpace.lg),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(),
          Semantics(
              button: true,
              image: true,
              label: 'Photo by ${_post.ownerName}',
              onTap: _openDetail,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: _openDetail,
                excludeFromSemantics: true,
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.network(
                    _post.imageURL,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: AppPalette.feedBg,
                      alignment: Alignment.center,
                      child: const Icon(Icons.image_not_supported_outlined,
                          color: AppPalette.textMuted, size: 30),
                    ),
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                            ? child
                            : Container(
                                color: AppPalette.feedBg,
                                alignment: Alignment.center,
                                child: const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    color: AppPalette.blue,
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                  ),
                ),
              )),
          if (_post.caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Text(
                _post.caption,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: AppPalette.textPrimary,
                ),
              ),
            ),
          _actions(),
        ],
      ),
    );
  }

  Widget _cardHeader() {
    return InkWell(
      onTap: _openOwner,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Row(
          children: [
            _Avatar(
              initials: _initialsFromName(
                  _post.ownerName.isEmpty ? 'U' : _post.ownerName),
              photoUrl: _post.ownerPhotoURL,
              size: 40,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _post.ownerName.isEmpty ? 'Someone' : _post.ownerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textPrimary,
                    ),
                  ),
                  FutureBuilder<AppUserModel?>(
                    future: widget.resolveOwner(_post.ownerId),
                    builder: (context, snap) => Text(
                      '${formatCompactCount(snap.data?.followersCount ?? 0)} followers',
                      style: const TextStyle(
                          fontSize: 12, color: AppPalette.textMuted),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              RelativeTime.format(_post.createdAtMs),
              style: const TextStyle(fontSize: 12, color: AppPalette.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  // Per the new Home spec: only a Like button + count — no comment or share.
  Widget _actions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 10),
      child: Row(
        children: [
          StreamBuilder<bool>(
            stream: _likedStream,
            builder: (context, snap) {
              final serverLiked = snap.data ?? false;
              // Once the server confirms the optimistic value, drop the
              // override so later changes (e.g. from another device) show.
              if (!_busy && snap.hasData && _likedOverride == serverLiked) {
                _likedOverride = null;
              }
              final liked = _likedOverride ?? serverLiked;
              return MergeSemantics(
                child: Semantics(
                  button: true,
                  label: liked ? 'Unlike' : 'Like',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _toggleLike(liked),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            liked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 22,
                            color: liked
                                ? AppPalette.rose
                                : AppPalette.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_post.likeCount}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 4),
          Semantics(
            button: true,
            label: 'Comments',
            child: InkWell(
              key: ValueKey('feed_post_comments_${_post.postId}'),
              borderRadius: BorderRadius.circular(999),
              onTap: _openDetail,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 21,
                      color: AppPalette.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${_post.commentCount}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          // The person's level, immediately beside the Like area.
          FutureBuilder<AppUserModel?>(
            future: widget.resolveOwner(_post.ownerId),
            builder: (context, snap) =>
                _LevelBadge(snap.data?.followersCount ?? 0),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.initials, this.photoUrl, this.size = 40});
  final String initials;
  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = (photoUrl ?? '').trim();
    if (url.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _initialsCircle(),
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : _initialsCircle(),
        ),
      );
    }
    return _initialsCircle();
  }

  Widget _initialsCircle() {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Color(0xFFE2F1EB),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          fontSize: size * 0.32,
          fontWeight: FontWeight.w600,
          color: AppPalette.blue,
        ),
      ),
    );
  }
}

/// Bell icon with a live unread-count badge; opens the notifications center.
class _NotificationsBell extends StatefulWidget {
  const _NotificationsBell({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_NotificationsBell> createState() => _NotificationsBellState();
}

class _NotificationsBellState extends State<_NotificationsBell> {
  // Created once: recreating the stream on every rebuild would resubscribe
  // the Firestore listener and flicker the badge.
  final Stream<int> _unread =
      SocialRepository.instance.watchUnreadNotificationCount();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: _unread,
      builder: (context, snap) {
        final unread = snap.data ?? 0;
        return MergeSemantics(
          child: Semantics(
            button: true,
            label: 'Notifications',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(
                      Icons.notifications_none_rounded,
                      size: 24,
                      color: AppPalette.textSecondary,
                    ),
                    if (unread > 0)
                      Positioned(
                        right: -4,
                        top: -4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          constraints: const BoxConstraints(minWidth: 16),
                          decoration: BoxDecoration(
                            color: AppPalette.rose,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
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
      },
    );
  }
}

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: AppPalette.online,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// One-tap "receive calls" switch on Home. On: people can call you and you
/// earn. Off: no incoming calls while you are busy.
class _ReceiveCallsPill extends StatefulWidget {
  const _ReceiveCallsPill({required this.me});

  final AppUserModel me;

  @override
  State<_ReceiveCallsPill> createState() => _ReceiveCallsPillState();
}

class _ReceiveCallsPillState extends State<_ReceiveCallsPill> {
  bool _busy = false;

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await UserRepository.instance.setReceiveCalls(!on, widget.me);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            on
                ? 'Calls off. You can still call and chat.'
                : 'You are receiving calls now.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not update. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = UserRepository.receivesCalls(widget.me);
    final color = on ? AppPalette.blue : AppPalette.textSecondary;
    return Semantics(
      button: true,
      toggled: on,
      label:
          on ? 'Receiving calls. Tap to turn off' : 'Calls off. Tap to turn on',
      onTap: _busy ? null : () => _toggle(on),
      excludeSemantics: true,
      child: AppTapArea(
          onTap: _busy ? null : () => _toggle(on),
          child: InkWell(
            key: const ValueKey('home_receive_calls_pill'),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: _busy ? null : () => _toggle(on),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
              decoration: BoxDecoration(
                color: on ? AppPalette.blueTint : AppPalette.card,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(
                  color: on
                      ? AppPalette.blue.withValues(alpha: 0.35)
                      : AppPalette.border,
                ),
              ),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color:
                            on ? const Color(0xFF22C55E) : AppPalette.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      on ? 'Receiving calls' : 'Calls off',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )),
    );
  }
}

/// "28 yrs · Leo · Mumbai" for Explore cards (no job, to stay short).
String _cardDetails(AppUserModel u) => ProfileBasics.profileLine(
      birthDate: u.birthDate,
      age: u.publicAge,
      zodiac: u.zodiac,
      occupation: '',
      city: u.city,
      country: '',
    );
