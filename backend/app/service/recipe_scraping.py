from collections.abc import Generator
import codecs
import re
from typing import Any
from flask import current_app
from importlib.metadata import version
from requests_hardened import Config, Manager
import requests
from app.config import FRONT_URL
from app.errors import ForbiddenRequest
from app.models.recipe import RecipeVisibility
from app.models import Recipe, Household
from app.service.recipe_public_scraping import (
    scrapeHTML,
    scrapeHTMLLLM,
    scrapeHTMLLLMStream,
    scrapeHTMLStream,
)

# read from the package metadata: importing recipe_scrapers loads every scraper
recipe_scrapers_version = version("recipe-scrapers")
# taken from the recipe-scrapers library to circumvent anti-scraping measures that block requests with the default user agent
USER_AGENT = f"Mozilla/5.0 (compatible; Windows NT 10.0; Win64; x64; rv:{recipe_scrapers_version}) recipe-scrapers/{recipe_scrapers_version}"

request_manager = Manager(
    Config(
        default_timeout=(2, 10),
        never_redirect=False,
        ip_filter_enable=True,
        ip_filter_allow_loopback_ips=False,
        user_agent_override=USER_AGENT,
    )
)


def scrapePublicStream(
    url: str, html: str, household: Household
) -> Generator[dict[str, Any], None, dict[str, Any] | None]:
    res = yield from scrapeHTMLStream(url, html, household)
    if not res:
        res = yield from scrapeHTMLLLMStream(url, html, household)
    return res


def scrapePublic(url: str, html: str, household: Household) -> dict | None:
    res = scrapeHTML(url, html, household)
    if not res:
        res = scrapeHTMLLLM(url, html, household)
    return res


def scrapeLocal(recipe_id: int, household: Household):
    recipe = Recipe.find_by_id(recipe_id)
    if not recipe:
        return None
    if recipe.visibility == RecipeVisibility.PRIVATE:
        recipe.checkAuthorized()
    recipe.server_scrapes = recipe.server_scrapes + 1
    recipe.save()

    items = {}
    for ingredient in recipe.items:
        items[ingredient.item.name + " " + ingredient.description] = (
            ingredient.obj_to_item_dict()
        )

    return {
        "recipe": recipe.obj_to_dict()
        | {
            "id": None,
            "visibility": RecipeVisibility.PRIVATE,
            "source": "kitchenowl:///recipe/" + str(recipe.id),
        },
        "items": items,
    }


def scrapeKitchenOwl(
    original_url: str, api_url: str, recipe_id: int
) -> dict[str, Any] | None:
    try:
        res = request_manager.send_request("GET", f"{api_url}/recipe/{recipe_id}")
    except Exception:
        return None
    if res.status_code != requests.codes.ok:
        if res.status_code == requests.codes.unauthorized:
            raise ForbiddenRequest()
        return None

    recipe = res.json() | {
        "id": None,
        "visibility": RecipeVisibility.PRIVATE,
        "source": original_url,
    }
    if recipe["photo"] is not None:
        recipe["photo"] = api_url + "/upload/" + recipe["photo"]
    items = {}

    for ingredient in recipe["items"]:
        items[ingredient["name"] + " " + ingredient["description"]] = ingredient

    return {"recipe": recipe, "items": items}


# requests follows RFC 2616 and decodes text/* with no charset as ISO-8859-1.
# Pages that are UTF-8, and only say so in <meta charset>, are then misread,
# so German umlauts show up as mojibake. An explicit HTTP charset still wins.
_CONTENT_TYPE_CHARSET_RE = re.compile(r"(?:^|;)\s*charset\s*=", re.IGNORECASE)
_CHARSET_VALUE_RE = re.compile(
    r"""charset\s*=\s*["']?\s*([A-Za-z0-9._+-]+)""",
    re.IGNORECASE,
)
_META_TAG_RE = re.compile(rb"<meta\b([^>]*)>", re.IGNORECASE)
_META_ATTR_RE = re.compile(
    rb"""([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:(["'])(.*?)\2|([^\s"'=<>`]+))""",
    re.DOTALL,
)
_META_CHARSET_SCAN_BYTES = 16384


def _knownEncoding(label: str | None) -> str | None:
    if not label:
        return None
    try:
        return codecs.lookup(label.strip()).name
    except LookupError:
        return None


def _contentTypeHasCharset(content_type: str) -> bool:
    return _CONTENT_TYPE_CHARSET_RE.search(content_type) is not None


def _encodingFromHtmlMeta(content: bytes) -> str | None:
    """Charset declared by a <meta> tag in the head of an HTML document."""
    head = content[:_META_CHARSET_SCAN_BYTES]
    for match in _META_TAG_RE.finditer(head):
        attrs: dict[str, str] = {}
        for attr in _META_ATTR_RE.finditer(match.group(1)):
            name = attr.group(1).decode("ascii", errors="ignore").lower()
            if name in attrs:
                continue
            raw_value = attr.group(3) if attr.group(2) else attr.group(4)
            if raw_value is None:
                continue
            attrs[name] = raw_value.decode("ascii", errors="ignore")

        label = attrs.get("charset")
        if label is None and attrs.get("http-equiv", "").lower() == "content-type":
            charset = _CHARSET_VALUE_RE.search(attrs.get("content", ""))
            label = charset.group(1) if charset else None
        encoding = _knownEncoding(label)
        if encoding:
            return encoding
    return None


def _encodingWhenHeaderOmitsCharset(content: bytes) -> str | None:
    if content.startswith(b"\xef\xbb\xbf"):
        return "utf-8-sig"
    encoding = _encodingFromHtmlMeta(content)
    if encoding:
        return encoding
    # Valid UTF-8 is unambiguous. Otherwise keep the encoding requests already
    # chose: a byte-level guess mislabels short Latin-1 pages, and ISO-8859-1
    # is the right default for text/* that really is Latin-1.
    try:
        content.decode("utf-8")
    except UnicodeDecodeError:
        return None
    return "utf-8"


def _htmlFromResponse(res: requests.Response) -> str:
    """Decode fetched HTML, including pages whose HTTP header omits a charset."""
    content = getattr(res, "content", None)
    headers = getattr(res, "headers", None)
    if not isinstance(content, (bytes, bytearray)) or headers is None:
        return res.text

    content_type = headers.get("Content-Type") or ""
    if isinstance(content_type, str) and _contentTypeHasCharset(content_type):
        return res.text

    encoding = _encodingWhenHeaderOmitsCharset(bytes(content))
    if encoding:
        res.encoding = encoding
    return res.text


def scrapeStream(
    url: str, household: Household
) -> Generator[dict[str, Any], None, dict[str, Any] | None]:
    localMatch = re.match(
        r"(kitchenowl:\/\/|"
        + re.escape((FRONT_URL or "").removesuffix("/"))
        + r")\/recipe\/(\d+)",
        url,
    )
    if localMatch:
        return scrapeLocal(int(localMatch.group(2)), household)

    kitchenowlMatch = re.match(
        r"((https?:\/\/)?app\.kitchenowl\.org|.+)\/recipe\/(\d+)", url
    )
    if kitchenowlMatch and url.startswith("https://app.kitchenowl.org/"):
        yield {"status": "fetching_website"}
        return scrapeKitchenOwl(
            url, "https://app.kitchenowl.org/api", int(kitchenowlMatch.group(3))
        )
    if "http" not in url:
        url = "http://" + url

    yield {"status": "fetching_website"}
    try:
        res = request_manager.send_request("GET", url)
    except Exception:
        current_app.logger.exception("Failed to fetch recipe from %s", url)
        return None
    if res.status_code != requests.codes.ok:
        current_app.logger.warning(
            "Failed to fetch recipe from %s, status code: %s", url, res.status_code
        )
        return None

    html = _htmlFromResponse(res)
    if kitchenowlMatch and "<title>KitchenOwl</title>" in html:
        return scrapeKitchenOwl(
            url, kitchenowlMatch.group(1) + "/api", int(kitchenowlMatch.group(3))
        )

    yield {"status": "scraping_recipe"}
    return (yield from scrapePublicStream(url, html, household))


def scrape(url: str, household: Household) -> dict[str, Any] | None:
    gen = scrapeStream(url, household)
    try:
        while True:
            next(gen)
    except StopIteration as e:
        return e.value
