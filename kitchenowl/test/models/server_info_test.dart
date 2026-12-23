import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/server_info_cubit.dart';

void main() {
  const health = <String, dynamic>{
    "version": 1,
    "min_frontend_version": 1,
  };

  group('ConnectedServerInfoState', () {
    test('disables features the server does not report', () {
      final state = ConnectedServerInfoState.fromJson(health);
      expect(state.shoppinglistOrdering, isFalse);
    });

    test('enables features the server reports', () {
      final state = ConnectedServerInfoState.fromJson(const {
        ...health,
        "shoppinglist_ordering": true,
      });
      expect(state.shoppinglistOrdering, isTrue);
    });
  });
}
