from typing import Annotated
from pydantic import BaseModel, PositiveInt, StringConstraints


class SearchByNameRequest(BaseModel):
    query: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]


class UpdateItem(BaseModel):
    class Category(BaseModel):
        id: PositiveInt
        name: str | None = None

    category: Category | None = None
    icon: str | None = None
    name: Annotated[
        str | None, StringConstraints(min_length=1, strip_whitespace=True)
    ] = None

    # if set this merges the specified item into this item thus combining them to one
    merge_item_id: PositiveInt | None = None


class AddItem(BaseModel):
    class Category(BaseModel):
        id: PositiveInt
        name: str | None = None

    category: Category | None = None
    icon: str | None = None
    name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
