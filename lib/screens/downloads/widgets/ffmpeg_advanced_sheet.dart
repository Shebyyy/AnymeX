import 'package:anymex/controllers/services/ffmpeg/media_remux_service.dart';
import 'package:anymex/controllers/settings/settings.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/helper/tv_wrapper.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class FfmpegAdvancedSheet extends StatefulWidget {
  const FfmpegAdvancedSheet({super.key});

  @override
  State<FfmpegAdvancedSheet> createState() => _FfmpegAdvancedSheetState();
}

class _FfmpegAdvancedSheetState extends State<FfmpegAdvancedSheet> {
  late final Settings _settings = Get.find<Settings>();
  late final TextEditingController _argsController = TextEditingController(
    text: _settings.customFfmpegArgs.value,
  );

  @override
  void dispose() {
    _argsController.dispose();
    super.dispose();
  }

  void _apply() {
    final l10n = context.l10n;
    final raw = _argsController.text.trim();
    _settings.saveCustomFfmpegArgs(raw);
    Navigator.of(context).pop();
    successSnackBar(
      raw.isEmpty ? l10n.ffmpegCustomArgsCleared : l10n.ffmpegCustomArgsSaved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    final parsed = MediaRemuxService.sanitizeCustomArgs(_argsController.text);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Stack(
          children: [
            SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 80),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer
                              .opaque(0.45, iReallyMeanIt: true),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          size: 20,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AnymeXText(
                              l10n.ffmpegAdvancedSheetTitle,
                              size: 17,
                              variant: TextVariant.bold,
                              maxLines: 1,
                            ),
                            const SizedBox(height: 2),
                            AnymeXText(
                              l10n.ffmpegAdvancedSheetSubtitle,
                              size: 12,
                              color: colors.onSurfaceVariant,
                              maxLines: 1,
                            ),
                          ],
                        ),
                      ),
                      AnymexOnTap(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest
                                .opaque(0.6, iReallyMeanIt: true),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer
                          .opaque(0.45, iReallyMeanIt: true),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnymeXText(
                          l10n.ffmpegCustomArgsLabel,
                          size: 13,
                          variant: TextVariant.semiBold,
                          color: colors.onSurface,
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _argsController,
                          maxLines: 3,
                          minLines: 2,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.onSurface,
                          ),
                          decoration: InputDecoration(
                            hintText: l10n.ffmpegCustomArgsHint,
                            hintStyle: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant
                                  .withValues(alpha: 0.7),
                            ),
                            filled: true,
                            fillColor: colors.surfaceContainerHighest
                                .opaque(0.4, iReallyMeanIt: true),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                        ),
                        if (parsed.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          AnymeXText(
                            l10n.ffmpegParsedTokens(
                              parsed.length,
                              parsed.join(' '),
                            ),
                            size: 11.5,
                            color: colors.primary,
                            maxLines: 3,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer
                          .opaque(0.45, iReallyMeanIt: true),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AnymeXText(
                            l10n.ffmpegVersionNote,
                            size: 12,
                            color: colors.onSurfaceVariant,
                            maxLines: 5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Row(
                children: [
                  Expanded(
                    child: AnymeXContainerButton(
                      height: 52,
                      width: double.infinity,
                      radius: 26,
                      color: colors.surfaceContainerHighest
                          .opaque(0.7, iReallyMeanIt: true),
                      onTap: () {
                        _argsController.clear();
                        setState(() {});
                      },
                      child: AnymeXText(
                        l10n.reset,
                        size: 14,
                        variant: TextVariant.bold,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: AnymeXContainerButton(
                      height: 52,
                      width: double.infinity,
                      radius: 26,
                      color: colors.primary,
                      onTap: _apply,
                      child: AnymeXText(
                        l10n.apply,
                        size: 14,
                        variant: TextVariant.bold,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
