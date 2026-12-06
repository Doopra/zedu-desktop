import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class MockFilesRepository extends Mock implements FilesRepository {}

void main() {
  late MockFilesRepository repository;
  late ProviderContainer container;

  const gone = ApiFailure(message: 'not found', kind: ApiFailureKind.notFound);

  setUp(() {
    repository = MockFilesRepository();
    container = ProviderContainer(
      overrides: [filesRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
  });

  // Riverpod retries a failed provider for about 40 s by default, which kept
  // a missing file's panel loading all that time.
  test('a missing file fails at once, asking the server once', () async {
    when(
      () => repository.fetchFileDetails('f-1'),
    ).thenAnswer((_) async => const Failure(gone));
    container.listen(fileDetailsProvider('f-1'), (_, _) {});

    await expectLater(
      container.read(fileDetailsProvider('f-1').future),
      throwsA(gone),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    verify(() => repository.fetchFileDetails('f-1')).called(1);
  });

  test('file info fails at once too', () async {
    when(
      () => repository.fetchFileInfo('f-1'),
    ).thenAnswer((_) async => const Failure(gone));
    container.listen(fileInfoProvider('f-1'), (_, _) {});

    await expectLater(
      container.read(fileInfoProvider('f-1').future),
      throwsA(gone),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    verify(() => repository.fetchFileInfo('f-1')).called(1);
  });
}
