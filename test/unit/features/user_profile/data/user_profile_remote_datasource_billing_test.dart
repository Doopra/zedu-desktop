import '../../../../helpers/helpers.dart';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class MockApiBaseService extends Mock implements ApiBaseService {}

ApiResponseModel<Map<String, dynamic>> _ok(Object? data) =>
    ApiResponseModel(data: <String, dynamic>{'data': data}, statusCode: 200);

void main() {
  late MockApiBaseService api;
  late UserProfileRemoteDataSourceImpl dataSource;

  setUp(() {
    api = MockApiBaseService();
    dataSource = UserProfileRemoteDataSourceImpl(
      config: const AppConfig(
        apiBaseUrl: 'https://api.example.com',
        usesMockData: false,
      ),
      apiBaseService: api,
    );
  });

  void answer(String path, Future<ApiResponseModel<Map<String, dynamic>>> f) {
    when(() => api.get<Map<String, dynamic>>(path: path)).thenAnswer((_) => f);
  }

  test('reads the plan and payments from the subscription endpoints', () async {
    // Shaped like zedu-be's OrgPlanDetails.
    answer(
      '/subscriptions/current/org-1',
      Future.value(_ok({'name': 'Pro', 'fee': 12, 'status': 'active'})),
    );
    answer(
      '/subscriptions/list/org-1',
      Future.value(
        _ok([
          {
            'id': 'sub-1',
            'name': 'Pro',
            'fee': 12,
            'status': 'paid',
            'start_date': '2026-11-03T10:00:00Z',
          },
        ]),
      ),
    );

    final billing = await dataSource.getBillingInfo(orgId: 'org-1');

    expect(billing.plan, 'Zedu Pro');
    final payment = billing.paymentHistory.single;
    expect(payment.id, 'sub-1');
    expect(payment.description, 'Zedu Pro');
    expect(payment.amount, r'$12.00');
    expect(payment.date, '2026-11-03');
    expect(payment.status, 'paid');
  });

  test('a workspace with no plan is on Free with no payments', () async {
    answer(
      '/subscriptions/current/org-1',
      Future.error(
        const ApiFailure(message: 'not found', kind: ApiFailureKind.notFound),
      ),
    );
    answer('/subscriptions/list/org-1', Future.value(_ok(null)));

    final billing = await dataSource.getBillingInfo(orgId: 'org-1');

    expect(billing.plan, 'Zedu Free');
    expect(billing.paymentHistory, isEmpty);
  });

  test('other failures are reported, not shown as Free', () async {
    answer(
      '/subscriptions/current/org-1',
      Future.error(
        const ApiFailure(message: 'down', kind: ApiFailureKind.server),
      ),
    );

    expect(
      () => dataSource.getBillingInfo(orgId: 'org-1'),
      throwsA(isA<ApiFailure>()),
    );
  });

  test('no workspace means Free, without a request', () async {
    final billing = await dataSource.getBillingInfo();

    expect(billing.plan, 'Zedu Free');
    verifyNever(() => api.get<Map<String, dynamic>>(path: any(named: 'path')));
  });
}
