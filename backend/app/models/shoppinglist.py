from typing import Any, Self, List, TYPE_CHECKING, cast
from app import db
from app.helpers import DbModelAuthorizeMixin
from sqlalchemy import event, false, func, select
from sqlalchemy.orm import Mapped

Model = db.Model
if TYPE_CHECKING:
    from app.models import Household, History, Item, Shoppinglist, User
    from app.helpers.db_model_base import DbModelBase

    Model = DbModelBase


class Shoppinglist(Model, DbModelAuthorizeMixin):
    __tablename__ = "shoppinglist"

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    name: Mapped[str] = db.Column(db.String(128))
    # Manual position of the list within its household (lower comes first)
    ordering: Mapped[int] = db.Column(
        db.Integer, nullable=False, default=0, server_default="0"
    )
    # Default list of the household (start list, cannot be deleted)
    is_default: Mapped[bool] = db.Column(
        db.Boolean, nullable=False, default=False, server_default=false()
    )

    household_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("household.id"), nullable=False, index=True
    )

    household: Mapped["Household"] = cast(
        Mapped["Household"],
        db.relationship(
            "Household",
            uselist=False,
        ),
    )
    items: Mapped[List["ShoppinglistItems"]] = cast(
        Mapped[List["ShoppinglistItems"]],
        db.relationship(
            "ShoppinglistItems",
            cascade="all, delete-orphan",
        ),
    )

    history: Mapped[List["History"]] = cast(
        Mapped[List["History"]],
        db.relationship(
            "History",
            back_populates="shoppinglist",
            cascade="all, delete-orphan",
        ),
    )

    locations: Mapped[List["ShoppinglistLocation"]] = cast(
        Mapped[List["ShoppinglistLocation"]],
        db.relationship(
            "ShoppinglistLocation",
            back_populates="shoppinglist",
            cascade="all, delete-orphan",
            order_by="ShoppinglistLocation.id",
            lazy="selectin",
        ),
    )

    def obj_to_dict(
        self,
        skip_columns: list[str] | None = None,
        include_columns: list[str] | None = None,
    ) -> dict[str, Any]:
        res = super().obj_to_dict(skip_columns, include_columns)
        res["locations"] = [location.obj_to_dict() for location in self.locations]
        return res

    @classmethod
    def all_from_household(cls, household_id: int) -> list[Self]:
        """
        Return all shopping lists of a household in their manual order
        """
        return cast(
            list[Self],
            cls.query.filter(cls.household_id == household_id)
            .order_by(cls.ordering, cls.id)
            .all(),
        )

    @classmethod
    def getDefault(cls, household_id: int) -> Self:
        """
        Return the flagged default list, or the lowest id if none is flagged
        """
        return cast(
            Self,
            cls.query.filter(cls.household_id == household_id)
            .order_by(cls.is_default.desc(), cls.id)
            .first(),
        )

    def isDefault(self) -> bool:
        return self.id == self.getDefault(self.household_id).id

    def setDefault(self):
        """
        Make this list the household's default and clear the flag on all others
        """
        for shoppinglist in self.all_from_household(self.household_id):
            shoppinglist.is_default = shoppinglist.id == self.id
        try:
            db.session.commit()
        except Exception as e:
            db.session.rollback()
            raise e


@event.listens_for(Shoppinglist, "before_insert")
def _append_shoppinglist(mapper, connection, target: Shoppinglist):
    """
    New lists are appended at the end of the household's manual order
    """
    if target.ordering:
        return
    target.ordering = connection.scalar(
        select(func.coalesce(func.max(Shoppinglist.ordering), -1) + 1).where(
            Shoppinglist.household_id == target.household_id
        )
    )


class ShoppinglistLocation(Model):
    __tablename__ = "shoppinglist_location"

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    shoppinglist_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("shoppinglist.id"), nullable=False, index=True
    )
    name: Mapped[str | None] = db.Column(db.String(128), nullable=True)
    latitude: Mapped[float] = db.Column(db.Float, nullable=False)
    longitude: Mapped[float] = db.Column(db.Float, nullable=False)
    # Geofence radius in meters
    radius: Mapped[int] = db.Column(db.Integer, nullable=False, default=150)

    shoppinglist: Mapped["Shoppinglist"] = cast(
        Mapped["Shoppinglist"],
        db.relationship(
            "Shoppinglist",
            back_populates="locations",
        ),
    )


class ShoppinglistItems(Model):
    __tablename__ = "shoppinglist_items"

    shoppinglist_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("shoppinglist.id"), primary_key=True
    )
    item_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("item.id"), primary_key=True
    )
    description: Mapped[str] = db.Column(db.String)
    created_by: Mapped[int | None] = db.Column(
        db.Integer, db.ForeignKey("user.id"), nullable=True
    )

    item: Mapped["Item"] = cast(
        Mapped["Item"],
        db.relationship(
            "Item",
            back_populates="shoppinglists",
        ),
    )
    shoppinglist: Mapped["Shoppinglist"] = cast(
        Mapped["Shoppinglist"],
        db.relationship(
            "Shoppinglist",
            back_populates="items",
        ),
    )
    created_by_user: Mapped["User"] = cast(
        Mapped["User"],
        db.relationship(
            "User",
            foreign_keys=[created_by],
            uselist=False,
        ),
    )

    def obj_to_item_dict(self) -> dict[str, Any]:
        res = self.item.obj_to_dict()
        res["description"] = getattr(self, "description")
        res["created_at"] = getattr(self, "created_at")
        res["updated_at"] = getattr(self, "updated_at")
        res["created_by"] = getattr(self, "created_by")
        return res

    @classmethod
    def find_by_ids(cls, shoppinglist_id: int, item_id: int) -> Self | None:
        return cls.query.filter(
            cls.shoppinglist_id == shoppinglist_id, cls.item_id == item_id
        ).first()
