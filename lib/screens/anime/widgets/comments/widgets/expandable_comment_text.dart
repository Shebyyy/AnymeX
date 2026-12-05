import 'package:anymex/database/comments/model/comment.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/anime/widgets/comments/controller/comments_controller.dart';
import 'package:anymex/screens/anime/widgets/comments/discord_markdown.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Expandable comment text widget supporting:
/// - Markdown formatting via [DiscordMarkdown]
/// - Tap-to-reveal spoiler banners
/// - Automatic overflow detection
/// - Smooth gradient fade clamp when collapsed (~5 lines)
/// - "Read more" and "Show less" toggle controls
class ExpandableCommentText extends StatefulWidget {
  final String text;
  final bool isSpoiler;
  final ColorScheme colorScheme;
  final TextStyle? baseStyle;
  final double fontSize;
  final int maxCollapsedLines;

  const ExpandableCommentText({
    super.key,
    required this.text,
    required this.colorScheme,
    this.isSpoiler = false,
    this.baseStyle,
    this.fontSize = 14.0,
    this.maxCollapsedLines = 5,
  });

  @override
  State<ExpandableCommentText> createState() => _ExpandableCommentTextState();
}

class _ExpandableCommentTextState extends State<ExpandableCommentText> {
  bool _isRevealed = false;
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colorScheme;

    // 1. If spoiler and not yet revealed, show tap-to-reveal spoiler card
    if (widget.isSpoiler && !_isRevealed) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _isRevealed = true);
        },
        child: AnymeXContainer(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: colors.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.25),
          ),
          child: Row(
            children: [
              Icon(
                Icons.visibility_off_rounded,
                size: 15,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              AnymeXText(
                context.l10n.spoilerDashTapToReveal,
                color: colors.onSurfaceVariant,
                size: 12.5,
                variant: TextVariant.semiBold,
                fontStyle: FontStyle.italic,
                maxLines: null,
              ),
            ],
          ),
        ),
      );
    }

    final effectiveStyle = widget.baseStyle ??
        TextStyle(
          fontSize: widget.fontSize,
          height: 1.4,
          color: colors.onSurface.withValues(alpha: 0.9),
        );

    final resolvedLineHeight =
        (effectiveStyle.fontSize ?? widget.fontSize) *
            (effectiveStyle.height ?? 1.4);
    final maxCollapsedHeight = resolvedLineHeight * widget.maxCollapsedLines;

    final markdownWidget = DiscordMarkdown(
      text: widget.text,
      colorScheme: colors,
      fontSize: widget.fontSize,
      baseStyle: effectiveStyle,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 60;

        // Measure text height using TextPainter to detect overflow accurately
        final textPainter = TextPainter(
          text: TextSpan(text: widget.text, style: effectiveStyle),
          textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        )..layout(maxWidth: availableWidth);

        final newlineCount = widget.text.split('\n').length;
        final bool isOverflowing =
            textPainter.height > (maxCollapsedHeight + 8) ||
                newlineCount > widget.maxCollapsedLines;

        if (!isOverflowing) {
          return markdownWidget;
        }

        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_isExpanded)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _isExpanded = true);
                  },
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(maxHeight: maxCollapsedHeight),
                    child: ClipRect(
                      child: ShaderMask(
                        shaderCallback: (rect) {
                          return const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black,
                              Colors.black,
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.65, 1.0],
                          ).createShader(rect);
                        },
                        blendMode: BlendMode.dstIn,
                        child: markdownWidget,
                      ),
                    ),
                  ),
                )
              else
                markdownWidget,
              const SizedBox(height: 4),
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _isExpanded = !_isExpanded);
                },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: AnymeXText(
                    _isExpanded ? 'Show less' : 'Read more',
                    size: 12,
                    color: colors.primary,
                    variant: TextVariant.semiBold,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

const List<Map<String, String>> kTranslateLanguages = [
  {'code': 'en', 'name': 'English'},
  {'code': 'ja', 'name': 'Japanese'},
  {'code': 'es', 'name': 'Spanish'},
  {'code': 'fr', 'name': 'French'},
  {'code': 'de', 'name': 'German'},
  {'code': 'pt', 'name': 'Portuguese'},
  {'code': 'id', 'name': 'Indonesian'},
  {'code': 'ar', 'name': 'Arabic'},
  {'code': 'hi', 'name': 'Hindi'},
  {'code': 'ko', 'name': 'Korean'},
  {'code': 'zh', 'name': 'Chinese'},
];

void showTranslateLanguagePicker(
  BuildContext context,
  CommentSectionController controller,
  Comment comment,
) {
  final colorScheme = Theme.of(context).colorScheme;
  final currentLang = controller.commentumService.preferredTranslateLanguage.value;

  AnymeXSheet.custom(
    SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: AnymeXContainer(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const AnymeXText(
              'Translate Comment',
              size: 16,
              variant: TextVariant.bold,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kTranslateLanguages.map((lang) {
                final code = lang['code']!;
                final name = lang['name']!;
                final selected = currentLang == code;
                return GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    controller.translateComment(comment, targetLanguage: code);
                  },
                  child: AnymeXContainer(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    color: selected
                        ? colorScheme.primary.withValues(alpha: 0.16)
                        : colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                    child: AnymeXText(
                      name,
                      size: 12.5,
                      variant:
                          selected ? TextVariant.bold : TextVariant.semiBold,
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    ),
    context,
  );
}

class CommentBodyWithTranslation extends StatelessWidget {
  final Comment comment;
  final CommentSectionController controller;
  final bool isSpoiler;
  final ColorScheme colorScheme;
  final TextStyle? baseStyle;
  final double fontSize;
  final int maxCollapsedLines;

  const CommentBodyWithTranslation({
    super.key,
    required this.comment,
    required this.controller,
    required this.colorScheme,
    this.isSpoiler = false,
    this.baseStyle,
    this.fontSize = 14.0,
    this.maxCollapsedLines = 5,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final translation = controller.translatedComments[comment.id];
      final isTranslating = controller.translatingComments.contains(comment.id);
      final showOriginal =
          controller.showingOriginalComments.contains(comment.id);
      final hasTranslation = translation != null &&
          (translation['translated_content']?.toString().isNotEmpty ?? false);
      final displayText = (hasTranslation && !showOriginal)
          ? translation['translated_content'].toString()
          : comment.commentText;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExpandableCommentText(
            text: displayText,
            isSpoiler: isSpoiler,
            colorScheme: colorScheme,
            fontSize: fontSize,
            baseStyle: baseStyle,
            maxCollapsedLines: maxCollapsedLines,
          ),
          if (isTranslating)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 11,
                    height: 11,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnymeXText(
                    'Translating...',
                    size: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            )
          else if (hasTranslation)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  GestureDetector(
                    onTap: () => controller.toggleTranslationOriginal(comment.id),
                    child: AnymeXContainer(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      color: colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: colorScheme.primary.withValues(alpha: 0.25),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.translate_rounded,
                              size: 12, color: colorScheme.primary),
                          const SizedBox(width: 4),
                          AnymeXText(
                            showOriginal
                                ? 'Show translation'
                                : 'Translated${(translation['language_name']?.toString().isNotEmpty ?? false) ? ' (${translation['language_name']})' : ''} · Show original',
                            size: 10.5,
                            variant: TextVariant.semiBold,
                            color: colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () =>
                        showTranslateLanguagePicker(context, controller, comment),
                    child: AnymeXText(
                      'Language',
                      size: 10.5,
                      color: colorScheme.onSurfaceVariant,
                      variant: TextVariant.semiBold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}
