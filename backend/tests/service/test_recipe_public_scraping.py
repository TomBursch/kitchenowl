import json
from types import SimpleNamespace

from recipe_scrapers._exceptions import ElementNotFoundInHtml

from app.service import recipe_public_scraping


class _Scraper:
    def title(self):
        return "Plum cake"

    def total_time(self):
        return 60

    def cook_time(self):
        return 40

    def prep_time(self):
        return 20

    def yields(self):
        raise ElementNotFoundInHtml("yields")

    def description(self):
        return "A cake"

    def instructions(self):
        return "Bake it"

    def image(self):
        return "https://example.com/cake.jpg"

    def language(self):
        return "en"

    def ingredients(self):
        return []


def test_scrape_keeps_recipe_when_optional_field_is_missing(monkeypatch):
    monkeypatch.setattr(
        recipe_public_scraping, "scrape_html", lambda *a, **k: _Scraper()
    )

    result = recipe_public_scraping.scrapeHTML(
        "https://example.com/cake",
        "<html></html>",
        SimpleNamespace(language="en", id=1),
    )

    assert result["recipe"]["name"] == "Plum cake"
    assert result["recipe"]["description"] == "A cake\n\nBake it"


def test_scrape_keeps_repeated_lines(monkeypatch):
    lines = ["200 g butter", "2 eggs", "200 g butter"]

    class Scraper(_Scraper):
        def ingredients(self):
            return lines

    class Item(SimpleNamespace):
        def obj_to_dict(self):
            return {"name": self.name}

    monkeypatch.setattr(
        recipe_public_scraping, "scrape_html", lambda *args, **kwargs: Scraper()
    )
    monkeypatch.setattr(
        recipe_public_scraping.Item,
        "find_name_starts_with",
        lambda household_id, name: Item(name=name),
    )

    result = recipe_public_scraping.scrapeHTML(
        "https://example.com/cake", "", SimpleNamespace(id=1, language="en")
    )

    assert result
    assert list(result["items"]) == ["200 g butter", "2 eggs", "200 g butter (2)"]


def test_llm_scrape_keeps_all_ingredients_of_a_line(monkeypatch):
    ingredients = [("Salt", "", "salt and pepper"), ("Pepper", "", "salt and pepper")]
    answer = {
        "name": "Soup",
        "items": [
            {"name": name, "description": amount, "original_text": line}
            for name, amount, line in ingredients
        ],
    }
    message = SimpleNamespace(content=json.dumps(answer))
    response = SimpleNamespace(choices=[SimpleNamespace(message=message)])
    monkeypatch.setattr(recipe_public_scraping, "LLM_MODEL", "test")
    monkeypatch.setattr(recipe_public_scraping, "completion", lambda **_: response)
    monkeypatch.setattr(
        recipe_public_scraping.Item, "all_from_household_by_name", lambda _: []
    )
    monkeypatch.setattr(recipe_public_scraping.Item, "find_by_name", lambda *_: None)
    monkeypatch.setattr(recipe_public_scraping.Tag, "all_from_household", lambda _: [])

    result = recipe_public_scraping.scrapeHTMLLLM(
        "https://example.com/soup", "<p>Soup</p>", SimpleNamespace(id=1, language="en")
    )

    assert result
    names = {line: item["name"] for line, item in result["items"].items()}
    assert names == {"salt and pepper": "Salt", "salt and pepper (2)": "Pepper"}
