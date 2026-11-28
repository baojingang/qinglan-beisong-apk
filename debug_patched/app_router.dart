import "package:beisong_app/data/models/enums.dart";
import "package:beisong_app/features/account/account_page.dart";
import "package:beisong_app/features/backup/backup_page.dart";
import "package:beisong_app/features/common/main_shell.dart";
import "package:beisong_app/features/deck/deck_detail_page.dart";
import "package:beisong_app/features/editor/card_editor_page.dart";
import "package:beisong_app/features/home/home_page.dart";
import "package:beisong_app/features/import/import_page.dart";
import "package:beisong_app/features/review/review_page.dart";
import "package:beisong_app/features/search/search_page.dart";
import "package:beisong_app/features/settings/settings_page.dart";
import "package:beisong_app/features/stats/stats_page.dart";
import "package:beisong_app/features/template/essay_template_page.dart";
import "package:go_router/go_router.dart";

/// 统一路由表。
///
/// 约定：
/// - 底部四个 tab 走 StatefulShellRoute；
/// - 详情 / 复习 / 编辑 / 导入等全屏页面是顶层路由，不显示底部导航；
/// - 页面之间只传 ID，不传对象，避免深链与恢复时序列化问题。
class AppRouter {
  AppRouter._();

  static final GoRouter router = GoRouter(
    initialLocation: "/decks",
    debugLogDiagnostics: false,
    redirect: (context, state) {
      if (state.uri.path == "/") return "/decks";
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => MainShell(shell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: "/decks",
                name: "decks",
                builder: (context, state) => const HomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: "/stats",
                name: "stats",
                builder: (context, state) => const StatsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: "/search",
                name: "search",
                builder: (context, state) => const SearchPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: "/settings",
                name: "settings",
                builder: (context, state) => const SettingsPage(),
              ),
            ],
          ),
        ],
      ),

      GoRoute(
        path: "/account",
        name: "account",
        builder: (context, state) => const AccountPage(),
      ),\n\n      GoRoute(
        path: "/deck/:id",
        name: "deck",
        builder: (context, state) {
          final int deckId = int.tryParse(state.pathParameters["id"] ?? "") ?? 0;
          return DeckDetailPage(deckId: deckId);
        },
      ),

      GoRoute(
        path: "/review",
        name: "review",
        builder: (context, state) {
          final String? rawDeck = state.uri.queryParameters["deckId"];
          final int deckId = rawDeck == null ? 0 : (int.tryParse(rawDeck) ?? 0);
          final StudyMode mode = StudyModeX.fromName(state.uri.queryParameters["mode"]);
          return ReviewPage(
            deckId: deckId == 0 ? null : deckId,
            mode: mode,
          );
        },
      ),

      GoRoute(
        path: "/editor",
        name: "editor",
        builder: (context, state) {
          final int deckId = int.tryParse(state.uri.queryParameters["deckId"] ?? "") ?? 0;
          final String? rawCard = state.uri.queryParameters["cardId"];
          final int? cardId = rawCard == null ? null : int.tryParse(rawCard);
          return CardEditorPage(deckId: deckId, cardId: cardId);
        },
      ),

      GoRoute(
        path: "/import",
        name: "import",
        builder: (context, state) {
          final String? rawDeck = state.uri.queryParameters["deckId"];
          return ImportPage(initialDeckId: rawDeck == null ? null : int.tryParse(rawDeck));
        },
      ),

      GoRoute(
        path: "/templates",
        name: "templates",
        builder: (context, state) => const EssayTemplatePage(),
      ),

      GoRoute(
        path: "/backup",
        name: "backup",
        builder: (context, state) => const BackupPage(),
      ),
    ],
  );
}

