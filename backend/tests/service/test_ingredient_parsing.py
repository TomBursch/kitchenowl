import pytest

from app.service import ingredient_parsing
from app.service.ingredient_parsing import IngredientParsingResult


def _fake_parsers(monkeypatch, nlp_if_en):
    monkeypatch.setattr(ingredient_parsing, "LLM_MODEL", "ollama/llama3.1")
    monkeypatch.setattr(ingredient_parsing, "NLP_IF_EN", nlp_if_en)
    monkeypatch.setattr(
        ingredient_parsing,
        "parseLLM",
        lambda ingredients, *args, **kwargs: [
            IngredientParsingResult(e, "llm", "") for e in ingredients
        ],
    )
    monkeypatch.setattr(
        ingredient_parsing,
        "parseNLP",
        lambda ingredients: [
            IngredientParsingResult(e, "nlp", "") for e in ingredients
        ],
    )


@pytest.mark.parametrize(
    "nlp_if_en,source_language,parser",
    [
        (None, "en", "llm"),
        (None, "de", "llm"),
        (None, None, "llm"),
        ("true", "en", "nlp"),
        ("true", "de", "llm"),
        ("true", None, "llm"),
    ],
)
def test_parse_ingredients_uses_nlp_only_for_english_with_nlp_if_en(
    monkeypatch, nlp_if_en, source_language, parser
):
    _fake_parsers(monkeypatch, nlp_if_en)

    result = ingredient_parsing.parseIngredients(
        ["200 g flour"], sourceLanguageCode=source_language
    )

    assert [e.name for e in result] == [parser]
