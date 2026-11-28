import "package:beisong_app/core/import/share_intent_service.dart";
import "package:beisong_app/core/theme/app_theme.dart";
import "package:beisong_app/core/utils/date_x.dart";
import "package:beisong_app/data/models/deck.dart";
import "package:beisong_app/data/models/daily_stat.dart";
import "package:beisong_app/data/repositories/card_repository.dart";
import "package:beisong_app/data/repositories/deck_repository.dart";
import "package:beisong_app/data/repositories/review_repository.dart";
import "package:beisong_app/features/common/ui.dart";
import "package:beisong_app/state/app_state.dart";
import "package:flutter/material.dart";
import "package:go_router/go_router.dart";
import "package:provider/provider.dart";

/// 首页（卡组 tab）：今日概览 + 快速入口 + 卡组列表。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  List<Deck> _decks = [];
  Map<int, DeckCounts> _counts = {};
  CardCounts _global = const CardCounts();
  DailyStat? _today;
  int _streak = 0;
  int _totalStudyMs = 0;
  int _filterIndex = 0;

  @override
  void dispose() {
    ShareIntentService.revision.removeListener(_onShared);
    super.dispose();
  }\n\n  @override
  void initState() {
    super.initState();
    ShareIntentService.revision.addListener(_onShared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final DeckRepository deckRepo = context.read<DeckRepository>();
    final CardRepository cardRepo = context.read<CardRepository>();
    final ReviewRepository reviewRepo = context.read<ReviewRepository>();

    try {
      final List<Deck> decks = await deckRepo.all();
      final Map<int, DeckCounts> counts = await deckRepo.counts();
      final CardCounts global = await cardRepo.globalCounts();
      final DailyStat? today = await reviewRepo.todayStat();
      final int streak = await reviewRepo.streakDays();
      final int totalMs = await reviewRepo.totalStudyMs();
      if (!mounted) return;
      setState(() {
        _decks = decks;
        _counts = counts;
        _global = global;
        _today = today;
        _streak = streak;
        _totalStudyMs = totalMs;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnack(context, "读取数据失败：$e");
    }
  }

  Future<void> _createDeck() async {
    final TextEditingController controller = TextEditingController();
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("新建卡组"),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(hintText: "例如：马原 · 大题 / 英语作文模板", counterText: ""),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text("取消")),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text("创建"),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;

    await context.read<DeckRepository>().create(name.trim());
    await _load();
    if (!mounted) return;
    showSnack(context, "已创建「${name.trim()}」");
  }

  Future<void> _renameDeck(Deck deck) async {
    final TextEditingController controller = TextEditingController(text: deck.name);
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("重命名卡组"),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(counterText: ""),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text("取消")),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text("保存")),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    await context.read<DeckRepository>().rename(deck, name);
    await _load();
  }

  Future<void> _deleteDeck(Deck deck) async {
    final bool ok = await confirmAction(
      context,
      title: "删除卡组",
      message: "「${deck.displayName}」内的所有卡片与复习记录都会被删除，且无法恢复。建议先导出备份。",
      confirmText: "删除",
    );
    if (!ok) return;
    await context.read<DeckRepository>().deleteWithCards(deck);
    await _load();
    if (!mounted) return;
    showSnack(context, "已删除「${deck.displayName}」");
  }

  Future<void> _mergeDeck(Deck source) async {
    final List<Deck> targets = _decks.where((d) => d.id != source.id).toList();
    if (targets.isEmpty) {
      showSnack(context, "只有一个卡组，无需合并");
      return;
    }
    final Deck? target = await showModalBottomSheet<Deck>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text("把「${source.displayName}」合并到", style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            ...targets.map(
              (d) => ListTile(
                leading: CircleAvatar(
                  radius: 12,
                  backgroundColor: Color(d.colorValue),
                ),
                title: Text(d.displayName),
                subtitle: Text("${_counts[d.id]?.total ?? 0} 张卡片", style: const TextStyle(fontSize: 11.5)),
                onTap: () => Navigator.of(context).pop(d),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (target == null) return;
    final int moved = await context.read<DeckRepository>().merge(source.id, target.id);
    await _load();
    if (!mounted) return;
    showSnack(context, "已合并 $moved 张卡片到「${target.displayName}」");
  }

  void _startReview({int? deckId, String mode = "srs"}) {
    final String deck = deckId == null ? "" : "deckId=$deckId&";
    context.push("/review?$deck" + "mode=$mode");
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final int hour = DateTime.now().hour;
    final String greeting = hour < 6 ? "夜深了" : (hour < 12 ? "早上好" : (hour < 18 ? "下午好" : "晚上好"));

    return Scaffold(
      appBar: AppBar(
        title: const Text("所有内容"),
        actions: [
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
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showImportSheet,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text("添加资料"),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: Theme.of(context).colorScheme.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
          children: [
            _greetingCard(context, greeting, appState),
            const SizedBox(height: 14),
            _quickActions(context),
            _filterRow(context),
            sectionHeader(
              context,
              "所有资料（${_filteredDecks.length}）",
              trailing: Text(
                "共 ${_global.total} 张",
                style: TextStyle(fontSize: 11.5, color: AppColors.textSoftOf(context)),
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_filteredDecks.isEmpty)
              EmptyState(
                title: "还没有卡组",
                subtitle: "导入考研政治大题、英语作文模板或专业课笔记，系统会自动拆分成背诵卡。",
                icon: Icons.layers_outlined,
                action: FilledButton.icon(
                  onPressed: _showImportSheet,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text("添加资料"),
                ),
              )
            else
              ..._filteredDecks.map((deck) => _deckTile(context, deck)),
            const SizedBox(height: 12),
            InfoBanner(
              text: "离线优先：导入、拆分、挖空、朗读、SM-2 复习全部在本机完成。不强制登录、不强制订阅、无广告。",
              icon: Icons.shield_outlined,
            ),
          ],
        ),
      ),
    );
  }

  void _onShared() {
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

  Widget _greetingCard(BuildContext context, String greeting, AppState appState) {
    final int due = _global.due;
    final int reviewed = _today?.reviewed ?? 0;
    final double progress = (due + reviewed) == 0 ? 0.0 : reviewed / (due + reviewed);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context, appState.settings),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.lineOf(context), width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("$greeting，今天背一点", style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      due == 0 ? "没有到期卡片，可以刷题或提前背新卡" : "有 $due 张卡片等待复习",
                      style: TextStyle(fontSize: 12, color: AppColors.textSoftOf(context)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.amber.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_fire_department_outlined, size: 15, color: AppColors.amber),
                    const SizedBox(width: 4),
                    Text("连续 $_streak 天", style: const TextStyle(fontSize: 11.5, color: AppColors.amber)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress.clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: AppColors.sage.withOpacity(0.16),
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: StatBlock(
                  value: "$reviewed",
                  label: "今日已复习",
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              Expanded(child: StatBlock(value: "$due", label: "待复习")),
              Expanded(child: StatBlock(value: "$_streak", label: "连续打卡")),
              Expanded(child: StatBlock(value: _global.mastered.toString(), label: "已熟练")),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            "累计学习 ${DateX.duration(_today?.durationMs ?? _totalStudyMs)} · 今日正确率 ${((_today?.accuracy ?? 0) * 100).toStringAsFixed(0)}%",
            style: TextStyle(fontSize: 11, color: AppColors.textSoftOf(context)),
          ),
        ],
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final List<_QuickAction> actions = [
      _QuickAction(
        icon: Icons.add_circle_outline,
        label: "添加资料",
        onTap: _showImportSheet,
      ),
      _QuickAction(
        icon: Icons.edit_note_outlined,
        label: "作文模板",
        onTap: () async {
          await context.push("/templates");
          await _load();
        },
      ),
      _QuickAction(
        icon: Icons.bolt_outlined,
        label: "考前突击",
        onTap: () => _startReview(mode: "srs"),
      ),
      _QuickAction(
        icon: Icons.inventory_2_outlined,
        label: "备份导出",
        onTap: () async {
          await context.push("/backup");
          await _load();
        },
      ),
    ];

    return Row(
      children: [
        for (int i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _quickTile(context, actions[i])),
        ],
      ],
    );
  }

  Widget _quickTile(BuildContext context, _QuickAction action) {
    return InkWell(
      onTap: action.onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.cardOf(context, context.read<AppState>().settings),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.lineOf(context), width: 0.6),
        ),
        child: Column(
          children: [
            Icon(action.icon, size: 20, color: AppColors.textSoftOf(context)),
            const SizedBox(height: 6),
            Text(action.label, style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context))),
          ],
        ),
      ),
    );
  }

  Widget _deckTile(BuildContext context, Deck deck) {
    final DeckCounts counts = _counts[deck.id] ?? const DeckCounts();
    final double progress = counts.total == 0 ? 0.0 : (counts.total - counts.newCards) / counts.total;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await context.push("/deck/${deck.id}");
            await _load();
          },
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.cardOf(context, context.read<AppState>().settings),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.lineOf(context), width: 0.6),
            ),
            child: Row(
              children: [
                Container(
                  width: 5,
                  height: 82,
                  decoration: BoxDecoration(
                    color: Color(deck.colorValue),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                deck.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (counts.due > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  "待复习 ${counts.due}",
                                  style: TextStyle(fontSize: 10.5, color: Theme.of(context).colorScheme.primary),
                                ),
                              ),
                            PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              iconSize: 18,
                              icon: Icon(Icons.more_horiz, color: AppColors.textSoftOf(context)),
                              onSelected: (value) {
                                if (value == "rename") _renameDeck(deck);
                                if (value == "merge") _mergeDeck(deck);
                                if (value == "delete") _deleteDeck(deck);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: "rename", child: Text("重命名")),
                                PopupMenuItem(value: "merge", child: Text("合并到其它卡组")),
                                PopupMenuItem(value: "delete", child: Text("删除卡组")),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "${counts.total} 张 · 新卡 ${counts.newCards} · 必背 ${counts.must}",
                          style: TextStyle(fontSize: 11.5, color: AppColors.textSoftOf(context)),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: progress.clamp(0, 1).toDouble(),
                            minHeight: 4,
                            backgroundColor: AppColors.sage.withOpacity(0.14),
                            color: AppColors.sage,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: IconButton(
                    tooltip: "复习",
                    onPressed: counts.total == 0
                        ? null
                        : () async {
                            await context.push("/review?deckId=${deck.id}&mode=srs");
                            await _load();
                          },
                    icon: const Icon(Icons.play_circle_outline),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickAction {
  const _QuickAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}
