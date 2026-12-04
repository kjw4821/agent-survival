"""Inspect Godot manual-fire logs and export an offline logistic model."""

import argparse
import json
import math
import os
from pathlib import Path

TARGET_KINDS = ("RUNNER", "HEAVY", "CHARGER", "GUARD", "BOSS")
FEATURES = (
    "distance_ratio", "seconds_since_last_shot", "first_shot",
    *(f"target_{kind.lower()}" for kind in TARGET_KINDS),
)
LOG_VERSION = 1
WEAPON_ID = "machine_gun"
RANGE_PX = 240.0


def default_log_dir():
    return Path(os.environ.get("APPDATA", Path.home() / "AppData/Roaming")).joinpath(
        "Godot", "app_userdata", "AgentSurvival", "manual_fire_logs"
    )


def encode(sample):
    distance = sample["distance_ratio"]
    seconds = sample["seconds_since_last_shot"]
    first = sample["first_shot"]
    kind = sample["target_kind"]
    fired = sample["fired"]
    if (
        type(distance) not in (float, int) or not 0 <= distance <= 1
        or type(first) is not bool or type(fired) is not bool
        or kind not in TARGET_KINDS or sample["targets_in_range"] != 1
        or (first and seconds is not None)
        or (not first and (
            type(seconds) not in (float, int) or not math.isfinite(seconds) or seconds < 0
        ))
    ):
        raise ValueError("invalid manual-fire sample")
    return [distance, 0.0 if first else seconds, int(first),
            *(int(kind == value) for value in TARGET_KINDS)], int(fired)


def load_runs(sources):
    runs = {}
    for source in sources:
        if not source.exists():
            raise ValueError(f"No log file or directory at {source}")
        paths = sorted(source.glob("*.json")) if source.is_dir() else [source]
        if not paths:
            raise ValueError(f"No JSON logs in {source}")
        for path in paths:
            try:
                payload = json.loads(path.read_text(encoding="utf-8"))
                if source.is_dir() and payload.get("weapon_id") not in (None, WEAPON_ID):
                    continue
                run_id = payload["run_id"]
                window = payload["window_seconds"]
                samples = payload["samples"]
                if (
                    payload["schema_version"] != LOG_VERSION
                    or payload["weapon_id"] != WEAPON_ID
                    or payload["range_px"] != RANGE_PX
                    or not isinstance(run_id, str) or not run_id
                    or run_id in runs
                    or type(window) not in (int, float) or not 0 < window <= 1
                    or not isinstance(samples, list)
                ):
                    raise ValueError("incompatible log, empty samples, or duplicate run ID")
                if samples:
                    runs[run_id] = (window, [encode(sample) for sample in samples])
                elif not payload.get("target_choices"):
                    raise ValueError("empty samples")
            except (OSError, ValueError, KeyError, TypeError) as error:
                raise ValueError(f"{path}: {error}") from error
    if not runs:
        raise ValueError("No manual-fire timing samples in the supplied logs")
    return runs


def summarize(runs):
    for run_id, (window, rows) in runs.items():
        fired = sum(label for _, label in rows)
        near = [label for features, label in rows if features[0] <= 0.5]
        far = [label for features, label in rows if features[0] > 0.5]
        print(f"{run_id} ({window:g}s): fired={fired}, waited={len(rows) - fired}, "
              f"near fired/total={sum(near)}/{len(near)}, far fired/total={sum(far)}/{len(far)}")


def split_rows(runs, partition):
    rows = [row for _, samples in runs.values() for row in samples]
    features, labels = zip(*rows)
    if set(labels) != {0, 1}:
        raise ValueError(f"{partition} needs both fired and waited samples")
    return features, labels


def train(args):
    training = load_runs(args.train)
    validation = load_runs(args.validation)
    if training.keys() & validation.keys():
        raise ValueError("Training and validation must use different run IDs")
    windows = {window for window, _ in (*training.values(), *validation.values())}
    if len(windows) != 1:
        raise ValueError("All training and validation logs must use the same observation window")
    if not 0 < args.threshold < 1:
        raise ValueError("Threshold must be strictly between 0 and 1")
    train_x, train_y = split_rows(training, "Training")
    validation_x, validation_y = split_rows(validation, "Validation")

    from sklearn.linear_model import LogisticRegression
    from sklearn.metrics import confusion_matrix, precision_score, recall_score
    from sklearn.preprocessing import StandardScaler

    scaler = StandardScaler()
    classifier = LogisticRegression(max_iter=1000)
    classifier.fit(scaler.fit_transform(train_x), train_y)
    probabilities = classifier.predict_proba(scaler.transform(validation_x))[:, 1]
    predictions = probabilities >= args.threshold
    precision = precision_score(validation_y, predictions, zero_division=0)
    recall = recall_score(validation_y, predictions, zero_division=0)
    matrix = confusion_matrix(validation_y, predictions, labels=[0, 1]).tolist()
    model = {
        "model_schema_version": 1,
        "log_schema_version": LOG_VERSION,
        "feature_schema_version": 1,
        "weapon_id": WEAPON_ID,
        "range_px": RANGE_PX,
        "window_seconds": windows.pop(),
        "feature_order": FEATURES,
        "mean": scaler.mean_.tolist(),
        "scale": scaler.scale_.tolist(),
        "weights": classifier.coef_[0].tolist(),
        "intercept": float(classifier.intercept_[0]),
        "threshold": args.threshold,
        "training_run_ids": list(training),
        "validation_run_ids": list(validation),
        "validation": {"precision": precision, "recall": recall, "confusion_matrix": matrix},
        "reference_predictions": [
            {"features": features, "fire_probability": float(probability)}
            for features, probability in zip(validation_x[:5], probabilities[:5])
        ],
    }
    contents = json.dumps(model, indent=2, allow_nan=False) + "\n"
    with args.output.open("x", encoding="utf-8") as output:
        output.write(contents)
    print(f"Training: {len(training)} runs, {len(train_y)} samples")
    print(f"Validation: {len(validation)} runs, {len(validation_y)} samples")
    print(f"Precision={precision:.3f}, recall={recall:.3f}, confusion matrix={matrix}")
    print(f"Exported {args.output}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    inspect = commands.add_parser("inspect")
    inspect.add_argument("logs", nargs="*", type=Path)
    fit = commands.add_parser("train")
    fit.add_argument("--train", nargs="+", type=Path, required=True)
    fit.add_argument("--validation", nargs="+", type=Path, required=True)
    fit.add_argument("--output", type=Path, required=True)
    fit.add_argument("--threshold", type=float, default=0.5)
    args = parser.parse_args()
    try:
        if args.command == "inspect":
            summarize(load_runs(args.logs or [default_log_dir()]))
        else:
            train(args)
    except (ValueError, OSError, ImportError) as error:
        parser.exit(1, f"Error: {error}\n")


if __name__ == "__main__":
    main()
