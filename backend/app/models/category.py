from __future__ import annotations
from typing import Any, Optional, Self, List, TYPE_CHECKING, cast
from app import db
from app.helpers import DbModelAuthorizeMixin
from sqlalchemy.orm import Mapped

Model = db.Model
if TYPE_CHECKING:
    from app.models import Household, Item
    from app.helpers.db_model_base import DbModelBase

    Model = DbModelBase


# Separates a category from its subcategory in names, e.g. "Drinks > Tea"
CATEGORY_SEPARATOR = " > "


class Category(Model, DbModelAuthorizeMixin):
    __tablename__ = "category"

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    name: Mapped[str] = db.Column(db.String(128))
    default: Mapped[bool] = db.Column(db.Boolean, default=False)
    default_key: Mapped[str | None] = db.Column(db.String(128))
    ordering: Mapped[int] = db.Column(db.Integer, default=0)
    household_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("household.id"), nullable=False, index=True
    )

    # Only one level: a category with a parent can't have subcategories
    parent_id: Mapped[int | None] = db.Column(
        db.Integer, db.ForeignKey("category.id"), nullable=True, index=True
    )

    parent: Mapped[Optional["Category"]] = cast(
        Mapped[Optional["Category"]],
        db.relationship("Category", remote_side=[id], back_populates="children"),
    )
    # Without a delete cascade: subcategories move to the top level with their parent gone
    children: Mapped[List["Category"]] = cast(
        Mapped[List["Category"]],
        db.relationship("Category", back_populates="parent"),
    )
    household: Mapped["Household"] = cast(
        Mapped["Household"],
        db.relationship(
            "Household",
            uselist=False,
        ),
    )
    items: Mapped[List["Item"]] = cast(
        Mapped[List["Item"]],
        db.relationship(
            "Item",
            back_populates="category",
        ),
    )

    @property
    def full_name(self) -> str:
        if self.parent:
            return self.parent.name + CATEGORY_SEPARATOR + self.name
        return self.name

    def obj_to_dict(
        self,
        skip_columns: list[str] | None = None,
        include_columns: list[str] | None = None,
    ) -> dict[str, Any]:
        res = super().obj_to_dict(skip_columns, include_columns)
        if "name" in res:
            # Clients that don't know about subcategories show them as "parent > name"
            res["name"] = self.full_name
            res["short_name"] = self.name
        return res

    def obj_to_full_dict(self) -> dict[str, Any]:
        res = self.obj_to_dict()
        return res

    def rename(self, name: str) -> None:
        """Sets the name, also accepts the full name as sent by clients that don't know about subcategories"""
        if self.parent:
            name = name.removeprefix(self.parent.name + CATEGORY_SEPARATOR)
        self.name = name

    def canHaveParent(self, parent: Self) -> bool:
        return (
            parent.id != self.id
            and parent.household_id == self.household_id
            and not parent.parent_id
            and not self.children
        )

    @staticmethod
    def _asTree(categories: list[Category]) -> list[Category]:
        """Puts subcategories right after their parent, otherwise keeps the order"""
        children: dict[int, list[Category]] = {}
        for e in categories:
            if e.parent_id:
                children.setdefault(e.parent_id, []).append(e)
        return [
            e
            for top in categories
            if not top.parent_id
            for e in [top, *children.get(top.id, [])]
        ]

    @classmethod
    def all_by_ordering(cls, household_id: int):
        return cls._asTree(
            cls.query.filter(cls.household_id == household_id)
            .order_by(cls.ordering, cls.name)
            .all()
        )

    @classmethod
    def next_ordering(cls, household_id: int) -> int:
        highest = (
            db.session.query(db.func.max(cls.ordering))
            .filter(cls.household_id == household_id)
            .scalar()
        )
        return 0 if highest is None else highest + 1

    @classmethod
    def create_by_name(
        cls,
        household_id: int,
        name: str,
        default: bool = False,
        default_key: str | None = None,
        parent_id: int | None = None,
    ) -> Self:
        return cls(
            name=name,
            default=default,
            default_key=default_key,
            household_id=household_id,
            parent_id=parent_id,
            ordering=cls.next_ordering(household_id),
        ).save()

    @classmethod
    def find_by_name(cls, household_id: int, name: str) -> Self | None:
        """Finds a category by its name or full name, prefers top level categories"""
        query = cls.query.filter(cls.household_id == household_id)
        category = (
            query.filter(cls.name == name).order_by(cls.parent_id.isnot(None)).first()
        )
        if category or CATEGORY_SEPARATOR not in name:
            return category
        parent_name, child_name = name.split(CATEGORY_SEPARATOR, 1)
        return query.filter(
            cls.name == child_name, cls.parent.has(name=parent_name, parent_id=None)
        ).first()

    @classmethod
    def find_or_create_by_full_name(cls, household_id: int, name: str) -> Self:
        category = cls.find_by_name(household_id, name)
        if category:
            return category
        parent_name, separator, child_name = name.partition(CATEGORY_SEPARATOR)
        if not separator or not parent_name.strip() or not child_name.strip():
            return cls.create_by_name(household_id, name)
        parent = cls.query.filter(
            cls.household_id == household_id,
            cls.name == parent_name,
            cls.parent_id.is_(None),
        ).first() or cls.create_by_name(household_id, parent_name)
        return cls.create_by_name(household_id, child_name, parent_id=parent.id)

    @classmethod
    def find_by_default_key(cls, household_id: int, default_key: str) -> Self | None:
        return cls.query.filter(
            cls.default_key == default_key, cls.household_id == household_id
        ).first()

    def reorder(self, newIndex: int):
        cls = self.__class__

        l: list[Self] = cls.all_by_ordering(self.household_id)

        self.ordering = min(newIndex, len(l) - 1)

        oldIndex = list(map(lambda x: x.id, l)).index(self.id)
        if oldIndex < 0:
            raise Exception()  # Something went wrong
        e = l.pop(oldIndex)

        l.insert(self.ordering, e)

        # subcategories always stay with their parent
        for i, category in enumerate(cls._asTree(l)):
            category.ordering = i

        try:
            db.session.add_all(l)
            db.session.commit()
        except Exception as e:
            db.session.rollback()
            raise e

    def merge(self, other: Self) -> None:
        if self.household_id != other.household_id:
            return

        from app.models import Item

        if not self.default_key and other.default_key:
            self.default_key = other.default_key
            self.default = other.default

        for item in Item.query.filter(Item.category_id == other.id).all():
            item.category_id = self.id
            db.session.add(item)

        parent_id = self.parent_id if self.parent_id != other.id else None
        for child in list(other.children):
            child.parent_id = parent_id if child.id == self.id else parent_id or self.id
            db.session.add(child)

        try:
            db.session.add(self)
            db.session.commit()
            other.delete()
        except Exception as e:
            db.session.rollback()
            raise e

        self.reorder(self.ordering)
