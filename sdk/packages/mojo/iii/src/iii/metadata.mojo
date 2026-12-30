# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Invocation metadata normalization helpers."""

from std.collections import Optional
from .internal.json import JsonValue


def normalize_metadata(meta: Optional[JsonValue]) -> Optional[JsonValue]:
    """Treats JSON `null` identically to omitted metadata (cross-SDK parity)."""
    if not meta:
        return None
    if meta.value().is_null():
        return None
    return meta.copy()
