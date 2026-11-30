from typing import TYPE_CHECKING

from sqlalchemy.orm import Mapped

from app import db

if TYPE_CHECKING:
    from app.helpers.db_model_base import DbModelBase

    Model = DbModelBase
else:
    Model = db.Model


class ItemIcon(Model):
    __tablename__ = "item_icon"
    __table_args__ = (db.UniqueConstraint("household_id", "name"),)

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    household_id: Mapped[int] = db.Column(
        db.Integer, db.ForeignKey("household.id"), nullable=False
    )
    name: Mapped[str] = db.Column(db.String(128), nullable=False)
    filename: Mapped[str] = db.Column(
        db.String(), db.ForeignKey("file.filename"), nullable=False, unique=True
    )

    def to_item_dict(self) -> dict:
        return {"id": self.id, "name": self.name, "filename": self.filename}
