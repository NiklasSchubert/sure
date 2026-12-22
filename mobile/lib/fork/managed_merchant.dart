/// A merchant with everything the Merchants screen shows and edits; upstream's
/// Merchant only has the name.
class ManagedMerchant {
  static const _providerType = 'ProviderMerchant';

  final String id;
  final String name;
  final String? type;
  final String? color;
  final String? websiteUrl;
  final String? logoUrl;

  /// Where a provider merchant comes from, such as `plaid`.
  final String? source;

  const ManagedMerchant({
    required this.id,
    required this.name,
    this.type,
    this.color,
    this.websiteUrl,
    this.logoUrl,
    this.source,
  });

  factory ManagedMerchant.fromJson(Map<String, dynamic> json) => ManagedMerchant(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString(),
        color: json['color']?.toString(),
        websiteUrl: json['website_url']?.toString(),
        logoUrl: json['logo_url']?.toString(),
        source: json['source']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'color': color,
        'website_url': websiteUrl,
        'logo_url': logoUrl,
        'source': source,
      };

  /// Found by a bank connection or the AI and shared with other families.
  bool get isFromProvider => type == _providerType;
}

List<ManagedMerchant> sortedByName(Iterable<ManagedMerchant> merchants) =>
    [...merchants]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
