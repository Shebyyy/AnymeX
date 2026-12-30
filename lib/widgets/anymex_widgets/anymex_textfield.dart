import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AnymeXTextField extends StatefulWidget {
  final TextEditingController? controller;
  final String? hintText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final bool showObscureToggle;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final int maxLines;
  final bool enabled;
  final List<TextInputFormatter>? inputFormatters;
  final FocusNode? focusNode;
  final String? errorText;
  final int? maxLength;
  final List<String>? autofillHints;

  const AnymeXTextField({
    super.key,
    this.controller,
    this.hintText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.showObscureToggle = false,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.maxLines = 1,
    this.enabled = true,
    this.inputFormatters,
    this.focusNode,
    this.errorText,
    this.maxLength,
    this.autofillHints,
  });

  @override
  State<AnymeXTextField> createState() => _AnymeXTextFieldState();
}

class _AnymeXTextFieldState extends State<AnymeXTextField> {
  late bool _obscureText;

  @override
  void initState() {
    super.initState();
    _obscureText = widget.obscureText;
  }

  @override
  void didUpdateWidget(AnymeXTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _obscureText = widget.obscureText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(18);
    final suffix = widget.showObscureToggle
        ? AnymeXContainerButton(
            onTap: () => setState(() => _obscureText = !_obscureText),
            width: 36,
            height: 36,
            padding: EdgeInsets.zero,
            radius: 10,
            child: Icon(
              _obscureText
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 19,
              color: colors.onSurfaceVariant,
            ),
          )
        : widget.suffixIcon;

    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: widget.showObscureToggle ? _obscureText : widget.obscureText,
      keyboardType: widget.keyboardType,
      textCapitalization: widget.textCapitalization,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      autofocus: widget.autofocus,
      maxLines: widget.maxLines,
      enabled: widget.enabled,
      inputFormatters: widget.inputFormatters,
      maxLength: widget.maxLength,
      autofillHints: widget.autofillHints,
      style: TextStyle(color: colors.onSurface, fontSize: 14),
      decoration: InputDecoration(
        hintText: widget.hintText,
        errorText: widget.errorText,
        counterText: widget.maxLength != null ? '' : null,
        hintStyle: TextStyle(
          color: colors.onSurfaceVariant.opaque(0.6, iReallyMeanIt: true),
          fontSize: 14,
        ),
        filled: true,
        fillColor: colors.surfaceContainerHigh,
        prefixIcon: widget.prefixIcon == null
            ? null
            : Icon(widget.prefixIcon, size: 19, color: colors.onSurfaceVariant),
        suffixIcon: suffix == null
            ? null
            : SizedBox(
                width: 48,
                height: 48,
                child: Center(child: suffix),
              ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: widget.errorText != null ? colors.error : colors.primary,
            width: 1.2,
          ),
        ),
      ),
    );
  }
}
