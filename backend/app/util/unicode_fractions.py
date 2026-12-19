import re

FRACTIONS = {
    "¼": "0.25",
    "½": "0.5",
    "¾": "0.75",
    "⅐": "0.142857142857",
    "⅑": "0.111111111111",
    "⅒": "0.1",
    "⅓": "0.333333333333",
    "⅔": "0.666666666667",
    "⅕": "0.2",
    "⅖": "0.4",
    "⅗": "0.6",
    "⅘": "0.8",
    "⅙": "0.166666666667",
    "⅚": "0.833333333333",
    "⅛": "0.125",
    "⅜": "0.375",
    "⅝": "0.625",
    "⅞": "0.875",
}

_FRACTION = f"[{''.join(FRACTIONS)}]"


def replace_unicode_fractions(input: str) -> str:
    # replace mixed fractions first: 1½ or 1 ½ with 1.5 (and not 10.5)
    input = re.sub(
        rf"(?<![\d./])(\d+)\s*({_FRACTION})",
        lambda match: str(
            round(int(match.group(1)) + float(FRACTIONS[match.group(2)]), 12)
        ),
        input,
    )

    # replace ½ with 0.5
    return re.sub(_FRACTION, lambda match: FRACTIONS[match.group()], input)
