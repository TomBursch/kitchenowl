from typing import Annotated

from pydantic import BaseModel, Field, StringConstraints

NonBlankStr = Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]


class ImportSchema(BaseModel):
    class Item(BaseModel):
        name: NonBlankStr
        category: NonBlankStr | None = None
        icon: str | None = None

    class Recipe(BaseModel):
        class RecipeItem(BaseModel):
            name: NonBlankStr
            optional: bool = False
            description: str = ""

        name: NonBlankStr
        description: str = ""
        time: int | None = None
        cook_time: int | None = None
        prep_time: int | None = None
        yields: int | None = None
        source: str | None = None
        photo: str | None = None
        items: list[RecipeItem] = Field(default_factory=list)
        tags: list[str] = Field(default_factory=list)

    class Expense(BaseModel):
        class PaidFor(BaseModel):
            username: NonBlankStr
            factor: int = 1

        class Category(BaseModel):
            name: NonBlankStr
            color: int | None = None

        name: NonBlankStr
        amount: float
        date: int | None = None
        paid_by: NonBlankStr
        paid_for: list[PaidFor] = Field(default_factory=list)
        photo: str | None = None
        category: Category | None = None

    items: list[Item] = Field(default_factory=list)
    recipes: list[Recipe] = Field(default_factory=list)
    recipe_overwrite: bool = False
    expenses: list[Expense] = Field(default_factory=list)
    member: list[str] = Field(default_factory=list)
    shoppinglists: list[str] = Field(default_factory=list)
