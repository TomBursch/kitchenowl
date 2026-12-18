import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/services/api/api_service.dart';

/// Lets the user type or dictate free text, asks the server's LLM for the
/// items in it and returns the items the user keeps selected.
class ShoppinglistParsePage extends StatefulWidget {
  final ShoppingList shoppinglist;

  const ShoppinglistParsePage({
    super.key,
    required this.shoppinglist,
  });

  @override
  _ShoppinglistParsePageState createState() => _ShoppinglistParsePageState();
}

class _ShoppinglistParsePageState extends State<ShoppinglistParsePage> {
  final TextEditingController controller = TextEditingController();
  List<ItemWithDescription>? items;
  Set<int> selected = {};

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final res =
        await ApiService.getInstance().parseItems(widget.shoppinglist, text);
    if (!mounted) return;
    if (res == null) {
      showSnackbar(
        context: context,
        content: Text(AppLocalizations.of(context)!.error),
        width: null,
      );
      return;
    }
    setState(() {
      items = res;
      selected = Set.of(List.generate(res.length, (i) => i));
    });
  }

  void _add() {
    final result = [
      for (final (i, item) in (items ?? const <ItemWithDescription>[]).indexed)
        if (selected.contains(i)) item,
    ];
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final items = this.items;

    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.itemsAddFromText),
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 2000,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText:
                        AppLocalizations.of(context)!.itemsAddFromTextHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                LoadingElevatedButton(
                  onPressed: _find,
                  child: Text(
                    AppLocalizations.of(context)!.itemsAddFromTextFind,
                  ),
                ),
                if (items != null && items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      AppLocalizations.of(context)!.itemsAddFromTextNone,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (items != null && items.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  for (final (i, item) in items.indexed)
                    CheckboxListTile(
                      value: selected.contains(i),
                      title: Text(item.name),
                      subtitle: item.description.isNotEmpty
                          ? Text(item.description)
                          : null,
                      onChanged: (value) => setState(() {
                        if (value ?? false) {
                          selected.add(i);
                        } else {
                          selected.remove(i);
                        }
                      }),
                    ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: selected.isEmpty ? null : _add,
                    child: Text(
                      AppLocalizations.of(context)!
                          .itemsAddNumber(selected.length),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
