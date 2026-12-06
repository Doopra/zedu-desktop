import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';
import '../../../../../helpers/helpers.dart';
import '../../../../../unit/features/dms/fakes/buzz_call_fakes.dart';

class FakeActiveCallNotifier extends ActiveCallNotifier {
  FakeActiveCallNotifier(
    super.ref, {
    required bool isFullPage,
    List<CallParticipant> participants = const [
      CallParticipant(userId: 'ruby', name: 'Ruby'),
    ],
  }) : _fakeState = ActiveCallState(
         status: CallStatus.active,
         remoteUserName: 'Ruby',
         isFullPage: isFullPage,
         participants: participants,
       );

  final ActiveCallState _fakeState;

  @override
  ActiveCallState get state => _fakeState;
}

/// Records the mic and camera toggles and flips its state like the real
/// notifier does once the engine accepts the change.
class ToggleRecordingCallNotifier extends ActiveCallNotifier {
  ToggleRecordingCallNotifier(super.ref, {required bool isFullPage})
    : _fakeState = ActiveCallState(
        status: CallStatus.active,
        remoteUserName: 'Ruby',
        isFullPage: isFullPage,
      );

  ActiveCallState _fakeState;
  final toggles = <String>[];

  @override
  ActiveCallState get state => _fakeState;

  @override
  Future<void> toggleMicrophone() async {
    toggles.add('mic');
    _fakeState = _fakeState.copyWith(isMicMuted: !_fakeState.isMicMuted);
    notifyListeners();
  }

  @override
  Future<void> toggleCamera() async {
    toggles.add('camera');
    _fakeState = _fakeState.copyWith(isCameraOn: !_fakeState.isCameraOn);
    notifyListeners();
  }
}

Widget buildBuzzMeetingViewUnderTest({
  required bool isFullPage,
  List<CallParticipant>? participants,
}) {
  return ProviderScope(
    overrides: [
      activeCallProvider.overrideWith(
        (ref) => participants == null
            ? FakeActiveCallNotifier(ref, isFullPage: isFullPage)
            : FakeActiveCallNotifier(
                ref,
                isFullPage: isFullPage,
                participants: participants,
              ),
      ),
    ],
    // The compact view is a Positioned, so it needs a Stack ancestor.
    child: MaterialApp(
      home: Scaffold(body: Stack(children: const [BuzzMeetingView()])),
    ),
  );
}

void main() {
  group('BuzzMeetingView participant label', () {
    testWidgets('compact view shows "2 participants"', (tester) async {
      await tester.pumpWidget(buildBuzzMeetingViewUnderTest(isFullPage: false));
      await tester.pump();

      expect(find.text('2 participants'), findsOneWidget);
      expect(find.text('2 participant'), findsNothing);
    });

    testWidgets('full-page view shows "2 participants"', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildBuzzMeetingViewUnderTest(isFullPage: true));
      await tester.pump();

      expect(find.text('2 participants'), findsOneWidget);
      expect(find.text('2 participant'), findsNothing);
    });
  });

  testWidgets('video tile avatars use the palette primary (#1280)', (
    tester,
  ) async {
    await tester.pumpWidget(buildBuzzMeetingViewUnderTest(isFullPage: false));
    await tester.pump();

    final colors = tester.element(find.byType(BuzzMeetingView)).colors;
    final avatars = tester
        .widgetList<CircleAvatar>(find.byType(CircleAvatar))
        .where((a) => a.radius == 24)
        .toList();
    expect(avatars, isNotEmpty);
    for (final avatar in avatars) {
      expect(avatar.backgroundColor, colors.primary);
      expect((avatar.child! as Icon).color, colors.onPrimary);
    }
  });

  group('BuzzMeetingView participant count', () {
    const three = [
      CallParticipant(userId: 'ruby', name: 'Ruby'),
      CallParticipant(userId: 'sam', name: 'Sam'),
    ];

    for (final isFullPage in [false, true]) {
      final view = isFullPage ? 'full-page' : 'compact';

      testWidgets('$view view says "1 participant" when alone', (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          buildBuzzMeetingViewUnderTest(
            isFullPage: isFullPage,
            participants: const [],
          ),
        );
        await tester.pump();

        expect(find.text('1 participant'), findsOneWidget);
        expect(find.text('2 participants'), findsNothing);
      });

      testWidgets('$view view counts everyone in a group call', (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          buildBuzzMeetingViewUnderTest(
            isFullPage: isFullPage,
            participants: three,
          ),
        );
        await tester.pump();

        expect(find.text('3 participants'), findsOneWidget);
        expect(find.text('2 participants'), findsNothing);
      });
    }
  });

  group('BuzzMeetingView share screen button', () {
    late FakeBuzzCallRepository repo;
    late FakeBuzzCallService media;
    late ProviderContainer container;

    ActiveCallNotifier calls() => container.read(activeCallProvider);

    /// An active full-page call with Bob, through the real notifier.
    Future<void> pumpActiveCall(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      repo = FakeBuzzCallRepository();
      media = FakeBuzzCallService();
      container = ProviderContainer(
        overrides: [
          buzzRepositoryProvider.overrideWithValue(repo),
          buzzCallServiceProvider.overrideWithValue(media),
          callSignalingProvider.overrideWithValue(FakeCallSignaling()),
          callRingtoneProvider.overrideWithValue(FakeRingtone()),
          authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: Stack(children: const [BuzzMeetingView()])),
          ),
        ),
      );
      await calls().initiateCall(
        remoteUserId: 'bob',
        remoteUserName: 'Bob',
        channelId: 'dm-1',
      );
      await tester.pump();
      media
        ..emit(const BuzzRemoteIdentified(7, 'bob'))
        ..emit(const BuzzRemoteJoined(BuzzChannel.call, 7));
      await tester.pump();
      calls().setFullPage(true);
      await tester.pump();
      expect(calls().state.status, CallStatus.active);
    }

    testWidgets('lists sources, shares the picked one and stops sharing', (
      tester,
    ) async {
      await pumpActiveCall(tester);

      await tester.tap(find.byTooltip('Share screen'));
      await tester.pumpAndSettle();

      expect(find.text('Share your screen'), findsOneWidget);
      expect(find.text('Main display'), findsOneWidget);
      expect(find.text('Slides'), findsOneWidget);

      await tester.tap(find.text('Slides'));
      await tester.pumpAndSettle();

      expect(media.calls, contains('share:42'));
      expect(calls().state.isSharingScreen, isTrue);
      expect(find.byTooltip('Stop sharing'), findsOneWidget);
      expect(find.byIcon(Icons.stop_screen_share_outlined), findsOneWidget);

      await tester.tap(find.byTooltip('Stop sharing'));
      await tester.pumpAndSettle();

      expect(media.calls, contains('stop-share'));
      expect(calls().state.isSharingScreen, isFalse);
      expect(find.byTooltip('Share screen'), findsOneWidget);
    });

    testWidgets('dismissing the picker shares nothing', (tester) async {
      await pumpActiveCall(tester);

      await tester.tap(find.byTooltip('Share screen'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(media.calls.where((c) => c.startsWith('share:')), isEmpty);
      expect(find.byTooltip('Share screen'), findsOneWidget);
    });

    testWidgets('a failed start shows why and keeps the share button', (
      tester,
    ) async {
      await pumpActiveCall(tester);
      media.failScreenShare = true;

      await tester.tap(find.byTooltip('Share screen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main display'));
      await tester.pump();

      expect(find.text("Couldn't start sharing your screen."), findsOneWidget);
      expect(find.byTooltip('Share screen'), findsOneWidget);

      // Let the toast's auto-dismiss timer finish.
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets("shows someone else's shared screen", (tester) async {
      await pumpActiveCall(tester);
      expect(find.byKey(const ValueKey('buzz-remote-screen')), findsNothing);

      media
        ..emit(const BuzzRemoteIdentified(70, 'screen-bob'))
        ..emit(const BuzzRemoteVideoChanged(BuzzChannel.screen, 70, true));
      // The first pump delivers the media events, the second rebuilds.
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('buzz-remote-screen')), findsOneWidget);
      expect(find.byKey(const ValueKey('remote-screen-70')), findsOneWidget);
      expect(find.text("Bob's screen"), findsOneWidget);

      media.emit(const BuzzRemoteVideoChanged(BuzzChannel.screen, 70, false));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('buzz-remote-screen')), findsNothing);
    });
  });

  group('BuzzMeetingView microphone and camera', () {
    late ToggleRecordingCallNotifier notifier;

    Widget buildWithToggles({required bool isFullPage}) {
      return ProviderScope(
        overrides: [
          activeCallProvider.overrideWith((ref) {
            return notifier = ToggleRecordingCallNotifier(
              ref,
              isFullPage: isFullPage,
            );
          }),
        ],
        child: MaterialApp(
          home: Scaffold(body: Stack(children: const [BuzzMeetingView()])),
        ),
      );
    }

    for (final isFullPage in [false, true]) {
      final view = isFullPage ? 'full-page' : 'compact';

      testWidgets('$view mute button toggles the call microphone', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildWithToggles(isFullPage: isFullPage));
        expect(find.byIcon(Icons.mic), findsOneWidget);

        await tester.tap(find.byIcon(Icons.mic));
        await tester.pump();

        expect(notifier.toggles, ['mic']);
        expect(notifier.state.isMicMuted, isTrue);
        expect(find.byIcon(Icons.mic_off), findsOneWidget);
        expect(find.byTooltip('Unmute'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.mic_off));
        await tester.pump();

        expect(notifier.toggles, ['mic', 'mic']);
        expect(find.byIcon(Icons.mic), findsOneWidget);
      });

      testWidgets('$view camera button toggles the call camera', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildWithToggles(isFullPage: isFullPage));
        // Joined without video, so the camera starts off.
        expect(find.byIcon(Icons.videocam_off), findsOneWidget);

        await tester.tap(find.byIcon(Icons.videocam_off));
        await tester.pump();

        expect(notifier.toggles, ['camera']);
        expect(notifier.state.isCameraOn, isTrue);
        expect(find.byIcon(Icons.videocam), findsOneWidget);
        expect(find.byTooltip('Turn camera off'), findsOneWidget);
      });
    }
  });
}
