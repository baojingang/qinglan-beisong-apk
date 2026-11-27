#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
修复 Isar 3.1 代码生成器对模型定义的兼容性问题。

本脚本是幂等的：第一次运行会改代码；后续运行检测到已是补丁后的写法就跳过。
"""
from pathlib import Path

ROOT = Path.cwd()
FILES = {
    "memo": ROOT / "lib/data/models/memo_card.dart",
    "deck": ROOT / "lib/data/models/deck.dart",
    "log": ROOT / "lib/data/models/review_log.dart",
    "controller": ROOT / "lib/features/review/review_controller.dart",
    "card_repo": ROOT / "lib/data/repositories/card_repository.dart",
    "review_repo": ROOT / "lib/data/repositories/review_repository.dart",
    "backup": ROOT / "lib/core/backup/backup_service.dart",
}


def replace_once(text: str, old: str, new: str, label: str) -> str:
    if old in text:
        return text.replace(old, new, 1)
    if new in text:
        return text
    raise SystemExit(f"[fix_isar] 未找到目标片段：{label}")


def main() -> None:
    deck = FILES["deck"].read_text(encoding="utf-8")
    deck = replace_once(deck, "  Id? parentId;", "  int? parentId;", "Deck.parentId")
    FILES["deck"].write_text(deck, encoding="utf-8")

    log = FILES["log"].read_text(encoding="utf-8")
    log = replace_once(log, "  Id cardId = 0;", "  int cardId = 0;", "ReviewLog.cardId")
    log = replace_once(log, "  Id deckId = 0;", "  int deckId = 0;", "ReviewLog.deckId")
    FILES["log"].write_text(log, encoding="utf-8")

    memo = FILES["memo"].read_text(encoding="utf-8")
    memo = replace_once(memo, "  Id deckId = 0;", "  int deckId = 0;", "MemoCard.deckId")
    memo = replace_once(
        memo,
        "  @enumerated\n  ReviewRating? lastRating;",
        "  @enumerated\n  ReviewRating lastRating = ReviewRating.good;\n\n"
        "  /// 是否已经有过评级；Isar 不支持可空枚举，用该标记表达“从未复习”。\n"
        "  bool hasLastRating = false;",
        "MemoCard.lastRating",
    )
    if "..hasLastRating = hasLastRating;" not in memo:
        memo = replace_once(
            memo,
            "    ..lastRating = lastRating\n",
            "    ..lastRating = lastRating\n    ..hasLastRating = hasLastRating\n",
            "MemoCard.clone",
        )
    FILES["memo"].write_text(memo, encoding="utf-8")

    controller = FILES["controller"].read_text(encoding="utf-8")
    controller = replace_once(
        controller,
        "        ..lastRating = rating;",
        "        ..lastRating = rating\n        ..hasLastRating = true;",
        "review_controller.lastRating",
    )
    FILES["controller"].write_text(controller, encoding="utf-8")

    for key in ("card_repo", "review_repo"):
        text = FILES[key].read_text(encoding="utf-8")
        text = replace_once(text, "..lastRating = null;", "..hasLastRating = false;", key + ".reset")
        FILES[key].write_text(text, encoding="utf-8")

    backup = FILES["backup"].read_text(encoding="utf-8")
    backup = replace_once(
        backup,
        '"lastRating": c.lastRating?.name,',
        '"lastRating": c.hasLastRating ? c.lastRating.name : null,',
        "backup.export",
    )
    FILES["backup"].write_text(backup, encoding="utf-8")

    print("[fix_isar] OK：模型已处于兼容状态（幂等补丁）")


if __name__ == "__main__":
    main()
