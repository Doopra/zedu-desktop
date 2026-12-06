const onlinePresenceKeys = ['online', 'is_online'];
const deactivatedPresenceKeys = ['is_deactivated', 'deactivated'];

/// Returns the first recognized flag, keeping missing values distinct from false.
bool? readPresenceFlag(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    switch (value is String ? value.trim().toLowerCase() : value) {
      case true || 1 || 'true' || '1':
        return true;
      case false || 0 || 'false' || '0':
        return false;
    }
  }
  return null;
}
