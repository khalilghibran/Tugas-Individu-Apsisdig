#!/usr/bin/env python3
"""Independent Python golden reference model for maf_arithmetic.

Generates tb/test_vectors_arithmetic.txt covering all 13 scenarios from the
group Moving Average Filter specification, providing for every sample:
  - oldest_sample = x[n-4] (the sample evicted from the 4-tap window)
  - new_sample    = x[n]
  - sum_after_sub = S[n-1] - x[n-4]
  - sum_after_add = S[n]   = S[n-1] - x[n-4] + x[n]
verified independently against sum(window_deque) on every step.
"""

from collections import deque
from pathlib import Path
from random import Random


def running_sum_steps(samples):
    window = deque([0, 0, 0, 0], maxlen=4)
    running_sum = 0
    for sample in samples:
        if not 0 <= sample <= 255:
            raise ValueError(f"Sample out of 8-bit unsigned range: {sample}")
        oldest = window[0]
        sum_after_sub = running_sum - oldest
        if sum_after_sub < 0:
            raise AssertionError("Running sum underflow in golden model")
        sum_after_add = sum_after_sub + sample
        window.append(sample)
        direct_sum = sum(window)
        if sum_after_add != direct_sum or sum_after_add > 1020:
            raise AssertionError(
                f"Golden model mismatch: recurrence={sum_after_add}, direct={direct_sum}"
            )
        running_sum = sum_after_add
        yield oldest, sample, sum_after_sub, sum_after_add


def emit_scenario(name, samples):
    yield f"scenario 0 0 0 0 {name}"
    yield "reset 0 0 0 0 -"
    values = [s for s in samples if s is not None]
    steps = iter(running_sum_steps(values))
    for s in samples:
        if s is None:
            yield "idle 4 0 0 0 -"
        else:
            oldest, new_s, s_sub, s_add = next(steps)
            yield f"tx {oldest} {new_s} {s_sub} {s_add} -"
    yield "idle 3 0 0 0 -"


def generate_vectors():
    rng = Random(0xA5D16)
    scenarios = {
        "reset_warm_start": [4, 8, 12, 16, 20],
        "constant_zero": [0] * 8,
        "constant_max": [255] * 8,
        "step": [0] * 4 + [200] * 5 + [0] * 5,
        "impulse": [0, 0, 255, 0, 0, 0, 0, 0],
        "alternating": [0, 255] * 6,
        "arithmetic_boundaries": [0, 1, 254, 255, 255, 255, 255, 255, 254, 1, 0],
        "random_seed_A5D16": [rng.randrange(256) for _ in range(512)],
        "back_to_back": [13, 27, 94, 23, 155, 91, 0, 6],
        "idle_gaps": [None, 21, None, 90, None, 0, None, 255, None, 72, None],
    }

    for name, samples in scenarios.items():
        yield from emit_scenario(name, samples)

    # Mid-processing synchronous reset scenarios matching group testbench
    for phase_name in ("SUB_OLD", "ADD_NEW", "OUTPUT"):
        yield f"scenario 0 0 0 0 reset_in_{phase_name}"
        yield "reset 0 0 0 0 -"
        # First load a non-zero window [100, 150, 200, 255] -> sum = 705
        for oldest, new_s, s_sub, s_add in running_sum_steps([100, 150, 200, 255]):
            yield f"tx {oldest} {new_s} {s_sub} {s_add} -"
        yield f"midreset 100 250 0 0 {phase_name}"
        # Verify clean recovery after mid-transaction reset
        for oldest, new_s, s_sub, s_add in running_sum_steps([20, 60]):
            yield f"tx {oldest} {new_s} {s_sub} {s_add} -"
        yield "idle 3 0 0 0 -"


def main():
    out_path = Path(__file__).with_name("test_vectors_arithmetic.txt")
    lines = list(generate_vectors())
    out_path.write_text("\n".join(lines) + "\n", encoding="ascii")
    print(f"Generated {len(lines)} golden arithmetic vectors -> {out_path}")


if __name__ == "__main__":
    main()
