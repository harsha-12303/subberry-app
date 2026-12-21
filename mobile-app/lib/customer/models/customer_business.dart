import '../../business/data/business_categories.dart';
import 'customer_membership.dart';

class CustomerBusiness {
  CustomerBusiness.fromMap(Map<String, dynamic> data)
    : id = textValue(data['id']),
      name = textValue(data['name']),
      category = textValue(data['category']),
      logo = textValue(data['logo']),
      cover = textValue(data['cover']),
      about = textValue(data['about']),
      address = textValue(data['address']),
      city = textValue(data['city']),
      phone = textValue(data['phone']),
      email = textValue(data['email']),
      openingHours = textList(data['openingHours']),
      branches = textList(data['branches']),
      createdAt = dateValue(data['createdAt']),
      latitude = (data['latitude'] as num?)?.toDouble(),
      longitude = (data['longitude'] as num?)?.toDouble(),
      featured = data['featured'] == true,
      trending = data['trending'] == true,
      popularity = data['popularity'] as int?,
      checkoutTestMode = data['checkoutTestMode'] != false,
      plans = List.unmodifiable(
        (data['plans'] as List).map(
          (plan) => CustomerPlan.fromMap(objectMap(plan)),
        ),
      );

  final String id,
      name,
      category,
      logo,
      cover,
      about,
      address,
      city,
      phone,
      email;
  final List<String> openingHours;
  final List<String> branches;
  final DateTime? createdAt;
  final double? latitude, longitude;
  final bool featured, trending;
  final bool checkoutTestMode;
  final int? popularity;
  final List<CustomerPlan> plans;

  String get categoryName =>
      canonicalBusinessCategoryName(category) ?? category;
  String get location => city.isNotEmpty ? city : address;
  int get startingPrice =>
      plans.map((plan) => plan.pricePaise).reduce((a, b) => a < b ? a : b);
  double get maximumDiscount =>
      plans.map((plan) => plan.maximumDiscount).reduce((a, b) => a > b ? a : b);
}

typedef CustomerCatalogPage = ({
  List<CustomerBusiness> businesses,
  String? cursor,
});
