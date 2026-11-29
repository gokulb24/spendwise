/// A family group. Mirrors the `families/{id}` document shared with the web app.
class Family {
  final String id;
  final String name;
  final String ownerUid;
  final String inviteCode;
  final List<String> memberNames; // tracked people (spending)
  final Map<String, dynamic> members; // uid -> {name,email} (app users)
  final List<String> categories; // custom category list (empty = use defaults)

  /// App users who can only view (e.g. kids, elderly parents). Only the
  /// owner can change this list.
  final List<String> viewers;

  Family({
    required this.id,
    required this.name,
    required this.ownerUid,
    required this.inviteCode,
    required this.memberNames,
    required this.members,
    this.categories = const [],
    this.viewers = const [],
  });

  /// Display name of an app user, e.g. for "Added by Amma".
  String nameOf(String? uid) {
    if (uid == null) return '';
    final v = members[uid];
    return v is Map ? (v['name'] ?? '').toString() : '';
  }

  factory Family.fromMap(String id, Map<String, dynamic> m) => Family(
        id: id,
        name: (m['name'] ?? 'Family') as String,
        ownerUid: (m['ownerUid'] ?? '') as String,
        inviteCode: (m['inviteCode'] ?? '') as String,
        memberNames: ((m['memberNames'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        members: (m['members'] as Map?)?.cast<String, dynamic>() ?? {},
        categories: ((m['categories'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        viewers: ((m['viewers'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}
