enum TeamMemberStatus { active, pending, inactive }

class TeamMember {
  const TeamMember({
    required this.id,
    required this.email,
    required this.role,
    required this.dateJoined,
    required this.status,
    this.name,
    this.avatarUrl,
    this.online = false,
    this.deactivated = false,
  });

  final String id;
  final String email;
  final String role;
  final String dateJoined;
  final TeamMemberStatus status;
  final String? name;
  final String? avatarUrl;
  final bool online;
  final bool deactivated;

  TeamMember copyWith({
    String? id,
    String? email,
    String? role,
    String? dateJoined,
    TeamMemberStatus? status,
    String? name,
    String? avatarUrl,
    bool? online,
    bool? deactivated,
  }) {
    return TeamMember(
      id: id ?? this.id,
      email: email ?? this.email,
      role: role ?? this.role,
      dateJoined: dateJoined ?? this.dateJoined,
      status: status ?? this.status,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      online: online ?? this.online,
      deactivated: deactivated ?? this.deactivated,
    );
  }
}
