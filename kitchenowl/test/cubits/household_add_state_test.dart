import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/household_add_update/household_add_cubit.dart';
import 'package:kitchenowl/enums/views_enum.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/member.dart';

const owner = Member(id: 1, name: "Owner", username: "owner");
const other = Member(id: 2, name: "Other", username: "other");

const initial = HouseholdAddState(name: "Home", members: [owner]);

/// State right after the household was created
HouseholdAddState createdState() => initial.copyWith(
      created: const Household(id: 1, name: "Home"),
      savedSnapshot: initial.snapshot(),
    );

void main() {
  test("HouseholdAddState is not dirty before the creation", () {
    expect(initial.isDirty(), isFalse);
    expect(initial.copyWith(name: "New").isDirty(), isFalse);
    expect(
      initial.copyWith(savedSnapshot: initial.snapshot(), name: "New")
          .isDirty(),
      isFalse,
    );
  });

  test("HouseholdAddState is not dirty right after the snapshot", () {
    expect(createdState().isDirty(), isFalse);
  });

  test("HouseholdAddState is dirty until the name is reverted", () {
    final changed = createdState().copyWith(name: "New");

    expect(changed.isDirty(), isTrue);
    expect(changed.copyWith(name: "Home").isDirty(), isFalse);
  });

  test("HouseholdAddState is dirty until the view order is reverted", () {
    final changed = createdState().copyWith(
      viewOrdering: ViewsEnum.values.reversed.toList(),
    );

    expect(changed.isDirty(), isTrue);
    expect(
      changed.copyWith(viewOrdering: List.of(ViewsEnum.values)).isDirty(),
      isFalse,
    );
  });

  test("HouseholdAddState is dirty until the members are reverted", () {
    final added = createdState().copyWith(members: [owner, other]);
    final removed = createdState().copyWith(members: []);

    expect(added.isDirty(), isTrue);
    expect(removed.isDirty(), isTrue);
    expect(added.copyWith(members: [owner]).isDirty(), isFalse);
  });
}
