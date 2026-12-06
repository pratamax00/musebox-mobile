import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../widgets/musebox_logo.dart';

class SetupScreen extends StatefulWidget {
  final MuseBoxClient client;
  const SetupScreen({super.key, required this.client});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final TextEditingController _urlCtrl;
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _tokenCtrl = TextEditingController();

  bool _useTokenMode = false;
  bool _obscurePass = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.client.baseUrl);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_useTokenMode) {
        await widget.client.connectWithToken(_urlCtrl.text, _tokenCtrl.text);
      } else {
        await widget.client.connectWithCredentials(
          _urlCtrl.text,
          _userCtrl.text,
          _passCtrl.text,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF121215) : Colors.white;
    final borderCol = isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0A0A0D) : const Color(0xFFF8FAFC);
    final muted = isDark ? const Color(0xFF71717A) : const Color(0xFF64748B);
    final textCol = isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const MuseBoxLogo(size: 46, borderRadius: 13),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'MUSEBOX',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                            Text(
                              'Hubungkan ke Server MuseBox',
                              style: TextStyle(fontSize: 12.5, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: inputBg,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _SegBtn(
                                  label: 'Login Akun',
                                  active: !_useTokenMode,
                                  isDark: isDark,
                                  onTap: () => setState(() => _useTokenMode = false),
                                ),
                              ),
                              Expanded(
                                child: _SegBtn(
                                  label: 'API Token',
                                  active: _useTokenMode,
                                  isDark: isDark,
                                  onTap: () => setState(() => _useTokenMode = true),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        _FieldLabel('URL SERVER MUSEBOX', muted),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _urlCtrl,
                          keyboardType: TextInputType.url,
                          style: TextStyle(color: textCol, fontSize: 14),
                          decoration: _inputDeco(
                            hint: 'http://100.x.x.x:8105 atau http://192.168.x.x:8105',
                            icon: Icons.dns_outlined,
                            isDark: isDark,
                            bg: inputBg,
                            border: borderCol,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (!_useTokenMode) ...[
                          _FieldLabel('USERNAME OWNER', muted),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _userCtrl,
                            style: TextStyle(color: textCol, fontSize: 14),
                            decoration: _inputDeco(
                              hint: 'Ketik username...',
                              icon: Icons.person_outline_rounded,
                              isDark: isDark,
                              bg: inputBg,
                              border: borderCol,
                            ),
                          ),
                          const SizedBox(height: 14),
                          _FieldLabel('PASSWORD', muted),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _passCtrl,
                            obscureText: _obscurePass,
                            style: TextStyle(color: textCol, fontSize: 14),
                            decoration: _inputDeco(
                              hint: 'Ketik password...',
                              icon: Icons.lock_outline_rounded,
                              isDark: isDark,
                              bg: inputBg,
                              border: borderCol,
                              suffix: IconButton(
                                icon: Icon(
                                  _obscurePass ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                  size: 18,
                                  color: const Color(0xFF52525B),
                                ),
                                onPressed: () => setState(() => _obscurePass = !_obscurePass),
                              ),
                            ),
                            onSubmitted: (_) => _busy ? null : _submit(),
                          ),
                        ] else ...[
                          _FieldLabel('BEARER TOKEN (MBX_...)', muted),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _tokenCtrl,
                            style: TextStyle(color: textCol, fontSize: 14),
                            decoration: _inputDeco(
                              hint: 'Tempel token mbx_... dari Web',
                              icon: Icons.vpn_key_outlined,
                              isDark: isDark,
                              bg: inputBg,
                              border: borderCol,
                            ),
                            onSubmitted: (_) => _busy ? null : _submit(),
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: Color(0xFFEF4444),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF18181B),
                            foregroundColor: isDark ? const Color(0xFF09090B) : Colors.white,
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _busy
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: isDark ? Colors.black : Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Masuk ke MuseBox',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0C1610) : const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark ? const Color(0xFF1F3D2B) : const Color(0xFFBBF7D0),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                margin: const EdgeInsets.only(top: 5, right: 8),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF22C55E),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'Mendukung Tailscale VPN, Wi-Fi LAN, maupun HTTPS. Login otomatis mencetak Bearer token perangkat.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.38,
                                    color: isDark ? const Color(0xFF8E8E93) : const Color(0xFF166534),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'MuseBox v${MuseBoxClient.appVersion} · Rust Axum API + Flutter 120fps',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDeco({
    required String hint,
    required IconData icon,
    required bool isDark,
    required Color bg,
    required Color border,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: isDark ? const Color(0xFF4A4A54) : const Color(0xFF94A3B8),
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: Icon(
        icon,
        size: 18,
        color: isDark ? const Color(0xFF52525B) : const Color(0xFF94A3B8),
      ),
      suffixIcon: suffix,
      isDense: true,
      filled: true,
      fillColor: bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: isDark ? const Color(0xFF52525B) : const Color(0xFF64748B)),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  final Color color;
  const _FieldLabel(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        color: color,
      ),
    );
  }
}

class _SegBtn extends StatelessWidget {
  final String label;
  final bool active;
  final bool isDark;
  final VoidCallback onTap;

  const _SegBtn({
    required this.label,
    required this.active,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: active ? (isDark ? const Color(0xFF27272D) : const Color(0xFF18181B)) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: active && isDark ? Border.all(color: const Color(0xFF3A3A44)) : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active
                ? const Color(0xFFF4F4F5)
                : (isDark ? const Color(0xFF71717A) : const Color(0xFF64748B)),
          ),
        ),
      ),
    );
  }
}
