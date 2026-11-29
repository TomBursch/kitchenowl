from typing import Annotated

from pydantic import BaseModel, BeforeValidator, Field, PositiveInt, StringConstraints


def _empty_to_none(value):
    # the client encodes "uncategorized" as an empty query value (filter=)
    return None if value == "" else value


class GetExpenses(BaseModel):
    view: int | None = None
    startAfterId: int | None = Field(default=None, ge=0)
    startAfterDate: int | None = Field(default=None, ge=0)
    endBeforeDate: int | None = Field(default=None, ge=0)
    filter: list[Annotated[int | None, BeforeValidator(_empty_to_none)]] | None = None
    search: str | None = None


class AddExpense(BaseModel):
    class User(BaseModel):
        id: PositiveInt
        name: Annotated[
            str | None, StringConstraints(min_length=1, strip_whitespace=True)
        ] = None
        factor: int = 1

    name: str
    amount: float
    description: str | None = None
    date: int | None = None
    photo: str | None = None
    category: int | None = None
    paid_by: User
    paid_for: list[User] = Field(min_length=1)
    exclude_from_statistics: bool = False


class UpdateExpense(BaseModel):
    class User(BaseModel):
        id: PositiveInt
        name: Annotated[
            str | None, StringConstraints(min_length=1, strip_whitespace=True)
        ] = None
        factor: int = 1

    name: str | None = None
    amount: float | None = None
    description: str | None = None
    date: int | None = None
    photo: str | None = None
    category: int | None = None
    paid_by: User | None = None
    paid_for: list[User] | None = None
    exclude_from_statistics: bool | None = None


class AddExpenseCategory(BaseModel):
    name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    color: int | None = Field(default=None, ge=0)
    budget: float | None = None


class UpdateExpenseCategory(BaseModel):
    name: Annotated[
        str | None, StringConstraints(min_length=1, strip_whitespace=True)
    ] = None
    color: int | None = Field(ge=0, default=None)
    budget: float | None = None

    # if set this merges the specified category into this category thus combining them to one
    merge_category_id: int | None = Field(default=None, gt=0)


class GetExpenseOverview(BaseModel):
    # household = 0, personal = 1
    view: int | None = None
    # daily = 0, weekly = 1, montly = 2, yearly = 3
    frame: int | None = Field(ge=0, le=3, default=None)
    # how many frames are looked at
    steps: int | None = Field(gt=0, default=None)
    # used for pagination (i.e. start of steps, now=0)
    page: int | None = Field(ge=0, default=None)
