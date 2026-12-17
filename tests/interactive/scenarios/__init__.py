# -*- coding: utf-8 -*-
"""scenarios 包：场景注册表。默认执行序 S5→S2→S1→S3→S6（S4 仅 --with-ts 追加）。"""
from . import s1, s2, s3, s4, s5, s6  # noqa: F401

REGISTRY = [s5, s2, s1, s3, s6, s4]


def by_id():
    return {m.SCENARIO["id"]: m for m in REGISTRY}
