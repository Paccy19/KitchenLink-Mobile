import '../../../core/network/json.dart';

/// A kitchen type from `GET /vendors/types`.
class VendorType {
  const VendorType({
    required this.code,
    required this.label,
    this.description = '',
    this.strengths = const [],
    this.note = '',
    this.defaultCategories = const [],
    this.service = 'food',
    this.listing = '',
  });

  factory VendorType.fromJson(Json json) => VendorType(
        code: str(json['code']),
        label: str(json['label']),
        description: str(json['description']),
        strengths: stringList(json['strengths']),
        note: str(json['note']),
        service: str(json['service']) == 'grocery' ? 'grocery' : 'food',
        listing: str(json['listing']),
        defaultCategories: [
          for (final item in (json['default_categories'] is List ? json['default_categories'] as List : const []))
            if (item is Map && str(item['name']).isNotEmpty) str(item['name']),
        ],
      );

  final String code;
  final String label;
  final String description;
  final List<String> strengths;
  final String note;

  /// 'food' (a kitchen) or 'grocery' (a shop).
  final String service;

  /// Where its products are listed: 'food', 'groceries' or 'marketplace' (a Marketplace shop).
  final String listing;

  /// The sign-up choice it belongs to: 'food', 'grocery' or 'shop' (the website's three).
  String get signUpService => service == 'food' ? 'food' : listing == 'marketplace' ? 'shop' : 'grocery';

  /// The food categories every kitchen of this type gets automatically.
  final List<String> defaultCategories;

  static List<VendorType> listFromPayload(Object? payload) => [
        for (final item in unwrapList(payload, ['vendor_types', 'types'])) VendorType.fromJson(item),
      ];
}
