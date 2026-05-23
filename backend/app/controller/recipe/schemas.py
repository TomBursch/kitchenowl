from typing import Annotated, Literal
from pydantic import BaseModel, Field, StringConstraints


class AddRecipe(BaseModel):
    class RecipeItem(BaseModel):
        name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
        description: str = ""
        optional: bool = True

    name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    description: str = ""
    time: int | None = Field(default=None, ge=0)
    cook_time: int | None = Field(default=None, ge=0)
    prep_time: int | None = Field(default=None, ge=0)
    yields: int | None = Field(default=None, ge=0)
    source: str | None = None
    server_curated: bool | None = None
    photo: str | None = None
    visibility: int | None = Field(default=None, ge=0, le=2)
    items: list[RecipeItem] | None = None
    tags: list[str] | None = None


class UpdateRecipe(BaseModel):
    class RecipeItem(BaseModel):
        name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
        description: str | None = None
        optional: bool = True

    name: Annotated[
        str | None, StringConstraints(min_length=1, strip_whitespace=True)
    ] = None
    description: str | None = None
    time: int | None = Field(default=None, ge=0)
    cook_time: int | None = Field(default=None, ge=0)
    prep_time: int | None = Field(default=None, ge=0)
    yields: int | None = Field(default=None, ge=0)
    source: str | None = None
    server_curated: bool | None = None
    photo: str | None = None
    visibility: int | None = Field(default=None, ge=0, le=2)
    items: list[RecipeItem] | None = None
    tags: list[str] | None = None


class SearchByNameRequest(BaseModel):
    query: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    page: int = Field(default=0, ge=0)
    language: str | None = None
    only_ids: bool = False


class SearchByTagRequest(BaseModel):
    tag: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    page: int = Field(default=0, ge=0)
    language: str | None = None


class GetAllFilterRequest(BaseModel):
    filter: list[str] = Field(default_factory=list)


class AddItemByName(BaseModel):
    name: str
    description: str | None = None


class RemoveItem(BaseModel):
    item_id: int


class ScrapeRecipe(BaseModel):
    url: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    stream: bool = False


class GenerateRecipe(BaseModel):
    class Message(BaseModel):
        role: Literal["user", "assistant"]
        content: Annotated[str, StringConstraints(min_length=1, max_length=20000)]

    messages: list[Message] = Field(min_length=1, max_length=50)


class SuggestionsRecipe(BaseModel):
    language: str | None = None
