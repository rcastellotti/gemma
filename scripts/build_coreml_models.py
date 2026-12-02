#!/usr/bin/env python3
"""Generate fixed-shape Core ML GEMM models used by the Zig benchmark."""

from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".zig-cache"
MODEL_DIR = CACHE / "coreml-models"
# This script runs inside the uv2nix-provided Nix shell environment.
import coremltools as ct
from coremltools.models import datatypes
from coremltools.models.neural_network import NeuralNetworkBuilder
from coremltools.proto import FeatureTypes_pb2


CASES = (
    (16, 16, 16),
    (64, 64, 64),
    (128, 128, 128),
    (256, 256, 256),
    (512, 512, 512),
    (1024, 1024, 1024),
    (2048, 2048, 2048),
    (4096, 4096, 4096),
    (8192, 8192, 8192),
)


def build_model(m: int, n: int, k: int) -> None:
    inputs = [("A", datatypes.Array(m, k)), ("B", datatypes.Array(k, n))]
    outputs = [("C", datatypes.Array(m, n))]
    builder = NeuralNetworkBuilder(
        input_features=inputs,
        output_features=outputs,
        disable_rank5_shape_mapping=True,
    )
    builder.add_batched_mat_mul("gemm", ["A", "B"], "C")
    spec = builder.spec
    for feature in (*spec.description.input, *spec.description.output):
        feature.type.multiArrayType.dataType = FeatureTypes_pb2.ArrayFeatureType.FLOAT32
    spec.description.metadata.shortDescription = (
        f"FP32 matrix product [{m}x{k}] * [{k}x{n}] for the GEMMA benchmark"
    )
    model_path = MODEL_DIR / f"gemma_gemm_{m}_{n}_{k}.mlmodel"
    ct.models.MLModel(spec).save(str(model_path))


def main() -> None:
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    for m, n, k in CASES:
        model_path = MODEL_DIR / f"gemma_gemm_{m}_{n}_{k}.mlmodel"
        build_model(m, n, k)
    print(f"Generated Core ML GEMM models in {MODEL_DIR}")


if __name__ == "__main__":
    main()
