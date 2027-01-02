import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/controllers/services/ffmpeg/media_remux_service.dart';
import 'package:anymex/controllers/settings/settings.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/screens/downloads/services/download_paths.dart';
import 'package:anymex/screens/downloads/widgets/convert_existing_sheet.dart';
import 'package:anymex/screens/downloads/widgets/ffmpeg_advanced_sheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:iconsax/iconsax.dart';

class SettingsDownloads extends StatefulWidget {
  const SettingsDownloads({super.key});

  @override
  State<SettingsDownloads> createState() => _SettingsDownloadsState();
}

class _SettingsDownloadsState extends State<SettingsDownloads> {
  String _containerSubtitle(BuildContext context, String container) {
    final l10n = context.l10n;
    switch (container) {
      case 'mp4':
        return l10n.ffmpegContainerMp4Desc;
      case 'mov':
        return l10n.ffmpegContainerMovDesc;
      case 'm4v':
        return l10n.ffmpegContainerM4vDesc;
      case 'ts':
        return l10n.ffmpegContainerTsDesc;
      case 'original':
        return l10n.ffmpegContainerOriginalDesc;
      default:
        return l10n.ffmpegContainerMkvDesc;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<Settings>();
    final l10n = context.l10n;

    return AnymeXScaffold(
      showHeader: true,
      headerTitle: l10n.downloadSettings,
      body: Builder(
        builder: (ctx) => SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.0, AnymeXHeaderScope.of(ctx), 16.0, 30.0),
                  child: Obx(
                    () => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnymeXSectionBuilder(
                          title: l10n.storagePath,
                          children: [
                            AnymeXTile(
                              icon: Iconsax.folder_open,
                              title: l10n.downloadPath,
                              subtitle: settings.downloadPath.value.isEmpty
                                  ? l10n.defaultInternalStorage
                                  : settings.downloadPath.value,
                              onTap: () async {
                                String? result = await FilePicker.platform
                                    .getDirectoryPath();
                                if (result != null) {
                                  settings.saveDownloadPath(result);
                                }
                              },
                            ),
                            if (settings.downloadPath.value.isNotEmpty)
                              AnymeXTile(
                                icon: Icons.refresh_rounded,
                                title: l10n.resetDownloadPath,
                                subtitle: l10n.restoreToDefaultInternalStorage,
                                showChevron: false,
                                onTap: () => settings.saveDownloadPath(''),
                              ),
                            AnymeXTile.toggle(
                              icon: Icons.visibility_off_outlined,
                              title: 'Hide Anime from Gallery',
                              subtitle:
                                  'Add a .nomedia file in the Anime downloads folder so videos stay hidden from your gallery',
                              value: DownloadKeys.hideAnimeFromGallery
                                  .get<bool>(true),
                              onChanged: (v) async {
                                DownloadKeys.hideAnimeFromGallery.set(v);
                                setState(() {});
                                final root = await DownloadPaths.getRootDir();
                                await DownloadPaths.ensureNoMediaInDownloadDirs(
                                  root.path,
                                  hideAnime: v,
                                );
                              },
                            ),
                          ],
                        ),
                        AnymeXSectionBuilder(
                          title: l10n.concurrencyLimits,
                          children: [
                            AnymeXTile.slider(
                              icon: Iconsax.arrow_right_1,
                              title: l10n.globalConcurrencyLimit,
                              subtitle: l10n.numberOfActiveDownloadTasks,
                              value: settings.concurrentDownloads.value.toDouble(),
                              min: 1,
                              max: 10,
                              divisions: 9,
                              valueTransformer: (v) => v.toInt().toString(),
                              onChanged: (v) =>
                                  settings.saveConcurrentDownloads(v.toInt()),
                            ),
                            AnymeXTile.slider(
                              icon: Iconsax.video,
                              title: l10n.hlsParallelSegments,
                              subtitle:
                                  l10n.parallelSegmentsForVideoDownloader,
                              value: settings.hlsParallelSegments.value
                                  .toDouble(),
                              min: 1,
                              max: 10,
                              divisions: 9,
                              valueTransformer: (v) => v.toInt().toString(),
                              onChanged: (v) =>
                                  settings.saveHlsParallelSegments(v.toInt()),
                            ),
                            AnymeXTile.slider(
                              icon: Iconsax.document_download,
                              title: l10n.downloadChunks,
                              subtitle: l10n.numberOfParallelChunksPerDownload,
                              value: settings.downloadChunks.value
                                  .toDouble(),
                              min: 1,
                              max: 8,
                              divisions: 7,
                              valueTransformer: (v) => v.toInt().toString(),
                              onChanged: (v) =>
                                  settings.saveDownloadChunks(v.toInt()),
                            ),
                          ],
                        ),
                        AnymeXSectionBuilder(
                          title: l10n.ffmpegPostProcessing,
                          children: [
                            if (!MediaRemuxService.isSupported)
                              AnymeXTile(
                                icon: Icons.info_outline_rounded,
                                title: l10n.ffmpegUnavailableTitle,
                                subtitle: l10n.ffmpegUnavailableSubtitle,
                                showChevron: false,
                              )
                            else ...[
                              () {
                                final ffmpegAddon = MediaRemuxService.addon;
                                if (ffmpegAddon.installed.value) {
                                  return const SizedBox.shrink();
                                }
                                final downloading =
                                    ffmpegAddon.downloading.value;
                                final pct =
                                    (ffmpegAddon.progress.value * 100).round();
                                return AnymeXTile(
                                  icon: Icons.download_for_offline_outlined,
                                  title: l10n.ffmpegAddonRequiredTitle,
                                  subtitle: downloading
                                      ? l10n.ffmpegAddonDownloadingSubtitle(pct)
                                      : l10n.ffmpegAddonRequiredSubtitle,
                                  showChevron: !downloading,
                                  onTap: downloading
                                      ? null
                                      : () async {
                                          try {
                                            await ffmpegAddon.install();
                                            if (context.mounted) {
                                              successSnackBar(
                                                l10n.ffmpegAddonInstalled,
                                              );
                                            }
                                          } catch (e) {
                                            if (context.mounted) {
                                              errorSnackBar(
                                                l10n.ffmpegAddonInstallFailed(
                                                  e.toString(),
                                                ),
                                              );
                                            }
                                          }
                                        },
                                );
                              }(),
                              // options appear once the add-on is installed
                              if (MediaRemuxService.addon.installed.value) ...[
                              AnymeXTile.toggle(
                                icon: Icons.movie_creation_outlined,
                                title: l10n.ffmpegEnableTitle,
                                subtitle: l10n.ffmpegEnableSubtitle,
                                value: settings.enableFfmpegRemux.value,
                                onChanged: settings.saveEnableFfmpegRemux,
                              ),
                              if (settings.enableFfmpegRemux.value) ...[
                                AnymeXTile.pills<String>(
                                  icon: Icons.video_file_outlined,
                                  title: l10n.ffmpegOutputContainerTitle,
                                  subtitle: _containerSubtitle(
                                    context,
                                    settings.outputContainer.value,
                                  ),
                                  value: settings.outputContainer.value,
                                  wrap: true,
                                  options: const [
                                    'mkv',
                                    'mp4',
                                    'mov',
                                    'm4v',
                                    'ts',
                                    'original',
                                  ],
                                  optionLabelTransformer: (v) {
                                    switch (v) {
                                      case 'mp4':
                                        return 'MP4';
                                      case 'mov':
                                        return 'MOV';
                                      case 'm4v':
                                        return 'M4V';
                                      case 'ts':
                                        return 'TS';
                                      case 'original':
                                        return l10n.original;
                                      default:
                                        return 'MKV';
                                    }
                                  },
                                  onChanged: (v) =>
                                      settings.saveOutputContainer(v),
                                ),
                                AnymeXTile.toggle(
                                  icon: Icons.swap_horiz_rounded,
                                  title: l10n.ffmpegRemuxDirectTitle,
                                  subtitle: l10n.ffmpegRemuxDirectSubtitle,
                                  value: settings.remuxDirectFiles.value,
                                  onChanged: settings.saveRemuxDirectFiles,
                                ),
                                AnymeXTile.toggle(
                                  icon: Icons.subtitles_outlined,
                                  title: l10n.ffmpegEmbedSubsTitle,
                                  subtitle: l10n.ffmpegEmbedSubsSubtitle,
                                  value: settings.embedSubtitles.value,
                                  onChanged: settings.saveEmbedSubtitles,
                                ),
                                if (settings.embedSubtitles.value) ...[
                                  AnymeXTile.toggle(
                                    icon: Icons.star_outline_rounded,
                                    title: l10n.ffmpegDefaultSubTitle,
                                    subtitle: l10n.ffmpegDefaultSubSubtitle,
                                    value: settings.setDefaultSubtitle.value,
                                    onChanged: settings.saveSetDefaultSubtitle,
                                  ),
                                  AnymeXTile.toggle(
                                    icon: Icons.folder_copy_outlined,
                                    title: l10n.ffmpegKeepSubsTitle,
                                    subtitle: l10n.ffmpegKeepSubsSubtitle,
                                    value: settings.keepSeparateSubtitles.value,
                                    onChanged:
                                        settings.saveKeepSeparateSubtitles,
                                  ),
                                ],
                                AnymeXTile.toggle(
                                  icon: Icons.audiotrack_outlined,
                                  title: l10n.ffmpegEmbedAudioTitle,
                                  subtitle: l10n.ffmpegEmbedAudioSubtitle,
                                  value: settings.embedAudio.value,
                                  onChanged: settings.saveEmbedAudio,
                                ),
                                if (settings.embedAudio.value)
                                  AnymeXTile.toggle(
                                    icon: Icons.library_music_outlined,
                                    title: l10n.ffmpegKeepAudioTitle,
                                    subtitle: l10n.ffmpegKeepAudioSubtitle,
                                    value: settings.keepSeparateAudio.value,
                                    onChanged: settings.saveKeepSeparateAudio,
                                  ),
                                AnymeXTile.toggle(
                                  icon: Icons.label_outline_rounded,
                                  title: l10n.ffmpegEmbedMetadataTitle,
                                  subtitle: l10n.ffmpegEmbedMetadataSubtitle,
                                  value: settings.embedMetadata.value,
                                  onChanged: settings.saveEmbedMetadata,
                                ),
                                AnymeXTile.toggle(
                                  icon: Icons.image_outlined,
                                  title: l10n.ffmpegEmbedCoverTitle,
                                  subtitle: l10n.ffmpegEmbedCoverSubtitle,
                                  value: settings.embedCoverArt.value,
                                  onChanged: settings.saveEmbedCoverArt,
                                ),
                                if (settings.outputContainer.value == 'mp4' ||
                                    settings.outputContainer.value == 'mov' ||
                                    settings.outputContainer.value == 'm4v')
                                  AnymeXTile.toggle(
                                    icon: Icons.bolt_rounded,
                                    title: l10n.ffmpegFastStartTitle,
                                    subtitle: l10n.ffmpegFastStartSubtitle,
                                    value: settings.fastStartMp4.value,
                                    onChanged: settings.saveFastStartMp4,
                                  ),
                                AnymeXTile.toggle(
                                  icon: Icons.shield_outlined,
                                  title: l10n.ffmpegFallbackTitle,
                                  subtitle: l10n.ffmpegFallbackSubtitle,
                                  value: settings.fallbackOnRemuxError.value,
                                  onChanged: settings.saveFallbackOnRemuxError,
                                ),
                                AnymeXTile(
                                  icon: Icons.tune_rounded,
                                  title: l10n.ffmpegAdvancedTitle,
                                  subtitle:
                                      settings.customFfmpegArgs.value.isEmpty
                                          ? l10n.ffmpegAdvancedEmptySubtitle
                                          : settings.customFfmpegArgs.value,
                                  onTap: () => AnymeXSheet.custom(
                                    const FfmpegAdvancedSheet(),
                                    context,
                                  ),
                                ),
                                AnymeXTile(
                                  icon: Icons.auto_awesome_motion_outlined,
                                  title: l10n.ffmpegConvertExistingTitle,
                                  subtitle: l10n.ffmpegConvertExistingSubtitle,
                                  onTap: () => AnymeXSheet.custom(
                                    const ConvertExistingSheet(),
                                    context,
                                  ),
                                ),
                              ],
                              ],
                            ],
                          ],
                        ),
                        AnymeXSectionBuilder(
                          title: context.l10n.notifications,
                          children: [
                            AnymeXTile.toggle(
                              icon: Icons.notifications_active_outlined,
                              title: context.l10n.downloadNotifications,
                              subtitle:
                                  context.l10n.showRichNotificationWithPoster,
                              value: KvHelper.get<bool>(
                                  'download_notifications_enabled',
                                  defaultVal: true),
                              onChanged: (v) {
                                KvHelper.set(
                                    'download_notifications_enabled', v);
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
      ),
    );
  }
}
