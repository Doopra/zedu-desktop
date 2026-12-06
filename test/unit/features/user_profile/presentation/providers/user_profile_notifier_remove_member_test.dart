import '../../../../../helpers/helpers.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _MockRepo extends Mock implements UserProfileRepository {}

class _MockStorage extends Mock implements SecureStorageService {}

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState(
    selectedWorkspace: Workspace(id: 'org-1', name: 'Workspace', avatar: ''),
  );
}

class _NoWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState();
}

/// Answers `GET /organisations/{orgId}/roles` with [roles].
ApiBaseService _rolesApi(AppConfig config, List<Map<String, dynamic>> roles) {
  final dio = Dio(BaseOptions(baseUrl: config.apiBaseUrl));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response<Map<String, dynamic>>(
          requestOptions: options,
          data: {'data': roles},
        ),
      ),
    ),
  );
  return ApiBaseService(config: config, dio: dio);
}

const _owner = TeamMember(
  id: 'user-1',
  email: 'owner@zedu.test',
  role: 'Owner',
  dateJoined: '2026-01-01',
  status: TeamMemberStatus.active,
);

void main() {
  group('UserProfileNotifier.removeMember (#581)', () {
    late _MockRepo repo;

    setUp(() {
      repo = _MockRepo();
      final config = AppConfig(
        apiBaseUrl: 'https://api.example.com',
        usesMockData: false,
      );
      final storage = _MockStorage();
      when(() => storage.readData(any())).thenAnswer((_) async => null);
      locator
        ..registerSingleton<AppConfig>(config)
        ..registerSingleton<SecureStorageService>(storage)
        ..registerSingleton<ApiBaseService>(_rolesApi(config, const []));

      when(
        () => repo.getAccount(),
      ).thenAnswer((_) async => Success(ProfileAccount.empty()));
      when(
        () => repo.getNotificationPreferences(orgId: any(named: 'orgId')),
      ).thenAnswer((_) async => Success(NotificationPreferences.empty()));
      when(
        () => repo.getSecuritySessions(userId: any(named: 'userId')),
      ).thenAnswer((_) async => Success(<SecuritySession>[]));
      when(() => repo.getOrganization(orgId: any(named: 'orgId'))).thenAnswer(
        (_) async => const Success(
          OrganizationProfile(
            id: '',
            name: '',
            natureOfBusiness: '',
            country: '',
          ),
        ),
      );
      when(
        () => repo.getTeamMembers(orgId: any(named: 'orgId')),
      ).thenAnswer((_) async => const Success<List<TeamMember>>([_owner]));
      when(
        () => repo.getRolesAndPermissions(orgId: any(named: 'orgId')),
      ).thenAnswer((_) async => Success(<RolePermission>[]));
      when(
        () => repo.getBillingInfo(orgId: any(named: 'orgId')),
      ).thenAnswer((_) async => Success(BillingInfo.empty()));
    });

    tearDown(() async => locator.reset());

    Future<ProviderContainer> loaded({bool withWorkspace = true}) async {
      final container = ProviderContainer(
        overrides: [
          userProfileRepositoryProvider.overrideWithValue(repo),
          workspaceProvider.overrideWith(
            withWorkspace
                ? _FakeWorkspaceNotifier.new
                : _NoWorkspaceNotifier.new,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(userProfileNotifierProvider, (_, _) {});
      while (container.read(userProfileNotifierProvider).isLoading) {
        await Future<void>.delayed(Duration.zero);
      }
      return container;
    }

    test('removes the member from the selected organisation', () async {
      when(
        () => repo.removeMember(any(), orgId: any(named: 'orgId')),
      ).thenAnswer((_) async => const Success(null));
      final container = await loaded();

      await container
          .read(userProfileNotifierProvider.notifier)
          .removeMember('user-1');

      verify(() => repo.removeMember('user-1', orgId: 'org-1')).called(1);
      final state = container.read(userProfileNotifierProvider);
      expect(state.teamMembers, isEmpty);
      expect(state.error, isNull);
      expect(state.isSaving, isFalse);
    });

    test('sends nothing and shows an error without a workspace', () async {
      final container = await loaded(withWorkspace: false);

      await container
          .read(userProfileNotifierProvider.notifier)
          .removeMember('user-1');

      verifyNever(() => repo.removeMember(any(), orgId: any(named: 'orgId')));
      final state = container.read(userProfileNotifierProvider);
      expect(state.error, isNotNull);
      expect(state.isSaving, isFalse);
    });
  });
}
