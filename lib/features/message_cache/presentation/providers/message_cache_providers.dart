import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The signed-in user's local message store, or null while signed out, in
/// tests, or when it can't be opened (then nothing is stored).
///
/// Each user has their own file, so one account never sees another's
/// messages. Rebuilt (and the old file closed) when the user changes.
final messageCacheProvider = Provider<MessageCache?>((ref) {
  final userId = ref.watch(
    authNotifierProvider.select(
      (s) => s.status == AuthStatus.authenticated ? s.user?.id : null,
    ),
  );
  if (userId == null || userId.isEmpty) return null;
  try {
    final cache = MessageCache.openForUser(userId);
    if (cache != null) ref.onDispose(cache.close);
    return cache;
  } catch (error) {
    AppLogger.w(
      'Could not open the message store; messages will not be kept - $error',
      tag: 'MessageCache',
    );
    return null;
  }
});

/// Syncs histories into the store; null when there is no store.
final messageSyncServiceProvider = Provider<MessageSyncService?>((ref) {
  final cache = ref.watch(messageCacheProvider);
  if (cache == null) return null;
  return MessageSyncService(
    dmRepository: ref.watch(dmRepositoryProvider),
    channelRepository: ref.watch(channelRepositoryProvider),
    cache: cache,
  );
});
