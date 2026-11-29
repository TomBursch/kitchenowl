from pydantic import BaseModel, Field


class AddPlannedRecipe(BaseModel):
    recipe_id: int
    cooking_date: int | None = None
    day: int | None = Field(ge=0, le=6, default=None)
    yields: int | None = None


class RemovePlannedRecipe(BaseModel):
    cooking_date: int | None = None
    day: int | None = Field(ge=0, le=6, default=None)
