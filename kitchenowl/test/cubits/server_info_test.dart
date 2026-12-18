import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/server_info_cubit.dart';

void main() {
  group('ConnectedServerInfoState', () {
    test('reads the LLM feature flags', () {
      final state = ConnectedServerInfoState.fromJson({
        'version': 100,
        'min_frontend_version': 100,
        'llm_recipe_generation': true,
        'llm_item_parsing': true,
      });
      expect(state.llmRecipeGeneration, isTrue);
      expect(state.llmItemParsing, isTrue);
    });

    test('LLM item parsing is off when the server does not report it', () {
      final state = ConnectedServerInfoState.fromJson({
        'version': 100,
        'min_frontend_version': 100,
      });
      expect(state.llmItemParsing, isFalse);
    });
  });
}
