#!/usr/bin/env python3
"""Validate the standalone Head Rush deck and measure cross-game overlap."""

import argparse
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from hashlib import sha1
import json
from pathlib import Path
import random
import re
import sys
import unicodedata

ROOT = Path(__file__).resolve().parent
CONTENT = ROOT.parent
CATEGORIES = {
    "animals": "Animals",
    "everyday-objects": "Everyday objects",
    "actions": "Actions and activities",
    "culture": "Zimbabwean and African culture",
    "personalities": "Famous personalities",
    "characters": "Fictional characters",
    "internet-slang": "Internet culture and slang",
    "professions": "Professions",
    "food-drinks": "Food and drinks",
    "entertainment-sports": "Entertainment and sports",
    "places-geography": "Places and Geography",
    "technology-brands": "Technology and brands",
}
TOTAL_CARDS = 1500
GEOGRAPHY_CATEGORY = "places-geography"
GEOGRAPHY_TARGETS = {
    "countries": 60,
    "cities": 25,
    "famous-landmarks": 25,
    "geographical-features": 15,
}
DIFFICULTIES = {"easy", "medium", "hard"}
REGIONS = {"global", "africa", "zimbabwe-national"}
TIMES = {
    "easy": (3, 7),
    "medium": (6, 12),
    "hard": (10, 18),
}
REQUIRED = {
    "cardId", "gameType", "schemaVersion", "version", "prompt",
    "acceptableAnswers", "category", "productionCategory", "difficulty",
    "descriptionPathways", "regionalRelevance", "language", "minAge",
    "ageRating", "tags", "estimatedSolveTimeSeconds", "editorialStatus",
    "contentOrigin", "sourceReferences", "sourceVerificationStatus",
    "reviewCadence", "humanPlaytested",
}


def normalize_answer(answer):
    """Ignore case, spaces, punctuation and diacritics, as in spoken adjudication."""
    decomposed = unicodedata.normalize("NFKD", answer.casefold())
    return "".join(char for char in decomposed if char.isalnum())


def matches_answer(card, spoken_answer):
    """Exact accepted equivalent after normalization; no fuzzy entity matching."""
    key = normalize_answer(spoken_answer)
    return any(key == normalize_answer(answer) for answer in card["acceptableAnswers"])


def read_jsonl(path):
    rows = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            raise ValueError(f"{path}:{number}: blank record")
        try:
            rows.append(json.loads(line))
        except json.JSONDecodeError as exc:
            raise ValueError(f"{path}:{number}: {exc}") from exc
    return rows


def nonempty_strings(value):
    return (
        isinstance(value, list)
        and all(isinstance(item, str) and item.strip() == item and item for item in value)
    )


def legacy_answers():
    """Read only answer-bearing fields, never import earlier content into this deck."""
    sources = (
        ("thirty-seconds", "terms.jsonl", "term", "acceptedAliases"),
        ("charades", "cards.jsonl", "prompt", "acceptableAnswers"),
        ("trivia", "cards.jsonl", "correctAnswer", "acceptedAliases"),
        ("forbidden-words", "cards.jsonl", "targetWord", "acceptedTargetAliases"),
    )
    index = defaultdict(set)
    for game, filename, target, synonyms in sources:
        for row in read_jsonl(CONTENT / game / filename):
            for answer in [row[target], *row.get(synonyms, [])]:
                index[normalize_answer(answer)].add(game)
    return index


def overlap(cards):
    index = legacy_answers()
    matched = {}
    by_game = Counter()
    by_category = Counter()
    for card in cards:
        games = set()
        for answer in card["acceptableAnswers"]:
            games.update(index.get(normalize_answer(answer), []))
        if games:
            matched[card["cardId"]] = (card["prompt"], sorted(games))
            by_game.update(games)
            by_category[card["category"]] += 1
    return matched, by_game, by_category


def near_prompt_pairs(cards):
    """Surface lexical neighbours for editorial semantic review."""
    tokens = defaultdict(list)
    spelling_buckets = defaultdict(list)
    pairs = set()
    for card in cards:
        cid = card["cardId"]
        for word in set(re.findall(r"[^\W\d_]{4,}", card["prompt"].casefold())):
            tokens[word].append(cid)
        key = normalize_answer(card["prompt"])
        spelling_buckets[key[:2]].append((cid, key))
    for group in tokens.values():
        for offset, first in enumerate(group):
            for second in group[offset + 1:]:
                pairs.add(tuple(sorted((first, second))))
    for group in spelling_buckets.values():
        for offset, (first, a) in enumerate(group):
            for second, b in group[offset + 1:]:
                if abs(len(a) - len(b)) <= 2 and SequenceMatcher(None, a, b).ratio() >= 0.88:
                    pairs.add(tuple(sorted((first, second))))
    return sorted(pairs)


def round_samples(cards, seed=5567, rounds=1000, reference_delay=0, regional_delay=0):
    """Editorial timing model: independent random decks, 60 seconds, 1s turnover.

    Solve duration is sampled inside the stated estimate for each card.
    A team passes at 12 seconds. Optional delays model audiences less familiar
    with named or regional references. These are simulation assumptions, not
    observed recognition rates or playtest results.
    """
    rng = random.Random(seed)
    stats = Counter()
    examples = []
    for _ in range(rounds):
        drawn = rng.sample(cards, 20)
        elapsed = 0
        solved = passed = 0
        categories = set()
        regional = seen_hard = 0
        terms = []
        for card in drawn:
            low, high = TIMES[card["difficulty"]]
            duration = rng.uniform(low, high)
            if card["category"] in {"personalities", "characters", GEOGRAPHY_CATEGORY, "technology-brands"}:
                duration += reference_delay
            if card["regionalRelevance"] != "global":
                duration += regional_delay
            cost = min(duration, 12) + 1
            if elapsed + cost > 60:
                break
            elapsed += cost
            categories.add(card["category"])
            regional += card["regionalRelevance"] != "global"
            seen_hard += card["difficulty"] == "hard"
            success = duration <= 12
            solved += success
            passed += not success
            terms.append((card["prompt"], card["difficulty"], "solve" if success else "pass"))
        stats.update(
            {
                "solved": solved, "passed": passed, "categories": len(categories),
                "regional": regional, "hard": seen_hard, "rounds": 1,
            }
        )
        if len(examples) < 5:
            examples.append(terms)
    return stats, examples


def validate(cards, dataset, raw_bytes):
    errors = []
    if len(cards) != TOTAL_CARDS or dataset.get("cardCount") != len(cards):
        errors.append(f"Expected {TOTAL_CARDS} cards; read {len(cards)}")
    # Git uses LF-normalized text blobs even when a Windows checkout uses CRLF.
    canonical_bytes = raw_bytes.replace(b"\r\n", b"\n")
    git_blob = sha1(f"blob {len(canonical_bytes)}\0".encode() + canonical_bytes).hexdigest()
    if dataset.get("currentGitBlobSha") != git_blob:
        errors.append("Manifest Git blob hash does not match deck contents")
    identities = set()
    answers = {}
    for position, card in enumerate(cards, 1):
        if not isinstance(card, dict) or not REQUIRED <= card.keys():
            errors.append(f"Record {position}: missing or invalid fields")
            continue
        cid = card["cardId"]
        if cid != f"HR-{position:04d}" or cid in identities:
            errors.append(f"{cid}: duplicate, misplaced or incorrect card ID")
        identities.add(cid)
        if (
            card["gameType"] != "head-rush"
            or card["schemaVersion"] != dataset.get("currentSchemaVersion")
            or card["version"] != 1
        ):
            errors.append(f"{cid}: game or schema version mismatch")
        if CATEGORIES.get(card["category"]) != card["productionCategory"]:
            errors.append(f"{cid}: unknown category or label mismatch")
        if card["category"] == GEOGRAPHY_CATEGORY:
            if card.get("subcategory") not in GEOGRAPHY_TARGETS:
                errors.append(f"{cid}: missing or invalid geography subcategory")
        elif "subcategory" in card:
            errors.append(f"{cid}: geography subcategory on unrelated card")
        if card["difficulty"] not in DIFFICULTIES:
            errors.append(f"{cid}: invalid difficulty")
        else:
            low, high = TIMES[card["difficulty"]]
            if card["estimatedSolveTimeSeconds"] != {
                "min": low, "max": high, "basis": "editorial-estimate"
            }:
                errors.append(f"{cid}: timing metadata mismatch")
        if card["regionalRelevance"] not in REGIONS:
            errors.append(f"{cid}: invalid regional relevance")
        if card["language"] not in {"en", "en-sn", "en-nd", "en-multilingual"}:
            errors.append(f"{cid}: unknown language tag")
        if card["minAge"] != 16 or card["ageRating"] != "16+":
            errors.append(f"{cid}: audience metadata mismatch")
        if (
            card["editorialStatus"] != "editorial-reviewed"
            or card["contentOrigin"] != "original-head-rush-authoring"
            or card["humanPlaytested"] is not False
        ):
            errors.append(f"{cid}: editorial provenance mismatch")
        prompt = card["prompt"]
        if (
            not isinstance(prompt, str) or not prompt
            or prompt.strip() != prompt or len(prompt) > 55
            or re.match(r"^(Pretending to|Trying to|Getting caught|Being stopped|Acting busy)\b", prompt, re.I)
        ):
            errors.append(f"{cid}: invalid prompt")
            continue
        accepted = card["acceptableAnswers"]
        if not nonempty_strings(accepted) or not accepted or accepted[0] != prompt:
            errors.append(f"{cid}: invalid answer list or missing canonical answer")
        else:
            for answer in accepted:
                key = normalize_answer(answer)
                if not key or key in answers:
                    errors.append(f"{cid}: normalized answer collision {answer!r} with {answers.get(key)}")
                answers[key] = cid
                if not matches_answer(card, answer):
                    errors.append(f"{cid}: answer failed adjudication")
        pathways = card["descriptionPathways"]
        if (
            not nonempty_strings(pathways)
            or len(pathways) != 2
            or len(set(map(normalize_answer, pathways))) != 2
        ):
            errors.append(f"{cid}: two distinct usable clue pathways required")
        if not nonempty_strings(card["tags"]) or "family-and-church" not in card["tags"]:
            errors.append(f"{cid}: missing audience tag")
        elif card["category"] not in card["tags"] or "places" in card["tags"]:
            errors.append(f"{cid}: outdated or missing category tag")
        elif card["category"] == GEOGRAPHY_CATEGORY and card.get("subcategory") not in card["tags"]:
            errors.append(f"{cid}: missing geography subcategory tag")
        refs = card["sourceReferences"]
        verification = card["sourceVerificationStatus"]
        allowed_verification = {
            "source-supported-identity", "editorial-reference-review",
            "editorial-common-knowledge",
        }
        if (
            not nonempty_strings(refs)
            or any(not url.startswith("https://") for url in refs)
            or verification not in allowed_verification
            or bool(refs) != (verification == "source-supported-identity")
        ):
            errors.append(f"{cid}: source evidence/status mismatch")
        if card["reviewCadence"] not in {"evergreen", "12-months", "24-months"}:
            errors.append(f"{cid}: invalid review cadence")
    if errors:
        return errors
    by_category = Counter(card["category"] for card in cards)
    by_difficulty = Counter(card["difficulty"] for card in cards)
    by_region = Counter(card["regionalRelevance"] for card in cards)
    by_geography = Counter(
        card["subcategory"] for card in cards if card["category"] == GEOGRAPHY_CATEGORY
    )
    for field, expected in (
        ("categoryCounts", by_category), ("difficultyCounts", by_difficulty),
        ("regionalCounts", by_region),
    ):
        if dataset.get(field) != dict(expected):
            errors.append(f"Manifest {field} mismatch")
    if set(by_category) != set(CATEGORIES):
        errors.append("Missing requested category")
    if dict(by_geography) != GEOGRAPHY_TARGETS:
        errors.append(f"Geography allocation mismatch: expected {GEOGRAPHY_TARGETS}, found {dict(by_geography)}")
    if dataset.get("geographySubcategoryCounts") != dict(by_geography):
        errors.append("Manifest geographySubcategoryCounts mismatch")
    # Scale the previous 1,200-card editorial ranges proportionally.
    for level, low, high in (("easy", 688, 812), ("medium", 538, 662), ("hard", 113, 187)):
        if not low <= by_difficulty[level] <= high:
            errors.append(f"{level}: allocation outside editorial range")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list-overlap", action="store_true", help="list matched prompts and games")
    parser.add_argument("--near-matches", action="store_true", help="list possible semantic neighbours for review")
    parser.add_argument("--simulate", action="store_true", help="run reproducible round timing model")
    args = parser.parse_args()
    try:
        cards = read_jsonl(ROOT / "cards.jsonl")
        manifest = json.loads((CONTENT / "manifest.json").read_text(encoding="utf-8"))
        dataset = next(d for d in manifest["standaloneDatasets"] if d["game"] == "head-rush")
        errors = validate(cards, dataset, (ROOT / "cards.jsonl").read_bytes())
        if errors:
            print("\n".join(f"ERROR {error}" for error in errors))
            return 1
        matched, games, categories = overlap(cards)
        print(f"Validated {len(cards)} cards; no ID, prompt or normalized alias collisions.")
        for field in ("category", "difficulty", "regionalRelevance", "sourceVerificationStatus"):
            print(field, dict(Counter(card[field] for card in cards)))
        print("Geography subcategories:", dict(Counter(
            card["subcategory"] for card in cards if card["category"] == GEOGRAPHY_CATEGORY
        )))
        print(f"Exact/alias overlap: {len(matched)} cards ({len(matched)/len(cards):.1%})")
        print("By legacy game:", dict(games))
        print("By category:", dict(categories))
        if args.list_overlap:
            for cid, (prompt, game_list) in matched.items():
                print(cid, prompt, ", ".join(game_list))
        if args.near_matches:
            prompts = {card["cardId"]: card["prompt"] for card in cards}
            neighbours = near_prompt_pairs(cards)
            print(f"Lexical review candidates: {len(neighbours)}")
            for first, second in neighbours:
                print(f"{first} {prompts[first]} / {second} {prompts[second]}")
        if args.simulate:
            stats, examples = round_samples(cards)
            print("Simulated mean per round:", {
                key: round(value / stats["rounds"], 2)
                for key, value in stats.items() if key != "rounds"
            })
            for number, terms in enumerate(examples, 1):
                print(f"Round {number}: " + "; ".join(
                    f"{prompt} ({difficulty}, {result})" for prompt, difficulty, result in terms
                ))
            delayed, _ = round_samples(cards, reference_delay=3, regional_delay=3)
            print("Less-familiar audience model (+3s named, +3s regional):", {
                key: round(value / delayed["rounds"], 2)
                for key, value in delayed.items() if key != "rounds"
            })
        return 0
    except (OSError, ValueError, KeyError, TypeError, StopIteration) as exc:
        print(f"Validation failed: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
