import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/category.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/models/shoppinglist.dart';
import 'package:kitchenowl/widgets/sliver_expansion_tile.dart';
import 'package:sliver_tools/sliver_tools.dart';

class SliverCategoryItemGridList<T extends Item> extends StatefulWidget {
  final String name;

  // SliverItemGridList
  final void Function()? onRefresh;
  final Nullable<void Function(T)>? onPressed;
  final Nullable<void Function(T)>? onLongPressed;
  final List<T> items;
  final List<Category>? categories; // forwarded to item page on long press
  final ShoppingList? shoppingList; // forwarded to item page on long press
  final bool Function(T)? selected;
  final bool isLoading;
  final Widget Function(T)? extraOption;
  final bool isSubTitle;
  final bool splitByCategories;

  /// If set, the items of its subcategories are shown below their own titles
  final Category? category;
  final bool isSubcategory;
  final ShoppingListStyle shoppingListStyle;

  const SliverCategoryItemGridList({
    super.key,
    required this.name,
    this.onRefresh,
    this.onPressed,
    this.onLongPressed,
    this.items = const [],
    this.categories,
    this.shoppingList,
    this.selected,
    this.isLoading = false,
    this.extraOption,
    this.isSubTitle = false,
    this.splitByCategories = false,
    this.category,
    this.isSubcategory = false,
    this.shoppingListStyle = const ShoppingListStyle(),
  });

  @override
  State<SliverCategoryItemGridList<T>> createState() =>
      _SliverCategoryItemGridListState<T>();
}

class _SliverCategoryItemGridListState<T extends Item>
    extends State<SliverCategoryItemGridList<T>> {
  @override
  Widget build(BuildContext context) {
    TextStyle? titleTextStyle = Theme.of(context).textTheme.titleLarge;
    if (widget.isSubTitle)
      titleTextStyle = titleTextStyle?.apply(
          fontStyle: FontStyle.italic, fontWeightDelta: -1);
    if (widget.isSubcategory)
      titleTextStyle = Theme.of(context).textTheme.titleMedium;

    List<Widget> list = [];
    final categories = widget.categories?.topLevel ?? const <Category>[];
    final subcategories = widget.category != null
        ? widget.categories?.subcategoriesOf(widget.category!) ?? const []
        : const <Category>[];

    if (widget.splitByCategories) {
      for (int i = 0; i < categories.length + 1; i++) {
        Category? category = i < categories.length ? categories[i] : null;
        final List<T> items = widget.items
            .where((e) =>
                e.category == category ||
                (e.category?.isSubcategoryOf(category) ?? false))
            .toList();
        if (items.isEmpty) continue;

        list.add(SliverCategoryItemGridList(
          name: category?.name ?? AppLocalizations.of(context)!.uncategorized,
          items: items,
          categories: widget.categories,
          shoppingList: widget.shoppingList,
          selected: widget.selected,
          isLoading: widget.isLoading,
          onRefresh: widget.onRefresh,
          onPressed: widget.onPressed,
          isSubTitle: true,
          extraOption: widget.extraOption,
          shoppingListStyle: widget.shoppingListStyle,
        ));
      }
    } else {
      final items = widget.items
          .where((e) => !subcategories.contains(e.category))
          .toList();
      if (items.isNotEmpty || widget.items.isEmpty)
        list.add(SliverItemGridList<T>(
          onRefresh: widget.onRefresh,
          onPressed: widget.onPressed,
          onLongPressed: widget.onLongPressed,
          items: items,
          categories: widget.categories,
          shoppingList: widget.shoppingList,
          selected: widget.selected,
          isLoading: widget.isLoading,
          extraOption: widget.extraOption,
          shoppingListStyle: widget.shoppingListStyle,
        ));
      for (final subcategory in subcategories) {
        final items =
            widget.items.where((e) => e.category == subcategory).toList();
        if (items.isEmpty) continue;

        list.add(SliverCategoryItemGridList<T>(
          key: ValueKey(subcategory.id),
          name: subcategory.shortName,
          items: items,
          categories: widget.categories,
          shoppingList: widget.shoppingList,
          selected: widget.selected,
          isLoading: widget.isLoading,
          onRefresh: widget.onRefresh,
          onPressed: widget.onPressed,
          onLongPressed: widget.onLongPressed,
          isSubcategory: true,
          extraOption: widget.extraOption,
          shoppingListStyle: widget.shoppingListStyle,
        ));
      }
    }

    return SliverExpansionTile(
      title: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          widget.name,
          style: titleTextStyle,
        ),
      ),
      sliver: MultiSliver(children: list),
    );
  }
}
