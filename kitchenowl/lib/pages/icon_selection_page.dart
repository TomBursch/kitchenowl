import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/helpers/named_bytearray.dart';
import 'package:kitchenowl/item_icons.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/widgets/add_item_icon_dialog.dart';

class IconSelectionPage extends StatefulWidget {
  final Item item;
  final Future<List<HouseholdItemIcon>?> householdIcons;
  final Future<String?> Function(NamedByteArray) uploadImage;
  final Future<HouseholdItemIcon?> Function(String name, String filename)
      addIcon;

  const IconSelectionPage({
    super.key,
    required this.item,
    required this.householdIcons,
    required this.uploadImage,
    required this.addIcon,
  });

  static Future<ItemIconChoice?> show(
    BuildContext context,
    Household household,
    Item item,
  ) {
    final api = ApiService.getInstance();
    final icons = api.getHouseholdItemIcons(household);
    return Navigator.of(context).push<ItemIconChoice>(MaterialPageRoute(
      builder: (_) => IconSelectionPage(
        item: item,
        householdIcons: icons,
        uploadImage: api.uploadBytes,
        addIcon: (name, filename) =>
            api.addHouseholdItemIcon(household, name, filename),
      ),
    ));
  }

  @override
  State<IconSelectionPage> createState() => _IconSelectionPageState();
}

class _IconSelectionPageState extends State<IconSelectionPage> {
  final searchController = TextEditingController();
  String filter = '';

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> _addIcon(List<HouseholdItemIcon> icons) async {
    final icon = await showDialog<HouseholdItemIcon>(
      context: context,
      builder: (_) => AddItemIconDialog(
        initialName: widget.item.name,
        existingNames: icons.map((icon) => icon.name).toSet(),
        uploadImage: widget.uploadImage,
        addIcon: widget.addIcon,
      ),
    );
    if (mounted && icon != null) {
      Navigator.of(context).pop((icon: widget.item.icon, customIcon: icon));
    }
  }

  bool _isSelected(Item option) => widget.item.customIcon != null
      ? widget.item.customIcon!.id == option.customIcon?.id
      : option.customIcon == null && option.icon == widget.item.icon;

  void _select(Item option) {
    if (_isSelected(option)) {
      Navigator.of(context).pop((icon: null, customIcon: null));
    } else {
      Navigator.of(context).pop((
        icon: option.customIcon == null ? option.icon : widget.item.icon,
        customIcon: option.customIcon,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item.name),
        actions: [
          if (widget.item.icon != null || widget.item.customIcon != null)
            IconButton(
              icon: const Icon(Icons.not_interested_rounded),
              tooltip: strings.remove,
              onPressed: () =>
                  Navigator.of(context).pop((icon: null, customIcon: null)),
            ),
        ],
      ),
      body: FutureBuilder<List<HouseholdItemIcon>?>(
        future: widget.householdIcons,
        builder: (context, snapshot) {
          final icons = snapshot.data;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SearchTextField(
                        controller: searchController,
                        clearOnSubmit: false,
                        onSearch: (query) async =>
                            setState(() => filter = query.trim().toLowerCase()),
                        textInputAction: TextInputAction.search,
                      ),
                      if (icons != null)
                        TextButton.icon(
                          icon: const Icon(Icons.add_photo_alternate_rounded),
                          label: Text(strings.addHouseholdIcon),
                          onPressed: () => _addIcon(icons),
                        ),
                    ],
                  ),
                ),
              ),
              SliverItemGridList(
                items: [
                  for (final icon in icons ?? const <HouseholdItemIcon>[])
                    if (icon.name.toLowerCase().contains(filter))
                      Item(name: icon.name, customIcon: icon),
                  for (final key in ItemIcons.map.keys)
                    if (key.contains(filter)) Item(name: key, icon: key),
                ],
                selected: _isSelected,
                onLongPressed: const Nullable<void Function(Item)>.empty(),
                shoppingListStyle: const ShoppingListStyle(allRaised: true),
                onPressed: Nullable(_select),
              ),
            ],
          );
        },
      ),
    );
  }
}
