import 'dart:io';

import 'package:zedu/core/core.dart';

/// Where the message stores live: one SQLite file per signed-in user under
/// the app's support folder. Registered in the locator at startup by
/// [MessageStoreLocation.register]; without it (tests), nothing is stored.
class MessageStoreLocation {
  const MessageStoreLocation(this.directory);

  final String directory;

  /// The database file for [userId].
  String fileFor(String userId) {
    // User ids are UUIDs; anything else is reduced to a safe file name.
    final safe = userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return '$directory${Platform.pathSeparator}$safe.sqlite';
  }

  /// Finds the app's support folder and registers the location. A failure
  /// is logged and leaves the store off, so the app still starts.
  static Future<void> register() async {
    if (locator.isRegistered<MessageStoreLocation>()) return;
    try {
      final support = await getApplicationSupportDirectory();
      locator.registerSingleton(
        MessageStoreLocation(
          '${support.path}${Platform.pathSeparator}message_store',
        ),
      );
    } catch (error) {
      AppLogger.w(
        'No folder for the message store; messages will not be kept - $error',
        tag: 'MessageStore',
      );
    }
  }
}
