import 'package:anymex/controllers/services/ffmpeg/media_remux_service.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/downloads/controller/download_controller.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_linear_indicator.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_progress.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/helper/tv_wrapper.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ConvertExistingSheet extends StatefulWidget {
  const ConvertExistingSheet({super.key});

  @override
  State<ConvertExistingSheet> createState() => _ConvertExistingSheetState();
}

class _ConvertExistingSheetState extends State<ConvertExistingSheet> {
  final DownloadController _controller = Get.find<DownloadController>();

  bool _loading = true;
  bool _converting = false;
  bool _cancelRequested = false;
  String? _activeTaskId;
  int _currentIndex = 0;
  int _totalToConvert = 0;
  double _itemProgress = 0.0;
  String _activeLabel = '';

  List<ConvertibleEpisode> _items = const [];
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _loading = true);
    final found = await _controller.findConvertibleEpisodes();
    if (!mounted) return;
    setState(() {
      _items = found;
      _selectedIds
        ..clear()
        ..addAll(found.map((e) => e.id));
      _loading = false;
    });
  }

  Future<void> _cancelConversion() async {
    _cancelRequested = true;
    final taskId = _activeTaskId;
    if (taskId != null) {
      await MediaRemuxService.instance.cancel(taskId);
    }
  }

  Future<void> _startConversion() async {
    final queue =
        _items.where((item) => _selectedIds.contains(item.id)).toList();
    if (queue.isEmpty) return;

    setState(() {
      _converting = true;
      _cancelRequested = false;
      _currentIndex = 0;
      _totalToConvert = queue.length;
      _itemProgress = 0.0;
      _activeLabel = '';
    });

    var converted = 0;
    var failed = 0;

    for (var i = 0; i < queue.length; i++) {
      if (_cancelRequested || !mounted) break;
      final item = queue[i];
      final taskId = 'convert_${DateTime.now().millisecondsSinceEpoch}_$i';
      _activeTaskId = taskId;

      setState(() {
        _currentIndex = i + 1;
        _itemProgress = 0.0;
        _activeLabel =
            context.l10n.mediaTitleEp(item.summary.title, item.episode.number);
      });

      final result = await _controller.convertExistingEpisode(
        item,
        taskId: taskId,
        onProgress: (prog) {
          if (!mounted) return;
          setState(() => _itemProgress = prog);
        },
      );

      if (result.cancelled) break;
      if (result.success) {
        converted++;
      } else {
        failed++;
      }
    }

    _activeTaskId = null;
    if (!mounted) return;

    final l10n = context.l10n;
    setState(() => _converting = false);

    if (_cancelRequested) {
      infoSnackBar(l10n.ffmpegConversionCancelled(converted));
    } else if (failed == 0) {
      successSnackBar(l10n.ffmpegConvertedCount(converted));
    } else {
      warningSnackBar(l10n.ffmpegConvertedPartial(converted, failed));
    }

    await _scan();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    final targetLabel =
        RemuxOptions.fromStorage().outputContainer.toUpperCase();

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Stack(
        children: [
          Column(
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
                      Icons.movie_creation_outlined,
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
                          l10n.ffmpegConvertExistingTitle,
                          size: 17,
                          variant: TextVariant.bold,
                          maxLines: 1,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primary
                                    .opaque(0.14, iReallyMeanIt: true),
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(12),
                                  right: Radius.circular(4),
                                ),
                              ),
                              child: AnymeXText(
                                targetLabel,
                                size: 11,
                                variant: TextVariant.bold,
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest
                                    .opaque(0.7, iReallyMeanIt: true),
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(4),
                                  right: Radius.circular(12),
                                ),
                              ),
                              child: AnymeXText(
                                _loading
                                    ? l10n.ffmpegScanning
                                    : l10n.ffmpegSelectedCount(
                                        _selectedIds.length,
                                        _items.length,
                                      ),
                                size: 11,
                                variant: TextVariant.semiBold,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  AnymexOnTap(
                    onTap: _converting
                        ? null
                        : () => Navigator.of(context).pop(),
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
                        color: colors.onSurface
                            .withValues(alpha: _converting ? 0.35 : 1.0),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_converting) ...[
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
                        l10n.ffmpegConvertingProgress(
                          _currentIndex,
                          _totalToConvert,
                        ),
                        size: 13.5,
                        variant: TextVariant.bold,
                      ),
                      const SizedBox(height: 4),
                      AnymeXText(
                        _activeLabel,
                        size: 12,
                        color: colors.onSurfaceVariant,
                        maxLines: 1,
                      ),
                      const SizedBox(height: 12),
                      AnymeXLinearIndicator(
                        value: _itemProgress > 0 ? _itemProgress : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 76),
              ] else if (_loading) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 42),
                  child: Center(child: AnymeXProgressIndicator()),
                ),
              ] else if (_items.isEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 32,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer
                        .opaque(0.45, iReallyMeanIt: true),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 36,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 10),
                      AnymeXText(
                        l10n.ffmpegAllUpToDateTitle,
                        size: 14,
                        variant: TextVariant.semiBold,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      AnymeXText(
                        l10n.ffmpegAllUpToDateSubtitle,
                        size: 12,
                        color: colors.onSurfaceVariant,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ] else ...[
                Flexible(
                  child: ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                      ],
                      stops: [0.0, 0.86, 1.0],
                    ).createShader(rect),
                    blendMode: BlendMode.dstIn,
                    child: ListView.builder(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 76),
                      itemCount: _items.length,
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        final selected = _selectedIds.contains(item.id);
                        final isFirst = index == 0;
                        final isLast = index == _items.length - 1;
                        final radius = selected
                            ? BorderRadius.circular(22)
                            : BorderRadius.vertical(
                                top: Radius.circular(isFirst ? 18 : 4),
                                bottom: Radius.circular(isLast ? 18 : 4),
                              );

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: AnymeXTile.checkbox(
                            title: l10n.mediaTitleEp(
                                item.summary.title, item.episode.number),
                            subtitle: item.reason,
                            value: selected,
                            borderRadius: radius,
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedIds.add(item.id);
                                } else {
                                  _selectedIds.remove(item.id);
                                }
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_converting)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnymeXContainerButton(
                height: 52,
                width: double.infinity,
                radius: 26,
                color: colors.errorContainer,
                onTap: _cancelConversion,
                child: AnymeXText(
                  l10n.ffmpegCancelConversion,
                  size: 14,
                  variant: TextVariant.bold,
                  color: colors.onErrorContainer,
                ),
              ),
            )
          else if (!_loading && _items.isNotEmpty)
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
                        setState(() {
                          if (_selectedIds.length == _items.length) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds.addAll(_items.map((e) => e.id));
                          }
                        });
                      },
                      child: AnymeXText(
                        _selectedIds.length == _items.length
                            ? l10n.ffmpegSelectNone
                            : l10n.all,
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
                      color: _selectedIds.isEmpty
                          ? colors.surfaceContainerHighest
                              .withValues(alpha: 0.4)
                          : colors.primary,
                      onTap: _selectedIds.isEmpty ? null : _startConversion,
                      child: AnymeXText(
                        l10n.ffmpegConvertAction(_selectedIds.length),
                        size: 14,
                        variant: TextVariant.bold,
                        color: _selectedIds.isEmpty
                            ? colors.onSurface.withValues(alpha: 0.4)
                            : colors.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
