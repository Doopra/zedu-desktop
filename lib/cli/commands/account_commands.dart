import 'package:zedu/cli/cli.dart';
import 'package:zedu/features/features.dart';

/// Account, profile, organisation, credits, people, presence and Buzz
/// commands. Each goes through the repository or notifier the matching
/// screen uses. Nothing here deletes, invites, removes, pays or changes a
/// password; the writes are ones a test can undo.
final Map<String, CliCommandSpec> accountCliCommands = {
  'profile': CliCommandSpec(
    '--profile',
    'Your profile, as Settings > Account shows it.',
    _profile,
  ),
  'profile-update': CliCommandSpec(
    '--profile-update <title|display_name|name_pronunciation> [<value>]',
    'Change one profile field; leaving the value out clears it.',
    _profileUpdate,
  ),
  'notification-prefs': CliCommandSpec(
    '--notification-prefs',
    "Your desktop notification preferences for the workspace.",
    _notificationPrefs,
  ),
  'notification-feed': CliCommandSpec(
    '--notification-feed [--page <n>] [--org <id>]',
    'A page of the in-app notifications feed, as the Notifications page '
        'shows it.',
    _notificationFeed,
  ),
  'notification-feed-read': CliCommandSpec(
    '--notification-feed-read <notification id>',
    'Mark one notification read on the server, as opening it on the '
        'Notifications page does.',
    _notificationFeedRead,
  ),
  'notification-prefs-set': CliCommandSpec(
    '--notification-prefs-set [--email true|false] [--mode all|mentions|none]',
    'Change your notification preferences for the workspace.',
    _notificationPrefsSet,
  ),
  'security-sessions': CliCommandSpec(
    '--security-sessions',
    'Your sign-in sessions, as Settings > Security lists them.',
    _securitySessions,
  ),
  'login-audit': CliCommandSpec(
    '--login-audit [--page <n>] [--limit <n>]',
    'A page of your sign-in history, newest first.',
    _loginAudit,
  ),
  'org-profile': CliCommandSpec(
    '--org-profile [<org id>]',
    "A workspace's profile (the selected one by default).",
    _orgProfile,
  ),
  'team-members': CliCommandSpec(
    '--team-members [<org id>]',
    "A workspace's members, as Settings > User management lists them.",
    _teamMembers,
  ),
  'team-member-remove': CliCommandSpec(
    '--team-member-remove <user id> [--org <id>]',
    'Remove someone from a workspace (the selected one by default), as '
        'Settings > User management does.',
    _teamMemberRemove,
  ),
  'roles': CliCommandSpec(
    '--roles [<org id>]',
    "A workspace's roles and their permissions.",
    _roles,
  ),
  'billing': CliCommandSpec(
    '--billing',
    'The billing plan and payment history.',
    _billing,
  ),
  'credit-packages': CliCommandSpec(
    '--credit-packages',
    'The AI credit packages on sale.',
    _creditPackages,
  ),
  'credit-usage': CliCommandSpec(
    '--credit-usage',
    "The workspace's AI credit balance.",
    _creditUsage,
  ),
  'credit-report': CliCommandSpec(
    '--credit-report',
    "The workspace's AI credit usage report.",
    _creditReport,
  ),
  'credit-transactions': CliCommandSpec(
    '--credit-transactions',
    "The workspace's AI credit purchases.",
    _creditTransactions,
  ),
  'workspace-invite': CliCommandSpec(
    '--workspace-invite <email>[,<email>...] [--role <role name>]',
    'Invite people to the selected workspace by email, as Invite people '
        'does (role User unless --role names another). Accepting needs the '
        "link in the invitation email; the app can't accept one.",
    _workspaceInvite,
  ),
  'people': CliCommandSpec(
    '--people [--page <n>] [--search <text>]',
    "A page of the workspace's members, as the People tab lists them.",
    _people,
  ),
  'my-status': CliCommandSpec(
    '--my-status',
    'Your presence and custom status, fresh from the server.',
    _myStatus,
  ),
  'set-status': CliCommandSpec(
    '--set-status <text> [--emoji <emoji>] '
        '[--clear-after 30m|1h|today|week|never] '
        '[--pause-notifications true|false]',
    'Set your custom status (cleared after 30 minutes by default).',
    _setStatus,
  ),
  'clear-status': CliCommandSpec(
    '--clear-status',
    'Clear your custom status, keeping your presence.',
    _clearStatus,
  ),
  'set-presence': CliCommandSpec(
    '--set-presence <active|away>',
    'Set your presence to Active or Away.',
    _setPresence,
  ),
  'buzz-meeting-create': CliCommandSpec(
    '--buzz-meeting-create',
    'Create a Buzz meeting for later, as the Buzz page does; prints its link.',
    _buzzMeetingCreate,
  ),
};

// ── Profile ────────────────────────────────────────────────────────────────

UserProfileRepository _profileRepository(CliContext context) =>
    context.container.read(userProfileRepositoryProvider);

Future<Object?> _profile(CliContext context) async {
  await context.orgId();
  final account = await cliResult(_profileRepository(context).getAccount());
  return _accountJson(account);
}

/// Fields `--profile-update` may change. Each may be cleared, and none of
/// them signs anyone in or out or changes who the account is.
const _profileFields = {'title', 'display_name', 'name_pronunciation'};

Future<Object?> _profileUpdate(CliContext context) async {
  final field = context.required(0, 'a field name').replaceAll('-', '_');
  if (!_profileFields.contains(field)) {
    throw CliError(
      '--profile-update can change ${_profileFields.join(', ')}; '
      'not $field.',
      exitCode: CliExit.usage,
    );
  }
  final value = context.args.at(1) ?? '';
  await context.orgId();
  // As the account screen sends it: only the changed field, every other
  // one marked unchanged so it is left out of the request.
  const unchanged = kUnchangedField;
  final changes = ProfileAccount(
    name: unchanged,
    email: unchanged,
    timezone: unchanged,
    displayName: field == 'display_name' ? value : unchanged,
    username: unchanged,
    phoneNumber: unchanged,
    title: field == 'title' ? value : unchanged,
    namePronunciation: field == 'name_pronunciation' ? value : unchanged,
    country: unchanged,
  );
  final repository = _profileRepository(context);
  await cliResult(repository.updateAccount(changes));
  // The update echoes what was sent, so read back what the server holds.
  final saved = await cliResult(repository.getAccount());
  return {'field': field, 'updated': true, 'profile': _accountJson(saved)};
}

Future<Object?> _notificationPrefs(CliContext context) async {
  final orgId = await context.orgId();
  final preferences = await cliResult(
    _profileRepository(context).getNotificationPreferences(orgId: orgId),
  );
  return {'org_id': orgId, ..._preferencesJson(preferences)};
}

Future<Object?> _notificationFeed(CliContext context) async {
  final page = context.args.intOption('page', 1);
  final orgId = await context.orgId();
  final result = await cliResult(
    context.container
        .read(notificationCenterRepositoryProvider)
        .load(orgId, page: page),
  );
  return {
    'org_id': orgId,
    'page': page,
    'has_more': result.hasMore,
    'notifications': [
      for (final n in result.items)
        {
          'id': n.id,
          'title': n.title,
          'message': n.message,
          'sent_at': n.sentAt?.toUtc().toIso8601String(),
          'read': n.serverRead,
          'kind': n.kind.name,
          'channel_id': n.channelId,
          'channel_name': n.channelName,
        },
    ],
  };
}

Future<Object?> _notificationFeedRead(CliContext context) async {
  final id = context.required(0, 'a notification id');
  await context.orgId();
  await cliResult(
    context.container.read(notificationCenterRepositoryProvider).markRead(id),
  );
  return {'id': id, 'read': true};
}

Future<Object?> _notificationPrefsSet(CliContext context) async {
  final email = _boolOption(context, 'email');
  final modeName = context.args.options['mode'];
  final mode = modeName == null ? null : _modeFromName(modeName);
  if (email == null && mode == null) {
    throw const CliError(
      '--notification-prefs-set needs --email true|false or '
      '--mode all|mentions|none.',
      exitCode: CliExit.usage,
    );
  }
  final orgId = await context.orgId();
  final repository = _profileRepository(context);
  // Saved the way the notifications screen saves: the loaded preferences
  // with only the chosen settings changed.
  final current = await cliResult(
    repository.getNotificationPreferences(orgId: orgId),
  );
  await cliResult(
    repository.updateNotificationPreferences(
      orgId: orgId,
      preferences: current.copyWith(emailNotifications: email, mode: mode),
    ),
  );
  final saved = await cliResult(
    repository.getNotificationPreferences(orgId: orgId),
  );
  return {'org_id': orgId, 'updated': true, ..._preferencesJson(saved)};
}

NotificationMode _modeFromName(String name) => switch (name) {
  'all' => NotificationMode.allMessages,
  'mentions' => NotificationMode.mentionsOnly,
  'none' => NotificationMode.none,
  _ => throw CliError(
    '--mode must be all, mentions or none, not "$name".',
    exitCode: CliExit.usage,
  ),
};

String _modeName(NotificationMode mode) => switch (mode) {
  NotificationMode.allMessages => 'all',
  NotificationMode.mentionsOnly => 'mentions',
  NotificationMode.none => 'none',
};

Future<Object?> _securitySessions(CliContext context) async {
  final user = await context.signedInUser();
  await context.orgId();
  final sessions = await cliResult(
    _profileRepository(context).getSecuritySessions(userId: user.id),
  );
  return {
    'sessions': [
      // The session id is the access token's id; it is left out.
      for (final s in sessions)
        {
          'device': s.device,
          'location': s.location,
          'started': s.date,
          'last_active': s.lastActive,
          'status': s.status,
          'live': s.isLive,
          'revocable': s.canRevoke,
        },
    ],
  };
}

Future<Object?> _loginAudit(CliContext context) async {
  final page = context.args.intOption('page', 1);
  final limit = context.args.intOption('limit', 10);
  final user = await context.signedInUser();
  await context.orgId();
  final audit = await cliResult(
    _profileRepository(
      context,
    ).getLoginAudit(userId: user.id, page: page, limit: limit),
  );
  return {
    'page': audit.currentPage,
    'total_pages': audit.totalPages,
    'has_more': audit.hasMore,
    'entries': [
      for (final e in audit.entries)
        {
          'id': e.id,
          'device': e.device,
          'location': e.location,
          'login_at': e.loginAt?.toUtc().toIso8601String(),
          'created_at': e.createdAt?.toUtc().toIso8601String(),
          'live': e.isLive,
        },
    ],
  };
}

// ── Organisation ───────────────────────────────────────────────────────────

/// The org id given as the first value, or the selected workspace's.
Future<String> _orgArgument(CliContext context) async {
  final selected = await context.orgId();
  final given = context.args.at(0)?.trim() ?? '';
  return given.isEmpty ? selected : given;
}

Future<Object?> _orgProfile(CliContext context) async {
  final orgId = await _orgArgument(context);
  final org = await cliResult(
    _profileRepository(context).getOrganization(orgId: orgId),
  );
  return {
    'id': org.id,
    'name': org.name,
    'type': org.natureOfBusiness,
    'country': org.country,
  };
}

Future<Object?> _teamMembers(CliContext context) async {
  final orgId = await _orgArgument(context);
  final members = await cliResult(
    _profileRepository(context).getTeamMembers(orgId: orgId),
  );
  return {
    'org_id': orgId,
    'members': [
      for (final m in members)
        {
          'id': m.id,
          'name': m.name,
          'role': m.role,
          'status': m.status.name,
          'date_joined': m.dateJoined,
        },
    ],
  };
}

Future<Object?> _teamMemberRemove(CliContext context) async {
  final userId = context.required(0, 'the user id to remove');
  final orgId = await context.orgId();
  await cliResult(
    _profileRepository(context).removeMember(userId, orgId: orgId),
  );
  return {'org_id': orgId, 'removed': userId};
}

Future<Object?> _roles(CliContext context) async {
  final orgId = await _orgArgument(context);
  final roles = await cliResult(
    _profileRepository(context).getRolesAndPermissions(orgId: orgId),
  );
  return {
    'org_id': orgId,
    'roles': [
      for (final r in roles)
        {
          'name': r.role,
          'description': r.description,
          'permissions': r.permissions,
        },
    ],
  };
}

Future<Object?> _billing(CliContext context) async {
  final orgId = await context.orgId();
  final billing = await cliResult(
    _profileRepository(context).getBillingInfo(orgId: orgId),
  );
  return {
    'plan': billing.plan,
    'description': billing.description,
    'payments': [
      for (final p in billing.paymentHistory)
        {
          'id': p.id,
          'description': p.description,
          'amount': p.amount,
          'date': p.date,
          'status': p.status,
        },
    ],
  };
}

// ── Credits ────────────────────────────────────────────────────────────────

CreditsRepository _credits(CliContext context) =>
    context.container.read(creditsRepositoryProvider);

Future<Object?> _creditPackages(CliContext context) async {
  await context.orgId();
  final packages = await cliResult(_credits(context).getPackages());
  return {
    'packages': [
      for (final p in packages)
        {
          'id': p.id,
          'name': p.name,
          'price': p.price,
          'credits': p.credits,
          'plan_slug': p.planSlug,
          'free': p.isFree,
        },
    ],
  };
}

Future<Object?> _creditUsage(CliContext context) async {
  final orgId = await context.orgId();
  final usage = await cliResult(_credits(context).getUsage(orgId));
  return {
    'org_id': orgId,
    'balance': usage.balance,
    'total_purchased': usage.totalPurchased,
    'total_consumed': usage.totalConsumed,
  };
}

Future<Object?> _creditReport(CliContext context) async {
  final orgId = await context.orgId();
  final report = await cliResult(_credits(context).getUsageReport(orgId));
  return {
    'org_id': orgId,
    'balance': report.balance,
    'purchased': report.purchased,
    'consumed': report.consumed,
    'period_label': report.periodLabel,
  };
}

Future<Object?> _creditTransactions(CliContext context) async {
  final orgId = await context.orgId();
  final transactions = await cliResult(
    _credits(context).getTransactions(orgId),
  );
  return {
    'org_id': orgId,
    'transactions': [
      for (final t in transactions)
        {
          'id': t.id,
          'amount': t.amount,
          'credits': t.credits,
          'status': t.status,
          'created_at': t.createdAt.toUtc().toIso8601String(),
        },
    ],
  };
}

// ── People ─────────────────────────────────────────────────────────────────

Future<Object?> _people(CliContext context) async {
  final page = context.args.intOption('page', 1);
  final search = context.args.options['search']?.trim() ?? '';
  final orgId = await context.orgId();
  final result = await cliResult(
    context.container
        .read(peopleRepositoryProvider)
        .fetchMembers(orgId: orgId, page: page, search: search),
  );
  return {
    'org_id': orgId,
    'search': search,
    'page': result.currentPage,
    'total_pages': result.totalPages,
    'total_items': result.totalItems,
    'has_more': result.hasMore,
    'members': [
      for (final m in result.members)
        {
          'id': m.id,
          'name': m.name,
          'username': m.username,
          'online': m.online,
          'deactivated': m.deactivated,
        },
    ],
  };
}

// ── Status and presence ────────────────────────────────────────────────────

/// The signed-in user's status as the server now holds it.
Future<Map<String, Object?>> _freshStatus(CliContext context) async {
  await context.signedInUser();
  final auth = context.container.read(authNotifierProvider.notifier);
  await auth.refreshCurrentUser();
  final user = context.container.read(authNotifierProvider).user;
  if (user == null) throw const CliError('Signed out while reading status.');
  final status = user.status;
  return {
    'online': status.online,
    'emoji': status.emoji,
    'text': status.text,
    'expires_at': status.expiresAt?.toUtc().toIso8601String(),
    'pause_notifications': status.pauseNotifications,
    'has_custom_status': status.hasCustomStatus,
  };
}

Future<Object?> _myStatus(CliContext context) async {
  await context.orgId();
  return _freshStatus(context);
}

Future<Object?> _setStatus(CliContext context) async {
  final text = context.required(0, 'the status text');
  final timeout = _timeoutFromName(
    context.args.options['clear-after'] ?? '30m',
  );
  final pause = _boolOption(context, 'pause-notifications') ?? false;
  final emoji = context.args.options['emoji'] ?? '';
  await context.orgId();
  final auth = context.container.read(authNotifierProvider.notifier);
  // As the Set status dialog saves it.
  final saved = await auth.changeStatus(
    icon: emoji,
    text: text,
    timeout: timeout,
    pauseNotifications: pause,
  );
  if (!saved) throw CliError(_authError(context, 'Could not set the status.'));
  return {'updated': true, 'status': await _freshStatus(context)};
}

StatusTimeout _timeoutFromName(String name) => switch (name) {
  '30m' => StatusTimeout.thirtyMinutes,
  '1h' => StatusTimeout.oneHour,
  'today' => StatusTimeout.today,
  'week' => StatusTimeout.thisWeek,
  'never' => StatusTimeout.dontRemove,
  _ => throw CliError(
    '--clear-after must be 30m, 1h, today, week or never, not "$name".',
    exitCode: CliExit.usage,
  ),
};

Future<Object?> _clearStatus(CliContext context) async {
  await context.orgId();
  final auth = context.container.read(authNotifierProvider.notifier);
  final cleared = await auth.clearStatus();
  if (!cleared) {
    throw CliError(_authError(context, 'Could not clear the status.'));
  }
  return {'cleared': true, 'status': await _freshStatus(context)};
}

Future<Object?> _setPresence(CliContext context) async {
  final wanted = context.required(0, 'active or away');
  final online = switch (wanted) {
    'active' => true,
    'away' => false,
    _ => throw CliError(
      '--set-presence takes active or away, not "$wanted".',
      exitCode: CliExit.usage,
    ),
  };
  await context.orgId();
  final before = await _freshStatus(context);
  if (before['online'] == online) {
    return {'changed': false, 'status': before};
  }
  // The app only toggles presence (the avatar menu's Active/Away switch), so
  // toggle when it differs.
  final auth = context.container.read(authNotifierProvider.notifier);
  final result = await auth.toggleOnlineStatus();
  switch (result) {
    case PresenceConfirmed():
      break;
    case PresenceFailed(:final message):
      throw CliError(message);
    case PresenceSkipped():
      throw const CliError('The presence change was not sent.');
  }
  return {'changed': true, 'status': await _freshStatus(context)};
}

String _authError(CliContext context, String fallback) =>
    context.container.read(authNotifierProvider).error ?? fallback;

// ── Buzz ───────────────────────────────────────────────────────────────────

Future<Object?> _buzzMeetingCreate(CliContext context) async {
  await context.orgId();
  // "Create a meeting for later": the request names no participants, so
  // nobody is invited or told.
  final link = await cliResult(
    context.container
        .read(buzzMeetingsProvider.notifier)
        .create(startNow: false),
  );
  return {
    'code': link.pathSegments.isEmpty ? '' : link.pathSegments.last,
    'link': link.toString(),
  };
}

// ── JSON and option helpers ────────────────────────────────────────────────

Map<String, Object?> _accountJson(ProfileAccount account) => {
  'full_name': account.name,
  'display_name': account.displayName,
  'username': account.username,
  'email': account.email,
  'title': account.title,
  'name_pronunciation': account.namePronunciation,
  'timezone': account.timezone,
  'country': account.country,
  'has_avatar': (account.avatarUrl ?? '').isNotEmpty,
};

Map<String, Object?> _preferencesJson(NotificationPreferences p) => {
  'mode': _modeName(p.mode),
  'email_notifications': p.emailNotifications,
  'quiet_hours_enabled': p.quietHoursEnabled,
  'pause_from': formatMinutesOfDay(p.pauseFrom),
  'resume_at': formatMinutesOfDay(p.resumeAt),
  'different_mobile_settings': p.differentMobileSettings,
  'timezone': p.timezone,
};

/// Option [name] as true or false, or null when it isn't given.
bool? _boolOption(CliContext context, String name) {
  final raw = context.args.options[name];
  if (raw == null) return null;
  return switch (raw.toLowerCase()) {
    'true' || 'on' || 'yes' => true,
    'false' || 'off' || 'no' => false,
    _ => throw CliError(
      '--$name must be true or false, not "$raw".',
      exitCode: CliExit.usage,
    ),
  };
}

Future<Object?> _workspaceInvite(CliContext context) async {
  final emails = context
      .required(0, 'an email address')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final role = context.args.options['role'] ?? 'User';
  final orgId = await context.orgId();
  final errors = await context.container
      .read(userProfileNotifierProvider.notifier)
      .inviteMembers(emails: emails, role: role, orgId: orgId);
  final failed = {
    for (final entry in errors.entries)
      if (entry.value != null) entry.key: entry.value,
  };
  if (failed.length == emails.length) {
    throw CliError(failed.values.first ?? 'The invitation failed.');
  }
  return {
    'org_id': orgId,
    'role': role,
    'invited': [
      for (final email in emails)
        if (!failed.containsKey(email)) email,
    ],
    'failed': failed,
  };
}
