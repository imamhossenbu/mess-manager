import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/fmt.dart';
import '../core/theme.dart';
import 'feedback.dart';

/// 6 boxes backed by one hidden TextField, so paste / SMS-style autofill
/// / keyboard suggestions all work. Watches the clipboard: when the user
/// copies the code from the email and comes back, offers to fill it.
class OtpInput extends StatefulWidget {
  const OtpInput({super.key, required this.controller, required this.onCompleted, this.length = 6});

  final TextEditingController controller;
  final ValueChanged<String> onCompleted;
  final int length;

  @override
  State<OtpInput> createState() => _OtpInputState();
}

class _OtpInputState extends State<OtpInput> with WidgetsBindingObserver {
  final _focus = FocusNode();
  String? _clipCode;          // a code found on the clipboard (Android reads directly)
  bool _clipHasText = false;  // iOS: we only know "something is there" without a paste prompt

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focus.requestFocus();
      _checkClipboard();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClipboard();
  }

  void _onChanged() {
    setState(() {});
    final v = widget.controller.text;
    if (v.length == widget.length) widget.onCompleted(v);
  }

  String? _extract(String? text) =>
      RegExp('(?<![0-9])[0-9]{${widget.length}}(?![0-9])').firstMatch(text ?? '')?.group(0);

  Future<void> _checkClipboard() async {
    if (widget.controller.text.length == widget.length) return;
    try {
      if (Platform.isAndroid) {
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        final code = _extract(data?.text);
        if (mounted) setState(() => _clipCode = code);
      } else {
        // reading on iOS shows a system "Allow Paste" prompt, so only check for presence
        final has = await Clipboard.hasStrings();
        if (mounted) setState(() => _clipHasText = has);
      }
    } catch (_) {}
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final code = _extract(data?.text);
    if (!mounted) return;
    if (code == null) {
      showSnack(context, 'widgets.otp.noCode'.tr(), kind: ToastKind.error);
      return;
    }
    _fill(code);
  }

  void _fill(String code) {
    widget.controller.text = code;
    widget.controller.selection = TextSelection.collapsed(offset: code.length);
    setState(() {
      _clipCode = null;
      _clipHasText = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    final showBanner = text.length < widget.length && (_clipCode != null || _clipHasText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(widget.length, (i) {
                final filled = i < text.length;
                final active = _focus.hasFocus && i == text.length.clamp(0, widget.length - 1);
                return Container(
                  width: 48,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active ? AppColors.primary : (filled ? AppColors.barStrong : AppColors.field),
                      width: active ? 2 : 1.2,
                    ),
                  ),
                  child: Text(filled ? bnDigits(text[i]) : '',
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                );
              }),
            ),
            // the real input, invisible, on top of the boxes
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  maxLength: widget.length,
                  showCursor: false,
                  enableInteractiveSelection: true,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(counterText: '', border: InputBorder.none, filled: false),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (showBanner)
          Material(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _clipCode != null ? () => _fill(_clipCode!) : _pasteFromClipboard,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.content_paste_rounded, color: AppColors.primary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _clipCode != null
                            ? 'widgets.otp.found'.tr(namedArgs: {'code': bnDigits(_clipCode!)})
                            : 'widgets.otp.ask'.tr(),
                        style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
                      ),
                    ),
                    Text(_clipCode != null ? 'widgets.otp.use'.tr() : 'widgets.otp.paste'.tr(),
                        style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
