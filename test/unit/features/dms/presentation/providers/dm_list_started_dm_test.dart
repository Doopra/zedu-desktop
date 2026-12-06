import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _FakeDmListNotifier extends DmListNotifier {
  _FakeDmListNotifier(this._conversations);

  final List<DmConversation> _conversations;

  @override
  Future<List<DmConversation>> build() async => _conversations;
}

DmConversation _row(String channelId, String participantId) => DmConversation(
  channelId: channelId,
  username: 'User $participantId',
  participantId: participantId,
  previewMessage: '',
  unreadCount: 0,
);

void main() {
  late ProviderContainer container;

  setUp(() async {
    container = ProviderContainer(
      overrides: [
        dmListProvider.overrideWith(
          () => _FakeDmListNotifier([
            _row('dm-1', 'user-1'),
            // Someone you haven't messaged yet: no channel.
            _row('', 'user-2'),
            _row('dm-3', 'user-3'),
          ]),
        ),
      ],
    );
    await container.read(dmListProvider.future);
  });

  tearDown(() => container.dispose());

  List<String> rows() => [
    for (final c in container.read(dmListProvider).value!)
      '${c.participantId}:${c.channelId}',
  ];

  test('a started DM takes its placeholder row, in place', () {
    container
        .read(dmListProvider.notifier)
        .replaceStarted(_row('', 'user-2').withChannel('dm-2'));

    expect(rows(), ['user-1:dm-1', 'user-2:dm-2', 'user-3:dm-3']);
  });

  test('a started DM already added by a realtime event stays listed once', () {
    final notifier = container.read(dmListProvider.notifier);
    notifier.applyRealtimeUpdate({
      'channel_id': 'dm-2',
      'participant_id': 'user-2',
      'username': 'User user-2',
    });
    notifier.replaceStarted(_row('', 'user-2').withChannel('dm-2'));

    expect(rows(), ['user-2:dm-2', 'user-1:dm-1', 'user-3:dm-3']);
  });

  test('a realtime event for a new DM replaces the placeholder row', () {
    container.read(dmListProvider.notifier).applyRealtimeUpdate({
      'channel_id': 'dm-2',
      'participant_id': 'user-2',
      'username': 'User user-2',
    });

    expect(rows(), ['user-2:dm-2', 'user-1:dm-1', 'user-3:dm-3']);
  });
}
