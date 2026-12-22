import 'package:astral/config/theme.dart';
import 'package:flutter/material.dart';

/// 账号对话框的返回值。
class TierhubAccountInput {
  const TierhubAccountInput({
    required this.username,
    required this.password,
    this.displayName = '',
  });

  final String username;
  final String password;
  final String displayName;
}

/// 打开 TierHub 登录 / 注册对话框，取消返回 null。
Future<TierhubAccountInput?> showTierhubAccountDialog(
  BuildContext context, {
  required bool register,
}) {
  return showDialog<TierhubAccountInput>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TierhubAccountDialog(register: register),
  );
}

class _TierhubAccountDialog extends StatefulWidget {
  const _TierhubAccountDialog({required this.register});

  final bool register;

  @override
  State<_TierhubAccountDialog> createState() => _TierhubAccountDialogState();
}

class _TierhubAccountDialogState extends State<_TierhubAccountDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _displayName.dispose();
    super.dispose();
  }

  void _submit() {
    final u = _username.text.trim();
    final p = _password.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = '账号与密码不能为空');
      return;
    }
    Navigator.of(context).pop(
      TierhubAccountInput(
        username: u,
        password: p,
        displayName: _displayName.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.astralPalette;

    return AlertDialog(
      backgroundColor: palette.card,
      title: Text(
        widget.register ? '注册 TierHub 账号' : '登录 TierHub',
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _username,
              autofocus: true,
              style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
              decoration: _dec(palette, '账号'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              obscureText: true,
              onSubmitted: (_) => _submit(),
              style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
              decoration: _dec(palette, '密码'),
            ),
            if (widget.register) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _displayName,
                style: TextStyle(color: palette.textPrimary, fontSize: 12.5),
                decoration: _dec(palette, '显示名（可选）'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: palette.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
          ),
          child: Text(widget.register ? '注册并登录' : '登录'),
        ),
      ],
    );
  }

  InputDecoration _dec(AppThemePalette palette, String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      labelStyle: TextStyle(color: palette.textTertiary, fontSize: 11.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent),
      ),
    );
  }
}
