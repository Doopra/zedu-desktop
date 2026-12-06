import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

abstract interface class WorkspaceRemoteDataSource {
  /// The organisations the signed-in user belongs to.
  Future<List<Workspace>> getOrganisations();
}

class WorkspaceRemoteDataSourceImpl implements WorkspaceRemoteDataSource {
  WorkspaceRemoteDataSourceImpl({required ApiBaseService apiBaseService})
    : _api = apiBaseService;

  final ApiBaseService _api;

  static const _tag = 'WorkspaceRemoteDataSource';

  @override
  Future<List<Workspace>> getOrganisations() async {
    final response = await _api.get<Map<String, dynamic>>(
      path: '/users/organisations',
    );
    final data = response.data['data'] as List<dynamic>? ?? [];

    final workspaceRequests = <Future<Workspace>>[];
    for (var item in data) {
      if (item is Map<String, dynamic>) {
        final rawId = item['id'];
        final id = rawId is String
            ? rawId.trim()
            : (rawId?.toString().trim() ?? '');
        if (id.isEmpty) {
          // Without an id the workspace cannot be selected or addressed.
          // Skipping it is better than collapsing every id-less
          // organisation onto one shared workspace id.
          AppLogger.w('Skipping organisation without an id', tag: _tag);
          continue;
        }
        workspaceRequests.add(_createWorkspace(item, id));
      }
    }
    return Future.wait(workspaceRequests);
  }

  Future<Workspace> _createWorkspace(
    Map<String, dynamic> item,
    String id,
  ) async {
    return Workspace(
      id: id,
      name: item['name'] as String? ?? 'Workspace',
      avatar: item['logo_url'] as String? ?? '',
      membersCount: await _memberCountOrFallback(item, id),
    );
  }

  /// The organisation's member total. A failed or malformed count for one
  /// organisation falls back to the size of the embedded `Users` list, so it
  /// can't fail the whole workspace list.
  Future<int> _memberCountOrFallback(
    Map<String, dynamic> item,
    String id,
  ) async {
    try {
      return await _fetchMemberCount(id);
    } catch (error) {
      AppLogger.w('Could not load the member count for $id: $error', tag: _tag);
      return (item['Users'] as List<dynamic>?)?.length ?? 0;
    }
  }

  Future<int> _fetchMemberCount(String orgId) async {
    final response = await _api.get<Map<String, dynamic>>(
      path: '/organisations/$orgId/users',
      queryParameters: const {'page': 1, 'limit': 1},
    );
    var pagination = response.data['pagination'];
    if (pagination is List) {
      pagination = pagination.isEmpty ? null : pagination.first;
    }
    if (pagination is! Map) {
      throw const FormatException(
        'Member list response is missing pagination data',
      );
    }

    final count = int.tryParse(pagination['total_items']?.toString() ?? '');
    if (count == null || count < 0) {
      throw const FormatException(
        'Member list response has an invalid total item count',
      );
    }
    return count;
  }
}
