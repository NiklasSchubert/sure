class TransactionTag {
  final String id;
  final String name;
  final String? color;

  /// Whether the user may change the family's tags. An older server does not say.
  final bool canEdit;

  TransactionTag({required this.id, required this.name, this.color, this.canEdit = true});

  factory TransactionTag.fromJson(Map<String, dynamic> json) {
    return TransactionTag(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      color: json['color']?.toString(),
      canEdit: json['can_edit'] != false,
    );
  }
}
