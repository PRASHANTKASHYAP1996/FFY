import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../repositories/user_repository.dart';
import '../../shared/models/app_user_model.dart';
import '../../widgets/ui/app_ui.dart';
import '../listener_profile_screen.dart';
import 'redesign_shell.dart';

/// The people you've saved (favourited). Open one to message or call, or
/// remove it from your saved list.
class SavedListenersScreen extends StatefulWidget {
  const SavedListenersScreen({super.key});

  @override
  State<SavedListenersScreen> createState() => _SavedListenersScreenState();
}

class _SavedListenersScreenState extends State<SavedListenersScreen> {
  final Stream<AppUserModel?> _me = UserRepository.instance.watchMe();
  final Map<String, Future<AppUserModel?>> _userFutures =
      <String, Future<AppUserModel?>>{};
  final Set<String> _working = <String>{};

  Future<AppUserModel?> _resolve(String uid) => _userFutures.putIfAbsent(
        uid,
        () => UserRepository.instance.getUser(uid),
      );

  Future<void> _remove(String uid) async {
    if (_working.contains(uid)) return;
    setState(() => _working.add(uid));
    try {
      await UserRepository.instance
          .toggleFavoriteListener(listenerId: uid, isFavoriteNow: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Removed from saved.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _working.remove(uid));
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

  String _initials(String name) {
    final safe = name.trim();
    return safe.isEmpty ? 'U' : safe[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.pageBg,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: AppPalette.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: const Text('Saved listeners'),
      ),
      body: StreamBuilder<AppUserModel?>(
        stream: _me,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final saved = (snap.data?.favoriteListeners ?? const <String>[])
              .where((id) => id.trim().isNotEmpty)
              .toList(growable: false);
          if (saved.isEmpty) {
            return const AppEmptyState(
              icon: Icons.favorite_border_rounded,
              title: 'No saved listeners yet',
              body: 'Tap the heart on a listener in Explore to keep '
                  'them here.',
              action: GoToExploreButton(),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: saved.length + 1,
            itemBuilder: (context, i) => i < saved.length
                ? _savedRow(saved[i])
                : const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Tap the heart to remove someone',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _savedRow(String uid) {
    final working = _working.contains(uid);
    return FutureBuilder<AppUserModel?>(
      future: _resolve(uid),
      builder: (context, snap) {
        final user = snap.data;
        final name = user?.safeDisplayName ?? 'Friendify user';
        final photo = (user?.photoURL ?? '').trim();
        final availability = user == null
            ? null
            : UserRepository.instance.listenerAvailabilityForUser(user);
        final online = (availability?.canCallNow ?? false) &&
            !(user?.onlyChatMode ?? false);
        final statusText = user == null
            ? ''
            : '${online ? 'Available now' : availability!.label}'
                ' · ₹${user.listenerRate}/min';
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          decoration: AppPalette.cardDecoration(radius: 16),
          child: Row(
            children: [
              GestureDetector(
                onTap: user == null ? null : () => _openProfile(user),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipOval(
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: photo.isEmpty
                            ? _initialsCircle(name)
                            : Image.network(
                                photo,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _initialsCircle(name),
                              ),
                      ),
                    ),
                    if (online)
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: AppPalette.online,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: user == null ? null : () => _openProfile(user),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.textPrimary,
                        ),
                      ),
                      if (statusText.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (online) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: AppPalette.online,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: online
                                      ? AppPalette.online
                                      : AppPalette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Calling and chat both start from the profile, which knows
              // whether the call needs approval or money first.
              FilledButton(
                key: ValueKey('saved_listener_action_$uid'),
                onPressed: user == null ? null : () => _openProfile(user),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: const StadiumBorder(),
                  backgroundColor: online ? AppPalette.blue : AppPalette.feedBg,
                  foregroundColor:
                      online ? Colors.white : AppPalette.textPrimary,
                ),
                child: Text(online ? 'Call' : 'Chat'),
              ),
              IconButton(
                key: ValueKey('saved_listener_remove_$uid'),
                tooltip: 'Remove from saved',
                onPressed: working ? null : () => _remove(uid),
                icon: working
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.favorite_rounded,
                        color: Color(0xFFE84868),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _initialsCircle(String name) {
    return Container(
      color: AppPalette.blueTint,
      alignment: Alignment.center,
      child: Text(
        _initials(name),
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: AppPalette.blue,
        ),
      ),
    );
  }
}
