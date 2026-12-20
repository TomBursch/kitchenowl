import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/widgets/shopping_list/sliver_shopinglist_item_view.dart';

void main() {
  test('hides recent items category when the configured count is zero', () {
    expect(
      shouldShowRecentItemsCategory(
        recentItemsCount: 0,
        hasRecentItems: true,
        isLoading: true,
      ),
      isFalse,
    );
  });

  test('shows recent items while loading when the configured count is positive',
      () {
    expect(
      shouldShowRecentItemsCategory(
        recentItemsCount: 5,
        hasRecentItems: false,
        isLoading: true,
      ),
      isTrue,
    );
  });
}
