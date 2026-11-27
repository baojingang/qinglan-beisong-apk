#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
修复 APK 构建暴露的 Dart / Android 配置兼容问题。

原则：
- 幂等：已经是修复后的代码就直接跳过，方便每次 CI 重复执行；
- 不猜测 API：把 Isar 3.1 未生成的比较查询改成 Dart 层过滤；
- 不改变业务语义：只改类型/调用方式/空安全/构建配置。
"""
from pathlib import Path
import os
import re

ROOT = Path.cwd()


def rep(text: str, old: str, new: str, label: str) -> str:
    if old in text:
        return text.replace(old, new, 1)
    if new in text:
        return text
    raise SystemExit(f"[fix_dart] 未找到目标片段：{label}")


def patch_import_service() -> None:
    p = ROOT / "lib/core/import/import_service.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(t, "  final Id deckId;", "  final int deckId;", "ImportCommitResult.deckId")
    t = rep(t, "    Id? targetDeckId,", "    int? targetDeckId,", "ImportService.commit.targetDeckId")
    p.write_text(t, encoding="utf-8")


def patch_tts() -> None:
    p = ROOT / "lib/core/tts/tts_service.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(t, "await _tts.getVoices();", "await _tts.getVoices;", "TtsService.getVoices")
    p.write_text(t, encoding="utf-8")


def patch_card_repository() -> None:
    p = ROOT / "lib/data/repositories/card_repository.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(t, "isar.memoCards.where().watch(withInitialValues: true)", "isar.memoCards.where().watch()", "CardRepository.watchAll")
    t = rep(
        t,
        """  Future<int> dueCount({DateTime? now}) {
    final DateTime time = now ?? DateTime.now();
    return isar.memoCards.filter().dueAtLessThanOrEqualTo(time).count();
  }""",
        """  Future<int> dueCount({DateTime? now}) async {
    final DateTime time = now ?? DateTime.now();
    final List<MemoCard> cards = await isar.memoCards.where().findAll();
    return cards.where((c) => !c.dueAt.isAfter(time)).length;
  }""",
        "CardRepository.dueCount",
    )
    t = rep(
        t,
        """  Future<List<MemoCard>> dueForDeck(Id deckId, {DateTime? now, int? limit}) async {
    final DateTime time = now ?? DateTime.now();
    final List<MemoCard> cards = await isar.memoCards
        .filter()
        .dueAtLessThanOrEqualTo(time)
        .and()
        .deckIdEqualTo(deckId)
        .sortByDueAt()
        .findAll();
    if (limit != null && cards.length > limit) return cards.sublist(0, limit);
    return cards;
  }""",
        """  Future<List<MemoCard>> dueForDeck(Id deckId, {DateTime? now, int? limit}) async {
    final List<MemoCard> cards = await query(
      deckId: deckId,
      filter: CardListFilter.due,
      sort: CardSort.dueAt,
      now: now,
    );
    if (limit != null && cards.length > limit) return cards.sublist(0, limit);
    return cards;
  }""",
        "CardRepository.dueForDeck",
    )
    t = rep(
        t,
        """  Future<List<MemoCard>> dueAll({DateTime? now, int? limit}) async {
    final DateTime time = now ?? DateTime.now();
    final List<MemoCard> cards =
        await isar.memoCards.filter().dueAtLessThanOrEqualTo(time).sortByDueAt().findAll();
    if (limit != null && cards.length > limit) return cards.sublist(0, limit);
    return cards;
  }""",
        """  Future<List<MemoCard>> dueAll({DateTime? now, int? limit}) async {
    final DateTime time = now ?? DateTime.now();
    final List<MemoCard> cards = (await isar.memoCards.where().findAll())
        .where((c) => !c.dueAt.isAfter(time))
        .toList();
    cards.sort((a, b) => a.dueAt.compareTo(b.dueAt));
    if (limit != null && cards.length > limit) return cards.sublist(0, limit);
    return cards;
  }""",
        "CardRepository.dueAll",
    )
    p.write_text(t, encoding="utf-8")


def patch_deck_tag_watch() -> None:
    for rel, label in (
        ("lib/data/repositories/deck_repository.dart", "DeckRepository.watchAll"),
        ("lib/data/repositories/tag_repository.dart", "TagRepository.watchAll"),
    ):
        p = ROOT / rel
        t = p.read_text(encoding="utf-8")
        t = rep(t, ".watch(withInitialValues: true)", ".watch()", label)
        p.write_text(t, encoding="utf-8")


def patch_review_repository() -> None:
    p = ROOT / "lib/data/repositories/review_repository.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(
        t,
        """  Future<List<DailyStat>> recentStats({int days = 30, DateTime? now}) async {
    final DateTime today = DateX.dateOnly(now ?? DateTime.now());
    final int fromKey = DateX.dayKey(today.subtract(Duration(days: days - 1)));
    return isar.dailyStats.filter().dayKeyGreaterThanOrEqualTo(fromKey).sortByDayKey().findAll();
  }""",
        """  Future<List<DailyStat>> recentStats({int days = 30, DateTime? now}) async {
    final DateTime today = DateX.dateOnly(now ?? DateTime.now());
    final int fromKey = DateX.dayKey(today.subtract(Duration(days: days - 1)));
    final List<DailyStat> stats = await isar.dailyStats.where().findAll();
    final List<DailyStat> result = stats.where((s) => s.dayKey >= fromKey).toList();
    result.sort((a, b) => a.dayKey.compareTo(b.dayKey));
    return result;
  }""",
        "ReviewRepository.recentStats",
    )
    t = rep(
        t,
        """  Future<List<ReviewLog>> logsSince(DateTime since) async {
    return isar.reviewLogs.filter().reviewedAtGreaterThan(since).sortByReviewedAt().findAll();
  }""",
        """  Future<List<ReviewLog>> logsSince(DateTime since) async {
    final List<ReviewLog> logs = await isar.reviewLogs.where().findAll();
    final List<ReviewLog> result = logs.where((l) => l.reviewedAt.isAfter(since)).toList();
    result.sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
    return result;
  }""",
        "ReviewRepository.logsSince",
    )
    p.write_text(t, encoding="utf-8")


def patch_theme() -> None:
    p = ROOT / "lib/core/theme/app_theme.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(
        t,
        """    final TextTheme textTheme = Typography.material2021(brightness: brightness).black.apply(
          bodyColor: ink,
          displayColor: ink,
        );""",
        """    final Typography typography = Typography.material2021();
    final TextTheme textTheme = (isDark ? typography.white : typography.black).apply(
      bodyColor: ink,
      displayColor: ink,
    );""",
        "AppTheme.textTheme",
    )
    p.write_text(t, encoding="utf-8")


def patch_docx() -> None:
    p = ROOT / "lib/core/import/parsers/docx_parser.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(
        t,
        """    final ArchiveFile? entry = archive.files.firstWhere(
      (f) => f.name == "word/document.xml",
      orElse: () => ArchiveFile("empty", 0, []),
    );
    if (entry.name == "empty") {
      throw const DocParseException("docx 内缺少正文（word/document.xml）");
    }

    final dynamic content = entry.content;""",
        """    ArchiveFile? entry;
    for (final ArchiveFile file in archive.files) {
      if (file.name == "word/document.xml") {
        entry = file;
        break;
      }
    }
    if (entry == null) {
      throw const DocParseException("docx 内缺少正文（word/document.xml）");
    }

    final dynamic content = entry.content;""",
        "DocxParser.entry",
    )
    p.write_text(t, encoding="utf-8")


def patch_local_nlp() -> None:
    p = ROOT / "lib/core/nlp/local_nlp.dart"
    t = p.read_text(encoding="utf-8")
    t = rep(
        t,
        '"第一", "第二", "第三", "一是", "二是", "三是", "首先", "其次", "最后", "总之", "综上", "因此",',
        '"第一", "第二", "第三", "一是", "二是", "三是", "首先", "其次", "最后", "总之", "综上",',
        "LocalNlp._zhStop",
    )
    p.write_text(t, encoding="utf-8")


def patch_android_min_sdk() -> None:
    p = ROOT / "android/app/build.gradle"
    if not p.exists():
        p = ROOT / "android/app/build.gradle.kts"
    t = p.read_text(encoding="utf-8")
    t = t.replace("minSdk = 23", "minSdk = 24").replace("minSdkVersion 23", "minSdkVersion 24")
    p.write_text(t, encoding="utf-8")
    if "minSdk = 24" not in t and "minSdkVersion 24" not in t:
        raise SystemExit("[fix_dart] minSdk 24 未生效")


def patch_android_queries_position() -> None:
    p = ROOT / "android/app/src/main/AndroidManifest.xml"
    t = p.read_text(encoding="utf-8")
    start = t.find("<queries>")
    end = t.find("</queries>")
    app = t.find("<application")
    if start != -1 and end != -1 and app != -1 and start > app:
        block = t[start : end + len("</queries>")]
        t = t[:start] + t[end + len("</queries>") :]
        app = t.find("<application")
        t = t[:app] + block + "\n\n    " + t[app:]
        p.write_text(t, encoding="utf-8")
        print("[fix_dart] 已把 <queries> 移到 <manifest> 直接子级")


def patch_android_toolchain() -> None:
    for rel in ("android/settings.gradle", "android/build.gradle"):
        p = ROOT / rel
        if not p.exists():
            continue
        t = p.read_text(encoding="utf-8")
        t = t.replace("1.8.0", "2.2.0").replace("1.8.22", "2.2.0")
        t = re.sub(r"org\.jetbrains\.kotlin:kotlin-gradle-plugin:[^'\"]+", "org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0", t)
        t = re.sub(r"(id\s+['\"]org\.jetbrains\.kotlin\.android['\"]\s+version\s+['\"])[^'\"]+(['\"])", r"\g<1>2.2.0\2", t)
        p.write_text(t, encoding="utf-8")

    cache = Path(os.environ["PUB_CACHE"])
    for pkg in cache.glob("hosted/pub.dev/isar_flutter_libs-*"):
        gradle = pkg / "android/build.gradle"
        if not gradle.exists():
            continue
        t = gradle.read_text(encoding="utf-8")
        if "namespace" not in t:
            t = t.replace("android {", 'android {\n    namespace "dev.isar.isar_flutter_libs"', 1)
        t = re.sub(r"compileSdkVersion\s+\d+", "compileSdkVersion 36", t)
        t = re.sub(r"compileSdk\s*=\s*\d+", "compileSdk = 36", t)
        gradle.write_text(t, encoding="utf-8")


def main() -> None:
    patch_import_service()
    patch_tts()
    patch_card_repository()
    patch_deck_tag_watch()
    patch_review_repository()
    patch_theme()
    patch_docx()
    patch_local_nlp()
    patch_android_min_sdk()
    patch_android_queries_position()
    patch_android_toolchain()
    print("[fix_dart] OK：Dart / Manifest / Kotlin / isar 库补丁已应用（幂等）")


if __name__ == "__main__":
    main()
