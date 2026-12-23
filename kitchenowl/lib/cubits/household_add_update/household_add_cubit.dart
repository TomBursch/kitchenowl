import 'package:collection/collection.dart';
import 'package:kitchenowl/enums/views_enum.dart';
import 'package:kitchenowl/helpers/named_bytearray.dart';
import 'package:kitchenowl/models/household.dart';
import 'package:kitchenowl/models/member.dart';
import 'package:kitchenowl/models/nullable.dart';
import 'package:kitchenowl/models/user.dart';
import 'package:kitchenowl/services/api/api_service.dart';

import 'household_add_update_cubit.dart';

class HouseholdAddCubit extends HouseholdAddUpdateCubit<HouseholdAddState> {
  HouseholdAddCubit(String? locale, User user)
      : super(HouseholdAddState(
          members: [Member.fromUser(user, admin: true)],
        )) {
    ApiService.getInstance()
        .getSupportedLanguages()
        .then((value) => emit(state.copyWith(
              supportedLanguages: value,
              language: Nullable(state.language ??
                  ((value?.containsKey(locale) ?? false) ? locale : null)),
            )));
  }

  @override
  void setName(String name) {
    emit(state.copyWith(name: name));
  }

  @override
  void setImage(NamedByteArray image) {
    emit(state.copyWith(image: image));
  }

  @override
  void setView(ViewsEnum view, bool value) {
    if (view == ViewsEnum.planner) {
      emit(state.copyWith(featurePlanner: value));
    }
    if (view == ViewsEnum.balances) {
      emit(state.copyWith(featureExpenses: value));
    }
  }

  @override
  void reorderView(int oldIndex, int newIndex) {
    final l = List.of(state.viewOrdering);
    l.insert(newIndex, l.removeAt(oldIndex));
    emit(state.copyWith(viewOrdering: l));
  }

  @override
  void resetViewOrder() {
    emit(state.copyWith(viewOrdering: ViewsEnum.values));
  }

  void removeMember(Member member) {
    if (member.hasAdminRights()) return;
    final l = List.of(state.members);
    emit(state.copyWith(
      members: l..removeWhere((m) => m.id == member.id),
    ));
  }

  void addMember(Member member) {
    final l = List.of(state.members);
    emit(state.copyWith(
      members: l..add(member),
    ));
  }

  Future<Household?> create() async {
    final _state = state;
    if (!_state.isValid()) return null;
    String? image;
    if (_state.image != null) {
      image = _state.image!.isEmpty
          ? ''
          : await ApiService.getInstance().uploadBytes(_state.image!);
    }

    final household = await ApiService.getInstance().addHousehold(Household(
      id: 0,
      name: _state.name,
      image: image,
      language: _state.language,
      currency: _state.currency,
      featurePlanner: _state.featurePlanner,
      featureExpenses: _state.featureExpenses,
      viewOrdering: _state.viewOrdering,
      member: _state.members,
    ));

    if (household != null) {
      emit(state.copyWith(
        created: household,
        savedSnapshot: _state.snapshot(),
      ));
    }

    return household;
  }

  /// Saves the changes made after the creation of the household.
  /// Returns true when everything was saved.
  Future<bool> save() async {
    final current = state;
    final household = current.created;
    final saved = current.savedSnapshot;
    if (household == null || saved == null || !current.isValid()) {
      return false;
    }

    String? image;
    if (current.image != null && current.image != saved.image) {
      image = current.image!.isEmpty
          ? ''
          : await ApiService.getInstance().uploadBytes(current.image!);
      if (image == null) return false;
    }

    final updated = household.copyWith(
      name: current.name,
      image: image,
      language: current.language,
      currency: current.currency,
      featurePlanner: current.featurePlanner,
      featureExpenses: current.featureExpenses,
      viewOrdering: current.viewOrdering,
    );
    if (!await ApiService.getInstance().updateHousehold(updated)) {
      return false;
    }

    final savedIds = saved.members.map((e) => e.id).toSet();
    final currentIds = current.members.map((e) => e.id).toSet();
    for (final member
        in saved.members.where((e) => !currentIds.contains(e.id))) {
      if (!await ApiService.getInstance()
          .removeHouseholdMember(updated, member)) {
        return false;
      }
    }
    for (final member
        in current.members.where((e) => !savedIds.contains(e.id))) {
      if (!await ApiService.getInstance()
          .putHouseholdMember(updated, member)) {
        return false;
      }
    }

    emit(state.copyWith(
      created: updated,
      savedSnapshot: current.snapshot(),
    ));

    return true;
  }

  @override
  Future<void> setLanguage(String? langCode) {
    // The server sets the language of an existing household only once
    if (state.created?.language?.isNotEmpty ?? false) return Future.value();

    emit(state.copyWith(
      language: Nullable(langCode),
      currency: Nullable(langCode),
    ));

    return Future.value();
  }

  @override
  Future<void> setCurrency(String? currency) {
    emit(state.copyWith(currency: Nullable(currency)));

    return Future.value();
  }
}

class HouseholdAddState extends HouseholdAddUpdateState {
  final NamedByteArray? image;
  final List<Member> members;

  /// The household once it was created on the server.
  final Household? created;

  /// The values as last saved on the server.
  final HouseholdAddState? savedSnapshot;

  const HouseholdAddState({
    super.name = "",
    this.image,
    super.language,
    super.currency,
    super.featurePlanner = true,
    super.featureExpenses = true,
    super.viewOrdering = ViewsEnum.values,
    super.supportedLanguages,
    this.members = const [],
    this.created,
    this.savedSnapshot,
  });

  HouseholdAddState copyWith({
    String? name,
    NamedByteArray? image,
    Nullable<String>? language,
    Nullable<String>? currency,
    bool? featurePlanner,
    bool? featureExpenses,
    List<ViewsEnum>? viewOrdering,
    Map<String, String>? supportedLanguages,
    List<Member>? members,
    Household? created,
    HouseholdAddState? savedSnapshot,
  }) =>
      HouseholdAddState(
        name: name ?? this.name,
        image: image ?? this.image,
        language: (language ?? Nullable(this.language)).value,
        currency: (currency ?? Nullable(this.currency)).value,
        featurePlanner: featurePlanner ?? this.featurePlanner,
        featureExpenses: featureExpenses ?? this.featureExpenses,
        viewOrdering: viewOrdering ?? this.viewOrdering,
        supportedLanguages: supportedLanguages ?? this.supportedLanguages,
        members: members ?? this.members,
        created: created ?? this.created,
        savedSnapshot: savedSnapshot ?? this.savedSnapshot,
      );

  /// The editable values of this state, without the creation data.
  HouseholdAddState snapshot() => HouseholdAddState(
        name: name,
        image: image,
        language: language,
        currency: currency,
        featurePlanner: featurePlanner,
        featureExpenses: featureExpenses,
        viewOrdering: viewOrdering,
        members: members,
      );

  @override
  List<Object?> get props =>
      super.props + [image, members, created, savedSnapshot];

  bool isValid() => name.replaceAll(" ", "").isNotEmpty;

  /// True when the household was created and differs from the saved values.
  bool isDirty() {
    final saved = savedSnapshot;
    if (created == null || saved == null) return false;

    return name != saved.name ||
        image != saved.image ||
        language != saved.language ||
        currency != saved.currency ||
        featurePlanner != saved.featurePlanner ||
        featureExpenses != saved.featureExpenses ||
        !const ListEquality().equals(viewOrdering, saved.viewOrdering) ||
        !const ListEquality().equals(
          members.map((e) => e.id).toList(),
          saved.members.map((e) => e.id).toList(),
        );
  }
}
