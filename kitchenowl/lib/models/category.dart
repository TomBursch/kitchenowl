import 'model.dart';

class Category extends Model {
  final int? id;

  /// For subcategories this includes the parent, e.g. "Drinks > Tea"
  final String name;
  final String shortName;
  final int ordering;
  final int? parentId;

  const Category({
    this.id,
    this.name = "",
    String? shortName,
    this.ordering = 0,
    this.parentId,
  }) : shortName = shortName ?? name;

  factory Category.fromJson(Map<String, dynamic> map) => Category(
        id: map['id'],
        name: map['name'] ?? "",
        shortName: map['short_name'],
        ordering: map['ordering'] ?? -1,
        parentId: map['parent_id'],
      );

  @override
  List<Object?> get props => [id, name, shortName, ordering, parentId];

  @override
  Map<String, dynamic> toJson() => {
        "name": name,
        "ordering": ordering,
      };

  @override
  Map<String, dynamic> toJsonWithId() => toJson()
    ..addAll({
      "id": id,
      "short_name": shortName,
      "parent_id": parentId,
    });

  /// A new [name] is the name without the parent
  Category copyWith({String? name, int? ordering}) => Category(
        id: id,
        name: name ?? this.name,
        shortName: name ?? shortName,
        ordering: ordering ?? this.ordering,
        parentId: parentId,
      );

  bool isSubcategoryOf(Category? other) =>
      parentId != null && parentId == other?.id;
}

extension CategoryListExtension on List<Category> {
  /// All categories that aren't shown as part of another one
  List<Category> get topLevel {
    final ids = map((e) => e.id).toSet();

    return where((e) => e.parentId == null || !ids.contains(e.parentId))
        .toList();
  }

  List<Category> subcategoriesOf(Category category) =>
      where((e) => e.isSubcategoryOf(category)).toList();

  /// Subcategories right after their parent, otherwise the order is kept
  List<Category> get asTree =>
      topLevel.expand((e) => [e, ...subcategoriesOf(e)]).toList();
}
