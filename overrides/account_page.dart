import "package:beisong_app/core/account/account_service.dart";
import "package:beisong_app/core/theme/app_theme.dart";
import "package:beisong_app/features/common/ui.dart";
import "package:flutter/material.dart";
import "package:go_router/go_router.dart";

/// 可选账号页：支持 QQ 邮箱注册 / 登录。
///
/// 这里刻意做成“本机账号”，不伪造云端注册：
/// - 不登录也能使用导入、复习、TTS、统计、备份等全部离线能力；
/// - 登录只用于本机身份标识，邮箱和密码不会上传；
/// - 真正的跨设备同步仍在「设置 → 云同步」里由用户自建端点，手动触发。
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();

  bool _registerMode = true;
  bool _busy = false;
  String _message = "";

  @override
  void initState() {
    super.initState();
    AccountService.load();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _fillQqSuffix() {
    final String value = _email.text.trim();
    if (value.isEmpty) {
      _email.text = "@qq.com";
    } else if (!value.contains("@")) {
      _email.text = "$value@qq.com";
    } else if (!value.toLowerCase().endsWith("@qq.com")) {
      _email.text = "${value.split("@").first}@qq.com";
    }
    _email.selection = TextSelection.collapsed(offset: _email.text.length);
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = "";
    });

    final AccountResult result = _registerMode
        ? await AccountService.register(
            email: _email.text,
            password: _password.text,
            confirmPassword: _confirm.text,
          )
        : await AccountService.login(email: _email.text, password: _password.text);

    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = result.message;
    });
    if (result.ok) {
      _password.clear();
      _confirm.clear();
    }
  }

  Future<void> _logout() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text("退出本机账号？"),
        content: const Text("退出不会删除任何卡组、卡片或复习记录，随时可以重新登录。"),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("取消")),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text("退出")),
        ],
      ),
    );
    if (ok != true) return;
    await AccountService.logout();
    if (!mounted) return;
    setState(() => _message = "已退出，本机资料仍然完整保留");
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("账号（可选）"),
      ),
      body: ValueListenableBuilder<AccountProfile?>(
        valueListenable: AccountService.current,
        builder: (BuildContext context, AccountProfile? profile, Widget? child) {
          if (profile != null) return _buildLoggedIn(context, profile);
          return _buildForm(context);
        },
      ),
    );
  }

  Widget _buildLoggedIn(BuildContext context, AccountProfile profile) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        const InfoBanner(
          icon: Icons.lock_outline,
          text: "这是本机账号，不联网注册。邮箱、密码、题库都不会上传；不登录也能使用全部离线功能。",
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.cardOf(context, null),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.lineOf(context), width: 0.7),
          ),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.sage.withValues(alpha: 0.14),
                child: const Icon(Icons.person_outline, color: AppColors.sage),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(profile.maskedEmail, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      "${AccountService.isQqEmail(profile.email) ? "QQ 邮箱账号" : "本地账号"} · ${profile.createdAt.toString().split(" ").first} 创建",
                      style: TextStyle(fontSize: 11, color: AppColors.textSoftOf(context)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.sage.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text("本机", style: TextStyle(fontSize: 10, color: AppColors.sage)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          "账号只保存在系统安全存储中；换手机不会自动同步。需要跨设备时，请在设置里填写自己的云同步端点并手动上传/下载。",
          style: TextStyle(fontSize: 11.5, height: 1.7, color: AppColors.textSoftOf(context)),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: () => context.push("/settings"),
          icon: const Icon(Icons.cloud_outlined, size: 17),
          label: const Text("去设置云同步（可选）"),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _logout,
          icon: const Icon(Icons.logout, size: 16),
          label: const Text("退出本机账号"),
        ),
        if (_message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_message, style: const TextStyle(fontSize: 12, color: AppColors.sage)),
          ),
      ],
    );
  }

  Widget _buildForm(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        const InfoBanner(
          icon: Icons.info_outline,
          text: "账号完全可选：不注册也能导入、背诵、导出和备份。这里创建的是本机账号，不会把 QQ 邮箱或题库发送到服务器。",
        ),
        const SizedBox(height: 18),
        Row(
          children: <Widget>[
            ChoiceChip(
              label: const Text("注册"),
              selected: _registerMode,
              onSelected: (_) => setState(() => _registerMode = true),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text("登录"),
              selected: !_registerMode,
              onSelected: (_) => setState(() => _registerMode = false),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const <String>[AutofillHints.email],
          decoration: InputDecoration(
            labelText: "邮箱（QQ 邮箱可直接使用）",
            hintText: "123456@qq.com",
            suffixIcon: TextButton(
              onPressed: _fillQqSuffix,
              child: const Text("@qq.com", style: TextStyle(fontSize: 11)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: const <String>[AutofillHints.password],
          decoration: const InputDecoration(
            labelText: "密码",
            hintText: "至少 6 位",
          ),
        ),
        if (_registerMode) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: "确认密码",
              hintText: "再输入一次",
            ),
          ),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? "处理中…" : (_registerMode ? "注册本机账号" : "登录本机账号")),
          ),
        ),
        if (_message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _message,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: _message.contains("已") ? AppColors.sage : AppColors.danger,
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text(
          "为什么是“本机账号”？\n\n真正的 QQ 邮箱验证码注册需要服务器与邮件服务。本 App 不伪造注册流程，也不强制你联网；账号用于本机资料归属和后续可选同步，卸载前请先导出备份。",
          style: TextStyle(fontSize: 11.5, height: 1.7, color: AppColors.textSoftOf(context)),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => context.pop(),
          child: const Text("暂不注册，继续离线使用", style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}
