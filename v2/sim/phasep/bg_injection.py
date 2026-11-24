"""Randomly zero shared RTL digit groups in one unpadded Phase P activation tile."""
import hashlib
import math

import numpy as np

from operands import require, signed_digits


def inject_shared_bg(a8, target, seed, step, m0):
    """Return an independent INT8 tile and measured zero-pack counts across its four planes.

    The PRNG is keyed by trace step and token origin. Reusing A across output
    channels, dense/skip modes or a different traversal produces identical bytes.
    """
    a8 = np.asarray(a8)
    require(a8.dtype == np.int8 and a8.ndim == 2 and min(a8.shape) > 0,
            "Expected a nonempty INT8 matrix of valid tokens by K")
    require(math.isfinite(target) and 0 <= target <= 1, "Expected a target fraction in [0,1]")
    require(all(isinstance(i, (int, np.integer)) and i >= 0 for i in (seed, step, m0)),
            "Seed, step and token origin must be nonnegative integers")
    tokens, k = a8.shape
    digits = np.stack([signed_digits(a8, g) for g in range(4)])  # [plane, token, K]
    before = np.all(digits == 0, axis=1)
    target_count = math.floor(float(target) * before.size + 0.5)
    additions = max(0, target_count - int(before.sum()))
    selected = np.zeros_like(before)

    if additions:
        rng = np.random.Generator(np.random.PCG64(
            np.random.SeedSequence(int(seed), spawn_key=(int(step), int(m0)))))
        eligible = ~before
        # A negative value's RTL g0 is in [-4,-1]. Removing g0 alone is
        # representable only if all its higher signed coefficients are zero,
        # in which case that value becomes zero. Positive rows pose no limit.
        defer_g0 = np.any((a8 < 0) & np.any(digits[1:] != 0, axis=0), axis=0)
        eligible[0] &= ~defer_g0
        candidates = np.flatnonzero(eligible)
        chosen = rng.choice(candidates, size=min(additions, candidates.size), replace=False)
        selected.flat[chosen] = True
        remaining = additions - chosen.size
        if remaining:
            # All originally nonzero upper-plane groups are now selected.
            # Each formerly deferred g0 can therefore be cleared independently.
            chosen_k = rng.choice(np.flatnonzero(defer_g0), size=remaining, replace=False)
            selected[0, chosen_k] = True

    kept_digits = np.where(selected[:, None, :], np.int8(0), digits)
    # All digits of any individual A8 are of like sign, so removing terms
    # only moves the reconstructed integer towards zero.
    reconstructed = sum(kept_digits[g].astype(np.int16) * (4**g) for g in range(4))
    require(np.all((-128 <= reconstructed) & (reconstructed <= 127)), "Derived A8 overflow")
    derived = reconstructed.astype(np.int8)
    decoded = np.stack([signed_digits(derived, g) for g in range(4)])
    require(np.array_equal(decoded, kept_digits), "Derived A8 changed an unselected signed digit")
    after = np.all(decoded == 0, axis=1)
    require(np.array_equal(after, before | selected) and int(after.sum()-before.sum()) == additions,
            "Derived A8 shared zero-pack count differs from the requested injection")

    audit = dict(step=int(step), m0=int(m0), valid_tokens=tokens, k=k, total_groups=4*k,
                 target_skip_fraction=float(target), target_zero_groups=target_count,
                 before_zero_groups_by_plane=before.sum(axis=1).tolist(),
                 after_zero_groups_by_plane=after.sum(axis=1).tolist(),
                 before_zero_groups=int(before.sum()), after_zero_groups=int(after.sum()),
                 added_zero_groups=additions, changed_elements=int(np.count_nonzero(derived != a8)),
                 original_a8_sha256=hashlib.sha256(a8.tobytes()).hexdigest(),
                 derived_a8_sha256=hashlib.sha256(derived.tobytes()).hexdigest())
    return derived, audit
