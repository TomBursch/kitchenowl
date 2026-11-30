import 'package:material_ui/material_ui.dart';
import 'package:kitchenowl/helpers/named_bytearray.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/models/item.dart';

class AddItemIconDialog extends StatefulWidget {
  final String initialName;
  final Set<String> existingNames;
  final Future<String?> Function(NamedByteArray) uploadImage;
  final Future<HouseholdItemIcon?> Function(String name, String filename)
      addIcon;

  const AddItemIconDialog({
    super.key,
    required this.initialName,
    required this.existingNames,
    required this.uploadImage,
    required this.addIcon,
  });

  @override
  State<AddItemIconDialog> createState() => _AddItemIconDialogState();
}

class _AddItemIconDialogState extends State<AddItemIconDialog> {
  late String name = widget.initialName.trim();
  NamedByteArray? image;
  String? uploadedFilename;
  bool saving = false;
  bool failed = false;

  Future<void> _save() async {
    setState(() {
      saving = true;
      failed = false;
    });
    HouseholdItemIcon? icon;
    try {
      final filename = uploadedFilename ??= await widget.uploadImage(image!);
      if (filename != null) icon = await widget.addIcon(name, filename);
    } on Exception {
      // A failed request leaves the form open so it can be retried.
    }
    if (!mounted) return;
    if (icon != null) {
      Navigator.of(context).pop(icon);
    } else {
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final duplicate = widget.existingNames.contains(name);
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: Text(strings.addHouseholdIcon),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AbsorbPointer(
                absorbing: saving,
                child: ImageSelector(
                  image: image,
                  padding: const EdgeInsets.only(bottom: 16),
                  setImage: (file) {
                    if (!mounted) return;
                    setState(() {
                      image = file;
                      uploadedFilename = null;
                      failed = false;
                    });
                  },
                ),
              ),
              TextFormField(
                initialValue: widget.initialName,
                enabled: !saving,
                maxLength: 128,
                onChanged: (text) => setState(() => name = text.trim()),
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: strings.name,
                  errorText: duplicate ? strings.iconNameInUse : null,
                ),
              ),
              if (failed)
                Text(strings.addHouseholdIconFailed,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
          LoadingFilledButton(
            onPressed: image?.isNotEmpty == true &&
                    name.isNotEmpty &&
                    name.length <= 128 &&
                    !duplicate &&
                    !saving
                ? _save
                : null,
            child: Text(strings.add),
          ),
        ],
      ),
    );
  }
}
