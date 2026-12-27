import 'package:http/http.dart' as http;

import '../services/response_list_parser.dart';
import 'api/fork_api_client.dart';

class HouseholdMember {
  final String id;
  final String name;
  final String role;

  /// Whether the signed-in user may remove this member.
  final bool isRemovable;

  const HouseholdMember({
    required this.id,
    required this.name,
    required this.role,
    required this.isRemovable,
  });

  factory HouseholdMember.fromJson(Map<String, dynamic> json) => HouseholdMember(
        id: json['id'] as String,
        name: json['name'] as String,
        role: json['role'] as String,
        isRemovable: json['removable'] == true,
      );
}

class HouseholdInvitation {
  final String id;
  final String email;
  final String role;
  final DateTime expiresAt;

  /// To pass on. Only a self-hosted server hands it out.
  final String? link;

  const HouseholdInvitation({
    required this.id,
    required this.email,
    required this.role,
    required this.expiresAt,
    required this.link,
  });

  factory HouseholdInvitation.fromJson(Map<String, dynamic> json) => HouseholdInvitation(
        id: json['id'] as String,
        email: json['email'] as String,
        role: json['role'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String).toLocal(),
        link: json['url'] as String?,
      );
}

class HouseholdInvitations {
  final List<HouseholdInvitation> pending;

  /// What the signed-in user may invite as. Empty for all but admins.
  final List<String> offeredRoles;

  const HouseholdInvitations({required this.pending, required this.offeredRoles});

  bool get isManageable => offeredRoles.isNotEmpty;
}

/// What became of one address.
class InvitationResult {
  final String email;
  final String status;

  /// Why it could not be invited.
  final String? reason;

  const InvitationResult({required this.email, required this.status, required this.reason});

  factory InvitationResult.fromJson(Map<String, dynamic> json) => InvitationResult(
        email: json['email'] as String,
        status: json['status'] as String,
        reason: json['detail'] as String?,
      );

  bool get hasFailed => status == 'invalid';

  /// Invited, but the server sends no mail.
  bool get needsLink => status == 'link_only';
}

/// Every method throws [ForkApiException].
class HouseholdMembersService {
  static const _membersPath = '/api/v1/family_members';
  static const _invitationsPath = '/api/v1/family_invitations';

  final ForkApiClient _api;

  HouseholdMembersService({http.Client? client}) : _api = ForkApiClient(client: client);

  Future<List<HouseholdMember>> fetchMembers({required String accessToken}) async {
    final body = await _api.get(_membersPath, accessToken: accessToken);
    return extractJsonObjectList(body, key: 'family_members')
        .map(HouseholdMember.fromJson)
        .toList();
  }

  Future<void> removeMember({required String accessToken, required String memberId}) =>
      _api.delete('$_membersPath/${Uri.encodeComponent(memberId)}', accessToken: accessToken);

  Future<HouseholdInvitations> fetchInvitations({required String accessToken}) async {
    final body = await _api.get(_invitationsPath, accessToken: accessToken);
    final offeredRoles = body is Map ? body['offered_roles'] : null;
    return HouseholdInvitations(
      pending: extractJsonObjectList(body, key: 'family_invitations')
          .map(HouseholdInvitation.fromJson)
          .toList(),
      offeredRoles: offeredRoles is List ? offeredRoles.whereType<String>().toList() : const [],
    );
  }

  /// [emails] as typed, with one address or several.
  Future<List<InvitationResult>> invite({
    required String accessToken,
    required String emails,
    required String role,
  }) async {
    final body = await _api.post(
      _invitationsPath,
      accessToken: accessToken,
      body: {'emails': emails, 'role': role},
    );
    return extractJsonObjectList(body, key: 'results').map(InvitationResult.fromJson).toList();
  }

  Future<void> cancelInvitation({required String accessToken, required String invitationId}) =>
      _api.delete(
        '$_invitationsPath/${Uri.encodeComponent(invitationId)}',
        accessToken: accessToken,
      );

  /// Deletes all data of the household in the background and loads sample data.
  Future<void> resetWithSampleData({required String accessToken}) =>
      _api.post('/api/v1/users/reset/sample_data', accessToken: accessToken);
}
