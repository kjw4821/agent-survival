"""Fit a conditional softmax model to the target selected for each shot."""

import argparse
import json
import math
from pathlib import Path

from train_manual_fire import LOG_VERSION, RANGE_PX, TARGET_KINDS, WEAPON_ID

FEATURES = ("distance_ratio", "health_ratio", *TARGET_KINDS)
DEFAULT_OUTPUT = Path(__file__).resolve().parents[1] / "data_models/machine_gun_target_choice.json"


def encode(candidate):
    distance = candidate["distance_ratio"]
    health = candidate["health_ratio"]
    kind = candidate["target_kind"]
    if (
        type(distance) not in (int, float) or not 0 <= distance <= 1
        or type(health) not in (int, float) or not 0 < health <= 1
        or kind not in TARGET_KINDS
    ):
        raise ValueError("invalid target candidate")
    return [distance, health, *(int(kind == value) for value in TARGET_KINDS)]


def load_runs(sources):
    runs = {}
    for source in sources:
        paths = sorted(source.glob("*.json")) if source.is_dir() else [source]
        for path in paths:
            try:
                payload = json.loads(path.read_text(encoding="utf-8"))
                if source.is_dir() and payload.get("weapon_id") not in (None, WEAPON_ID):
                    continue
                choices = payload.get("target_choices", [])
                if not choices:
                    continue
                run_id = payload["run_id"]
                if (
                    payload["schema_version"] != LOG_VERSION
                    or payload["target_choice_schema_version"] != 1
                    or payload["weapon_id"] != WEAPON_ID
                    or payload["range_px"] != RANGE_PX
                    or not isinstance(run_id, str) or not run_id or run_id in runs
                ):
                    raise ValueError("incompatible log or duplicate run ID")
                rows = []
                for choice in choices:
                    candidates = [encode(value) for value in choice["candidates"]]
                    selected = choice.get("chosen_index", choice.get("selected_index"))
                    if len(candidates) < 2 or type(selected) is not int or not 0 <= selected < len(candidates):
                        raise ValueError("invalid target choice")
                    rows.append((candidates, selected))
                runs[run_id] = rows
            except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
                raise ValueError(f"{path}: {error}") from error
    if not runs:
        raise ValueError("No multi-enemy target choices in the supplied logs")
    return runs


def scores(candidates, weights):
    return [sum(value * weight for value, weight in zip(row, weights)) for row in candidates]


def fit(rows):
    weights = [0.0] * len(FEATURES)
    for _ in range(400):
        gradient = [0.0] * len(FEATURES)
        for candidates, selected in rows:
            logits = scores(candidates, weights)
            largest = max(logits)
            exps = [math.exp(value - largest) for value in logits]
            total = sum(exps)
            for index, row in enumerate(candidates):
                residual = exps[index] / total - int(index == selected)
                for feature, value in enumerate(row):
                    gradient[feature] += residual * value
        for feature, weight in enumerate(weights):
            weights[feature] -= 0.5 * (gradient[feature] / len(rows) + 0.01 * weight)
    return weights


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train", nargs="+", type=Path, required=True)
    parser.add_argument("--validation", nargs="+", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    try:
        training = load_runs(args.train)
        validation = load_runs(args.validation)
        if training.keys() & validation.keys():
            raise ValueError("Training and validation must use different run IDs")
        train_rows = [row for rows in training.values() for row in rows]
        weights = fit(train_rows)
        model_correct = nearest_correct = total = 0
        for rows in validation.values():
            for candidates, selected in rows:
                logits = scores(candidates, weights)
                indices = range(len(candidates))
                nearest = min(indices, key=lambda i: (candidates[i][0], -i))
                predicted = max(indices, key=lambda i: (logits[i], -candidates[i][0], i))
                nearest_correct += nearest == selected
                model_correct += predicted == selected
                total += 1
        print(f"Training choices: {len(train_rows)}")
        print(f"Validation top-1: model {model_correct}/{total}, nearest {nearest_correct}/{total}")
        args.output.parent.mkdir(parents=True, exist_ok=True)
        temporary = args.output.with_suffix(args.output.suffix + ".tmp")
        temporary.write_text(json.dumps({
            "schema_version": 1,
            "weapon_id": WEAPON_ID,
            "range_px": RANGE_PX,
            "features": FEATURES,
            "weights": weights,
            "training_run_ids": sorted(training),
            "validation_run_ids": sorted(validation),
        }, indent=2) + "\n", encoding="utf-8")
        temporary.replace(args.output)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
