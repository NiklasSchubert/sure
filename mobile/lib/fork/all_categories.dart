import 'api/fork_api_client.dart';
import 'category_edit_service.dart';

/// Every page of the categories, answered as upstream's CategoriesService does
/// for one of them.
Future<Map<String, dynamic>> getAllCategories({required String accessToken}) async {
  try {
    final categories = await CategoryEditService().fetchAll(accessToken: accessToken);
    return {'success': true, 'categories': categories};
  } on ForkApiException catch (e) {
    return {
      'success': false,
      'error': e.isUnauthorized ? 'unauthorized' : 'Failed to fetch categories',
    };
  }
}
