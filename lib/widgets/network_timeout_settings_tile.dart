import 'package:material_ui/material_ui.dart';

import '../services/network/network_timeout_settings.dart';
import 'pigeon_transitions.dart';
import '../utils/notification_helper.dart';

class NetworkTimeoutSettingsTile extends StatefulWidget {
  const NetworkTimeoutSettingsTile({super.key});

  @override
  State<NetworkTimeoutSettingsTile> createState() =>
      _NetworkTimeoutSettingsTileState();
}

class _NetworkTimeoutSettingsTileState
    extends State<NetworkTimeoutSettingsTile> {
  final _settings = NetworkTimeoutSettings.instance;
  bool _saving = false;

  Future<void> _edit() async {
    final selected =
        await showPigeonDialog<({int connectSeconds, int receiveSeconds})>(
          context: context,
          builder: (context) => _NetworkTimeoutDialog(
            connectSeconds: _settings.connectSeconds,
            receiveSeconds: _settings.receiveSeconds,
          ),
        );
    if (!mounted || selected == null) return;

    setState(() => _saving = true);
    try {
      await _settings.save(
        connectSeconds: selected.connectSeconds,
        receiveSeconds: selected.receiveSeconds,
      );
    } catch (_) {
      if (mounted) NotificationHelper.showError(context, '保存网络超时设置失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.timer_outlined),
      title: const Text('网络超时'),
      subtitle: Text(
        '连接 ${_settings.connectSeconds} 秒 · 读取 ${_settings.receiveSeconds} 秒',
      ),
      trailing: const Icon(Icons.arrow_forward_ios),
      onTap: _saving ? null : _edit,
    );
  }
}

class _NetworkTimeoutDialog extends StatefulWidget {
  const _NetworkTimeoutDialog({
    required this.connectSeconds,
    required this.receiveSeconds,
  });

  final int connectSeconds;
  final int receiveSeconds;

  @override
  State<_NetworkTimeoutDialog> createState() => _NetworkTimeoutDialogState();
}

class _NetworkTimeoutDialogState extends State<_NetworkTimeoutDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _connectController = TextEditingController(
    text: widget.connectSeconds.toString(),
  );
  late final _receiveController = TextEditingController(
    text: widget.receiveSeconds.toString(),
  );

  static int? _parseSeconds(String? value) =>
      int.tryParse(value?.trim() ?? '', radix: 10);

  @override
  void dispose() {
    _connectController.dispose();
    _receiveController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop((
      connectSeconds: _parseSeconds(_connectController.text)!,
      receiveSeconds: _parseSeconds(_receiveController.text)!,
    ));
  }

  static Widget _timeoutField({
    required String label,
    required TextEditingController controller,
    required TextInputAction action,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      textInputAction: action,
      decoration: InputDecoration(labelText: label, suffixText: '秒'),
      validator: (value) =>
          NetworkTimeoutSettings.isValidSeconds(_parseSeconds(value))
          ? null
          : '请输入 ${NetworkTimeoutSettings.minSeconds}–${NetworkTimeoutSettings.maxSeconds} 之间的整数',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('网络超时'),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _timeoutField(
              label: '连接超时',
              controller: _connectController,
              action: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            _timeoutField(
              label: '读取超时',
              controller: _receiveController,
              action: TextInputAction.done,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
