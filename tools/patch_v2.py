from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def copy(src: str, dst: str) -> None:
    target = ROOT / dst
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text((ROOT / src).read_text(encoding="utf-8"), encoding="utf-8")
    print(f"copied {src} -> {dst}")


def replace_once(text: str, old: str, new: str, label: str) -> str:
    if old not in text:
        raise SystemExit(f"[v2] 未找到待替换内容：{label}")
    return text.replace(old, new, 1)


# 新增文件直接来自 overrides，避免在 Python 三引号里嵌套大量 Dart。
copy("overrides/share_intent_service.dart", "lib/core/import/share_intent_service.dart")
copy("overrides/account_service.dart", "lib/core/account/account_service.dart")
copy("overrides/account_page.dart", "lib/features/account/account_page.dart")

# 兼容 Flutter 3.24：withValues 是 3.27+ API；AppColors.cardOf 需要非空 AppSettings。
account_path = ROOT / "lib/features/account/account_page.dart"
account_text = account_path.read_text(encoding="utf-8")
account_text = account_text.replace("AppColors.cardOf(context, null)", "AppColors.surfaceOf(context)")
account_text = account_text.replace("withValues(alpha: 0.14)", "withOpacity(0.14)")
account_text = account_text.replace("withValues(alpha: 0.10)", "withOpacity(0.10)")
account_path.write_text(account_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# main.dart：初始化分享通道；冷启动分享直接进导入页
# ---------------------------------------------------------------------------
main_path = ROOT / "lib/main.dart"
main_text = main_path.read_text(encoding="utf-8")
main_text = replace_once(
    main_text,
    'import "package:beisong_app/core/import/import_service.dart";',
    'import "package:beisong_app/core/import/import_service.dart";\n'
    'import "package:beisong_app/core/import/share_intent_service.dart";\n'
    'import "package:beisong_app/core/router/app_router.dart";',
    "main imports",
)
main_text = replace_once(
    main_text,
    '  WidgetsFlutterBinding.ensureInitialized();',
    '  WidgetsFlutterBinding.ensureInitialized();\n'
    '  await ShareIntentService.init();',
    "share init",
)
main_text = replace_once(
    main_text,
    '        child: const BeisongApp(),\n'
    '      ),\n'
    '    );\n'
    '  } on Object catch (error, stack) {',
    '        child: const BeisongApp(),\n'
    '      ),\n'
    '    );\n'
    '    if (ShareIntentService.hasPending) {\n'
    '      WidgetsBinding.instance.addPostFrameCallback((_) {\n'
    '        AppRouter.router.go("/import");\n'
    '      });\n'
    '    }\n'
    '  } on Object catch (error, stack) {',
    "cold start share route",
)
main_path.write_text(main_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 路由：新增可选账号页
# ---------------------------------------------------------------------------
router_path = ROOT / "lib/core/router/app_router.dart"
router_text = router_path.read_text(encoding="utf-8")
router_text = replace_once(
    router_text,
    'import "package:beisong_app/features/backup/backup_page.dart";',
    'import "package:beisong_app/features/account/account_page.dart";\n'
    'import "package:beisong_app/features/backup/backup_page.dart";',
    "router account import",
)
router_text = replace_once(
    router_text,
    '      GoRoute(\n'
    '        path: "/deck/:id",',
    '      GoRoute(\n'
    '        path: "/account",\n'
    '        name: "account",\n'
    '        builder: (context, state) => const AccountPage(),\n'
    '      ),\n\n'
    '      GoRoute(\n'
    '        path: "/deck/:id",',
    "account route",
)
router_path.write_text(router_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 底部导航：卡组 -> 资料
# ---------------------------------------------------------------------------
shell_path = ROOT / "lib/features/common/main_shell.dart"
shell_text = shell_path.read_text(encoding="utf-8")
shell_text = replace_once(shell_text, 'label: "卡组",', 'label: "资料",', "shell label")
shell_path.write_text(shell_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 设置页增加账号入口
# ---------------------------------------------------------------------------
settings_path = ROOT / "lib/features/settings/settings_page.dart"
settings_text = settings_path.read_text(encoding="utf-8")
settings_text = replace_once(
    settings_text,
    '          sectionHeader(context, "数据、备份与专项"),',
    '          sectionHeader(context, "数据、备份与专项"),\n'
    '          _linkTile(\n'
    '            Icons.person_outline,\n'
    '            "账号（可选，QQ 邮箱）",\n'
    '            "本机账号；不登录也能使用全部离线功能",\n'
    '            () => context.push("/account"),\n'
    '          ),',
    "settings account link",
)
settings_path.write_text(settings_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 首页：所有内容 + 筛选 + 底部添加资料弹层 + 账号入口 + 分享监听
# ---------------------------------------------------------------------------
home_path = ROOT / "lib/features/home/home_page.dart"
home_text = home_path.read_text(encoding="utf-8")
home_text = replace_once(
    home_text,
    'import "package:beisong_app/core/theme/app_theme.dart";',
    'import "package:beisong_app/core/import/share_intent_service.dart";\n'
    'import "package:beisong_app/core/theme/app_theme.dart";',
    "home share import",
)
home_text = replace_once(
    home_text,
    '  int _totalStudyMs = 0;',
    '  int _totalStudyMs = 0;\n'
    '  int _filterIndex = 0;',
    "home filter field",
)
home_text = replace_once(
    home_text,
    '    WidgetsBinding.instance.addPostFrameCallback((_) => _load());',
    '    ShareIntentService.revision.addListener(_onShared);\n'
    '    WidgetsBinding.instance.addPostFrameCallback((_) => _load());',
    "home share listener",
)
home_text = replace_once(
    home_text,
    '  @override\n'
    '  void initState() {',
    '  @override\n'
    '  void dispose() {\n'
    '    ShareIntentService.revision.removeListener(_onShared);\n'
    '    super.dispose();\n'
    '  }\n\n'
    '  @override\n'
    '  void initState() {',
    "home dispose",
)

# 标题与顶部操作
home_text = replace_once(
    home_text,
    '''        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("青岚背书"),
            Text(
              "${DateX.ymd(DateTime.now())} · 全部材料仅存本地",
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.textSoftOf(context)),
            ),
          ],
        ),''',
    '        title: const Text("所有内容"),',
    "home title",
)
home_text = replace_once(
    home_text,
    '''        actions: [
          IconButton(
            tooltip: "导入材料",
            onPressed: () async {
              await context.push("/import");
              await _load();
            },
            icon: const Icon(Icons.file_upload_outlined),
          ),
          IconButton(
            tooltip: "新建卡组",
            onPressed: _createDeck,
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: 4),
        ],''',
    '''        actions: [
          IconButton(
            tooltip: "搜索",
            onPressed: () => context.push("/search"),
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: "账号（可选）",
            onPressed: () => context.push("/account"),
            icon: const Icon(Icons.person_outline),
          ),
          IconButton(
            tooltip: "添加资料",
            onPressed: _showImportSheet,
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: 4),
        ],''',
    "home actions",
)

# FAB 改为添加资料（资料库更贴近背书匠入口）
home_text = replace_once(
    home_text,
    '''      floatingActionButton: _decks.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _startReview(),
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(_global.due > 0 ? "开始复习 ${_global.due}" : "开始复习"),
            ),''',
    '''      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showImportSheet,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text("添加资料"),
      ),''',
    "home fab",
)

# 列表前插入筛选；标题改为所有资料
home_text = replace_once(
    home_text,
    '''            _quickActions(context),
            sectionHeader(
              context,
              "卡组（${_decks.length}）",''',
    '''            _quickActions(context),
            _filterRow(context),
            sectionHeader(
              context,
              "所有资料（${_filteredDecks.length}）",''',
    "home filter row",
)
home_text = replace_once(
    home_text,
    '            else if (_decks.isEmpty)',
    '            else if (_filteredDecks.isEmpty)',
    "home empty filter",
)
home_text = replace_once(
    home_text,
    '              ..._decks.map((deck) => _deckTile(context, deck)),',
    '              ..._filteredDecks.map((deck) => _deckTile(context, deck)),',
    "home filtered list",
)

# 空状态按钮改成添加资料弹层
home_text = replace_once(
    home_text,
    '''                action: FilledButton.icon(
                  onPressed: () async {
                    await context.push("/import");
                    await _load();
                  },
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text("导入材料"),
                ),''',
    '''                action: FilledButton.icon(
                  onPressed: _showImportSheet,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text("添加资料"),
                ),''',
    "home empty action",
)

# 快捷入口“导入材料”也走统一弹层
home_text = replace_once(
    home_text,
    '''      _QuickAction(
        icon: Icons.file_upload_outlined,
        label: "导入材料",
        onTap: () async {
          await context.push("/import");
          await _load();
        },
      ),''',
    '''      _QuickAction(
        icon: Icons.add_circle_outline,
        label: "添加资料",
        onTap: _showImportSheet,
      ),''',
    "home quick import",
)

# 插入方法与筛选逻辑
home_text = replace_once(
    home_text,
    '  Widget _greetingCard(BuildContext context, String greeting, AppState appState) {',
    '''  void _onShared() {
    if (!mounted || !ShareIntentService.hasPending) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.push("/import");
    });
  }

  List<Deck> get _filteredDecks {
    if (_filterIndex == 1) {
      final DateTime now = DateTime.now();
      return _decks.where((Deck deck) {
        final DateTime? time = deck.lastStudiedAt ?? deck.updatedAt;
        return now.difference(time).inDays <= 7;
      }).toList();
    }
    if (_filterIndex == 2) {
      return _decks.where((Deck deck) => !deck.isArchived).toList();
    }
    return _decks;
  }

  Widget _filterRow(BuildContext context) {
    const List<String> labels = <String>["全部", "最近", "未归档"];
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(labels[i]),
                selected: _filterIndex == i,
                onSelected: (_) => setState(() => _filterIndex = i),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showImportSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text("添加资料", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.content_paste_outlined),
              title: const Text("粘贴文本 / 手动输入"),
              subtitle: const Text("政治大题、作文模板、专业课笔记"),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push("/import");
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text("从文件导入"),
              subtitle: const Text("TXT / PDF / Word，可批量选择"),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push("/import");
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text("从微信 / QQ 导入"),
              subtitle: const Text("聊天里点文件 → 用其他应用打开 → 青岚背书"),
              onTap: () {
                Navigator.pop(sheetContext);
                _showShareHelp();
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text("新建卡组"),
              subtitle: const Text("先建分类，再导入资料"),
              onTap: () {
                Navigator.pop(sheetContext);
                _createDeck();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showShareHelp() {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text("从微信 / QQ 导入"),
        content: const Text(
          "方法一：在微信/QQ 聊天里长按文件 → 选择「用其他应用打开」→ 选择「青岚背书」。\n\n"
          "方法二：先把文件保存到手机的「文件管理」，再回到 App → 添加资料 → 从文件导入。\n\n"
          "支持 TXT、PDF、DOCX；旧版 .doc 请先另存为 .docx。",
          style: TextStyle(fontSize: 12.5, height: 1.7),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("知道了")),
        ],
      ),
    );
  }

  Widget _greetingCard(BuildContext context, String greeting, AppState appState) {''' ,
    "home methods",
)

home_path.write_text(home_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 导入页：接收微信/QQ分享
# ---------------------------------------------------------------------------
import_path = ROOT / "lib/features/import/import_page.dart"
import_text = import_path.read_text(encoding="utf-8")
import_text = replace_once(
    import_text,
    'import "package:beisong_app/core/export/export_service.dart";',
    'import "package:beisong_app/core/export/export_service.dart";\n'
    'import "package:beisong_app/core/import/share_intent_service.dart";',
    "import share import",
)
import_text = replace_once(
    import_text,
    '    WidgetsBinding.instance.addPostFrameCallback((_) => _load());',
    '    ShareIntentService.revision.addListener(_consumeShared);\n'
    '    WidgetsBinding.instance.addPostFrameCallback((_) {\n'
    '      _load();\n'
    '      _consumeShared();\n'
    '    });',
    "import share init",
)
import_text = replace_once(
    import_text,
    '  @override\n'
    '  void dispose() {',
    '  @override\n'
    '  void dispose() {\n'
    '    ShareIntentService.revision.removeListener(_consumeShared);',
    "import share dispose",
)
import_text = replace_once(
    import_text,
    '  Future<void> _pickFiles() async {',
    '''  void _consumeShared() {
    final SharedImportPayload payload = ShareIntentService.take();
    if (!mounted || payload.isEmpty) return;
    setState(() {
      for (final String file in payload.files) {
        if (!_filePaths.contains(file)) _filePaths.add(file);
      }
      final String incoming = payload.text?.trim() ?? "";
      if (incoming.isNotEmpty) {
        _paste.text = _paste.text.trim().isEmpty ? incoming : "${_paste.text.trim()}\n\n$incoming";
      }
      _errorText = null;
    });
    showSnack(
      context,
      payload.files.isEmpty
          ? "已接收分享文本，点「生成导入预览」继续"
          : "已接收 ${payload.files.length} 个分享文件，点「生成导入预览」继续",
    );
  }

  Future<void> _pickFiles() async {''' ,
    "import share consume",
)
import_text = replace_once(
    import_text,
    'text: "全部清洗、拆分、挖空默认在本地完成；只有打开「AI 增强」时才会发送文本到你自己配置的接口。",',
    'text: "全部清洗、拆分、挖空默认在本地完成；只有打开「AI 增强」时才会发送文本到你自己配置的接口。也支持从微信/QQ 分享文件直接导入。",',
    "import share banner",
)
import_path.write_text(import_text, encoding="utf-8")

print("[v2] patched share import, account page, home library UI")
