import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/database/isar_models/offline_media.dart';
import 'package:anymex/database/isar_models/video.dart';
import 'package:anymex/screens/downloads/controller/download_controller.dart';
import 'package:anymex/screens/downloads/model/download_models.dart';
import 'package:anymex/screens/downloads/widgets/download_server_selector.dart';
import 'package:anymex/screens/other_features.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_popup_menu.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/helper/tv_wrapper.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

class ActiveDownloads extends StatefulWidget {
  const ActiveDownloads({super.key});

  @override
  State<ActiveDownloads> createState() => _ActiveDownloadsState();
}

class _ActiveDownloadsState extends State<ActiveDownloads> {
  final Set<String> _collapsedGroupKeys = {};

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<DownloadController>();
    final theme = context.colors;

    return AnymeXScaffold(
      body: Obx(() {
        final animeTasks = controller.activeTasks
            .map((e) => _UnifiedTask.fromAnime(e))
            .toList();
        final mangaTasks = controller.activeMangaTasks
            .map((e) => _UnifiedTask.fromManga(e))
            .toList();
        final tasks = [...animeTasks, ...mangaTasks];

        final Map<String, _MediaDownloadGroup> groupsMap = {};
        for (final task in tasks) {
          final groupKey =
              '${task.isManga ? 'manga' : 'anime'}_${task.mediaTitle}_${task.extensionName}';
          if (!groupsMap.containsKey(groupKey)) {
            final poster = task.media?.poster ??
                task.media?.cover ??
                controller.downloadedMedia
                    .firstWhereOrNull((s) =>
                        s.title.toLowerCase() ==
                        task.mediaTitle.toLowerCase())
                    ?.poster;

            groupsMap[groupKey] = _MediaDownloadGroup(
              key: groupKey,
              mediaTitle: task.mediaTitle,
              isManga: task.isManga,
              extensionName: task.extensionName,
              displaySourceName: task.displaySourceName,
              poster: poster,
              tasks: [task],
            );
          } else {
            groupsMap[groupKey]!.tasks.add(task);
          }
        }
        final groups = groupsMap.values.toList();

        double totalActiveSpeed = 0.0;
        for (final t in tasks) {
          if (t.isDownloading) {
            totalActiveSpeed += controller.getTaskSpeed(t.taskId);
          }
        }

        final retryableCount = tasks
            .where((t) =>
                t.isFailed ||
                t.status == DownloadStatus.awaitingServerSelection)
            .length;
        final canPauseAll =
            tasks.any((t) => t.isDownloading || t.isQueued || t.isRemuxing);
        final canResumeAll = tasks.any((t) => t.isPaused);

        Widget? headerAction;
        if (tasks.isNotEmpty) {
          headerAction = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (totalActiveSpeed > 0) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: theme.primary.opaque(0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.primary.opaque(0.2)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(HugeIcons.strokeRoundedFlash,
                          size: 13, color: theme.primary),
                      const SizedBox(width: 5),
                      AnymeXText(
                        DownloadController.formatSpeed(totalActiveSpeed),
                        size: 11,
                        variant: TextVariant.bold,
                        color: theme.primary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (retryableCount > 0) ...[
                AnymexOnTap(
                  onTap: () => _retryAllGroups(groups, controller),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: AnymeXText(
                      context.l10n.downloadsRetryFailedCount(retryableCount),
                      size: 11,
                      variant: TextVariant.bold,
                      color: theme.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (canPauseAll || canResumeAll)
                AnymexOnTap(
                  onTap: () => _toggleAllPause(
                    groups,
                    controller,
                    pause: canPauseAll,
                  ),
                  child: Tooltip(
                    message: canPauseAll
                        ? context.l10n.downloadsPauseAll
                        : context.l10n.downloadsResumeAll,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: theme.surfaceContainerHighest.opaque(0.4),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        canPauseAll
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 16,
                        color: theme.onSurface,
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        return Column(
          children: [
            NestedHeader(
              title: context.l10n.activeDownloads,
              action: headerAction,
            ),
            Expanded(
              child: groups.isEmpty
                  ? _buildEmptyState(context)
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                      itemCount: groups.length,
                      itemBuilder: (context, index) {
                        final group = groups[index];
                        final isExpanded =
                            !_collapsedGroupKeys.contains(group.key);
                        return _buildMediaExpandableCard(
                          context: context,
                          group: group,
                          isExpanded: isExpanded,
                          controller: controller,
                          onToggleExpand: () {
                            setState(() {
                              if (_collapsedGroupKeys.contains(group.key)) {
                                _collapsedGroupKeys.remove(group.key);
                              } else {
                                _collapsedGroupKeys.add(group.key);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(HugeIcons.strokeRoundedDownload04,
              size: 64, color: context.colors.onSurface.opaque(0.15)),
          const SizedBox(height: 16),
          AnymeXText(context.l10n.noActiveDownloads,
              size: 16,
              variant: TextVariant.semiBold,
              color: context.colors.onSurface.opaque(0.4)),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: AnymeXText(context.l10n.startANewDownloadFromThe,
                size: 13,
                color: context.colors.onSurface.opaque(0.3),
                textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaExpandableCard({
    required BuildContext context,
    required _MediaDownloadGroup group,
    required bool isExpanded,
    required VoidCallback onToggleExpand,
    required DownloadController controller,
  }) {
    final theme = context.colors;

    final activeDownloadingTasks =
        group.tasks.where((t) => t.isDownloading).toList();
    double groupAvgSpeed = 0.0;
    if (activeDownloadingTasks.isNotEmpty) {
      final sum = activeDownloadingTasks.fold<double>(
          0.0, (acc, t) => acc + controller.getTaskSpeed(t.taskId));
      groupAvgSpeed = sum / activeDownloadingTasks.length;
    }

    final hasPausedOnly = group.canResumeAny && !group.canPauseAny;
    final isGroupDownloading = activeDownloadingTasks.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: theme.surfaceContainer.opaque(0.35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isGroupDownloading
              ? theme.primary.opaque(0.25)
              : theme.outline.opaque(0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onToggleExpand,
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(20),
                bottom: Radius.circular(isExpanded ? 0 : 20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: group.poster != null &&
                                  group.poster!.trim().isNotEmpty
                              ? AnymeXImage(
                                  imageUrl: group.poster!,
                                  width: 50,
                                  height: 72,
                                  radius: 12,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  width: 50,
                                  height: 72,
                                  decoration: BoxDecoration(
                                    color: theme.primary.opaque(0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    group.isManga
                                        ? HugeIcons.strokeRoundedBook02
                                        : HugeIcons.strokeRoundedPlayList,
                                    color: theme.primary,
                                    size: 24,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AnymeXText(
                                group.mediaTitle,
                                variant: TextVariant.bold,
                                size: 15,
                                maxLines: 2,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: group.isManga
                                          ? theme.secondaryContainer.opaque(0.35)
                                          : theme.primaryContainer.opaque(0.35),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: AnymeXText(
                                      group.isManga
                                          ? context.l10n.downloadsTypeManga
                                          : context.l10n.downloadsTypeAnime,
                                      size: 10.5,
                                      variant: TextVariant.bold,
                                      color: group.isManga
                                          ? theme.secondary
                                          : theme.primary,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: theme.surfaceContainerHighest
                                          .opaque(0.4),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: AnymeXText(
                                      group.displaySourceName,
                                      size: 10.5,
                                      color: theme.onSurface.opaque(0.7),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: theme.surfaceContainerHighest
                                          .opaque(0.3),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: AnymeXText(
                                      '${group.tasks.length} ${group.isManga ? (group.tasks.length == 1 ? 'ch' : 'chs') : (group.tasks.length == 1 ? 'ep' : 'eps')}',
                                      size: 10.5,
                                      color: theme.onSurface.opaque(0.55),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Builder(builder: (context) {
                                final statusParts = <String>[];
                                if (group.downloadingCount > 0) {
                                  statusParts.add(
                                    context.l10n
                                        .downloadsStatusDownloadingCount(
                                      group.downloadingCount,
                                    ),
                                  );
                                }
                                if (group.pausedCount > 0) {
                                  statusParts.add(
                                    context.l10n.downloadsStatusPausedCount(
                                      group.pausedCount,
                                    ),
                                  );
                                }
                                if (group.failedCount > 0) {
                                  statusParts.add(
                                    context.l10n.downloadsStatusFailedCount(
                                      group.failedCount,
                                    ),
                                  );
                                }
                                if (group.needsServerCount > 0) {
                                  statusParts.add(
                                    context.l10n
                                        .downloadsStatusNeedsServerCount(
                                      group.needsServerCount,
                                    ),
                                  );
                                }
                                final groupSummaryText = isGroupDownloading
                                    ? '${DownloadController.formatSpeed(groupAvgSpeed)} avg'
                                    : (statusParts.isNotEmpty
                                        ? statusParts.join(' · ')
                                        : (group.tasks
                                                .every((t) => t.isQueued)
                                            ? context.l10n.queuedStatus
                                            : (group.tasks
                                                    .every((t) => t.isCompleted)
                                                ? context.l10n
                                                    .downloadsStatusCompleted
                                                : (group.tasks.any((t) =>
                                                        t.status ==
                                                        DownloadStatus
                                                            .fetchingServer)
                                                    ? context
                                                        .l10n.fetchingServer
                                                    : context.l10n
                                                        .downloadsStatusIdle))));
                                final summaryColor = isGroupDownloading
                                    ? theme.primary
                                    : (group.failedCount > 0
                                        ? theme.error
                                        : (group.needsServerCount > 0 ||
                                                hasPausedOnly
                                            ? theme.tertiary
                                            : theme.onSurface.opaque(0.7)));
                                final summaryIcon = isGroupDownloading
                                    ? HugeIcons.strokeRoundedFlash
                                    : (group.failedCount > 0
                                        ? Icons.error_outline_rounded
                                        : (group.needsServerCount > 0
                                            ? Icons.dns_rounded
                                            : (hasPausedOnly
                                                ? Icons.pause_circle_rounded
                                                : (group.tasks.every(
                                                        (t) => t.isQueued)
                                                    ? Icons.schedule_rounded
                                                    : (group.tasks.every((t) =>
                                                            t.isCompleted)
                                                        ? Icons
                                                            .check_circle_rounded
                                                        : Icons
                                                            .sync_rounded)))));
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isGroupDownloading
                                        ? theme.primary.opaque(0.12)
                                        : (group.failedCount > 0
                                            ? theme.error.opaque(0.12)
                                            : (group.needsServerCount > 0 ||
                                                    hasPausedOnly
                                                ? theme.tertiary.opaque(0.12)
                                                : theme.surfaceContainerHighest
                                                    .opaque(0.3))),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        summaryIcon,
                                        size: 12,
                                        color: summaryColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: AnymeXText(
                                          groupSummaryText,
                                          size: 11,
                                          variant: TextVariant.bold,
                                          color: summaryColor,
                                          maxLines: 1,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (group.canRetryAny) ...[
                                  Tooltip(
                                    message: context.l10n.downloadsRetryFailed,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () =>
                                          _retryGroupFailed(group, controller),
                                      child: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: theme.tertiaryContainer
                                              .opaque(0.45),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(Icons.refresh_rounded,
                                            size: 16, color: theme.tertiary),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                if (group.canPauseAny)
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () =>
                                        _toggleGroupPause(group, controller),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color:
                                            theme.primaryContainer.opaque(0.3),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.pause_rounded,
                                          size: 16, color: theme.primary),
                                    ),
                                  )
                                else if (group.canResumeAny)
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () =>
                                        _toggleGroupPause(group, controller),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color:
                                            theme.primaryContainer.opaque(0.3),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.play_arrow_rounded,
                                          size: 16, color: theme.primary),
                                    ),
                                  ),
                                if (group.failedCount > 0) ...[
                                  const SizedBox(width: 6),
                                  AnymeXPopupMenuButton<String>(
                                    items: [
                                      AnymeXMenuItem<String>(
                                        value: 'clear_failed',
                                        title: context.l10n.downloadsClearFailed(
                                            group.failedCount),
                                        leadingIcon: Icons.delete_sweep_rounded,
                                        isDestructive: true,
                                        onTap: () => _clearGroupFailed(
                                            group, controller),
                                      ),
                                    ],
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: theme.surfaceContainerHighest
                                            .opaque(0.4),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.more_vert_rounded,
                                          size: 16,
                                          color: theme.onSurface.opaque(0.75)),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 6),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () =>
                                      _confirmCancelGroup(context, group, controller),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: theme.errorContainer.opaque(0.3),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.close_rounded,
                                        size: 16, color: theme.error),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            AnimatedRotation(
                              turns: isExpanded ? 0.5 : 0.0,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeInOutCubic,
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 24,
                                color: theme.onSurface.opaque(0.6),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (isGroupDownloading ||
                                    group.tasks.any((t) =>
                                        t.status ==
                                        DownloadStatus.fetchingServer)) &&
                                group.averageProgress == 0
                            ? null
                            : group.averageProgress,
                        backgroundColor:
                            theme.surfaceContainerHighest.opaque(0.4),
                        valueColor: AlwaysStoppedAnimation(
                          hasPausedOnly
                              ? theme.primary.opaque(0.4)
                              : theme.primary,
                        ),
                        minHeight: 4.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        AnymeXText(
                          context.l10n.completed(((group.averageProgress * 100).toStringAsFixed(0)).toString(), (group.completedCount).toString(), (group.tasks.length).toString()),
                          size: 11,
                          color: theme.onSurface.opaque(0.55),
                        ),
                        AnymeXText(
                          isExpanded
                              ? context.l10n.hideItems
                              : context.l10n
                                  .showItemsCount('${group.tasks.length}'),
                          size: 11,
                          variant: TextVariant.semiBold,
                          color: theme.primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(color: theme.outline.opaque(0.08), height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: group.tasks
                    .map((t) => _buildChildTaskCard(
                          context: context,
                          task: t,
                          controller: controller,
                          onCancel: () => _cancelTask(t, controller),
                          onRemove: () => _removeTask(t, controller),
                        ))
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChildTaskCard({
    required BuildContext context,
    required _UnifiedTask task,
    required DownloadController controller,
    required VoidCallback onCancel,
    required VoidCallback onRemove,
  }) {
    final theme = context.colors;

    Color statusColor = theme.primary;
    String statusLabel = context.l10n.queuedStatus;
    IconData statusIcon = Icons.schedule_rounded;

    if (task.status == DownloadStatus.fetchingServer) {
      statusColor = theme.primary;
      statusLabel = context.l10n.fetchingServerEllipsis;
      statusIcon = Icons.cloud_sync_rounded;
    } else if (task.status == DownloadStatus.awaitingServerSelection) {
      statusColor = theme.tertiary;
      statusLabel = context.l10n.needsServerSelection;
      statusIcon = Icons.dns_rounded;
    } else if (task.isRemuxing) {
      statusColor = theme.secondary;
      statusLabel = task.progress > 0
          ? context.l10n.ffmpegConvertingPercent(
              (task.progress * 100).toStringAsFixed(0),
            )
          : context.l10n.ffmpegEmbeddingTracks;
      statusIcon = Icons.movie_creation_outlined;
    } else if (task.isDownloading) {
      statusLabel = task.isManga
          ? context.l10n.downloadingStatus
          : '${(task.progress * 100).toStringAsFixed(0)}%';
      statusIcon = Icons.downloading_rounded;
    } else if (task.isPaused) {
      statusColor = theme.tertiary;
      statusLabel = context.l10n
          .pausedPercent((task.progress * 100).toStringAsFixed(0));
      statusIcon = Icons.pause_circle_rounded;
    } else if (task.isCompleted) {
      statusColor = Colors.green.shade400;
      statusLabel = context.l10n.downloadsStatusCompleted;
      statusIcon = Icons.check_circle_rounded;
    } else if (task.isFailed) {
      statusColor = theme.error;
      statusLabel = context.l10n.downloadsStatusFailed;
      statusIcon = Icons.error_outline_rounded;
    } else if (task.isCancelled) {
      statusColor = theme.onSurface.opaque(0.4);
      statusLabel = context.l10n.downloadsStatusCancelled;
      statusIcon = Icons.cancel_outlined;
    }

    final isActive = task.isDownloading ||
        task.isRemuxing ||
        task.isQueued ||
        task.isPaused ||
        task.status == DownloadStatus.fetchingServer;

    final taskSpeed = controller.getTaskSpeed(task.taskId);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.surfaceContainerHighest.opaque(0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.outline.opaque(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: AnymeXText(
                        task.displayId,
                        variant: TextVariant.semiBold,
                        size: 13.5,
                        maxLines: 1,
                      ),
                    ),
                    if (task.qualityOrStatus.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 132),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.primaryContainer.opaque(0.25),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: AnymeXText(
                            task.qualityOrStatus,
                            size: 10,
                            maxLines: 1,
                            color: theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isActive) ...[
                if (task.isDownloading || task.isQueued || task.isRemuxing)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => controller.pauseDownload(task.taskId),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: theme.primaryContainer.opaque(0.3),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.pause_rounded,
                          size: 14, color: theme.primary),
                    ),
                  )
                else if (task.isPaused)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => controller.resumeDownload(task.taskId),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: theme.primaryContainer.opaque(0.3),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.play_arrow_rounded,
                          size: 14, color: theme.primary),
                    ),
                  ),
                const SizedBox(width: 6),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCancel,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: theme.errorContainer.opaque(0.3),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close_rounded,
                        size: 14, color: theme.error),
                  ),
                ),
              ] else
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onRemove,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: theme.surfaceContainerHighest.opaque(0.4),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close_rounded,
                        size: 14, color: theme.onSurface.opaque(0.5)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (task.status == DownloadStatus.fetchingServer) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                backgroundColor: theme.surfaceContainerHighest.opaque(0.4),
                valueColor: AlwaysStoppedAnimation(theme.primary),
                minHeight: 4,
              ),
            ),
            const SizedBox(height: 6),
          ] else if (task.isRemuxing) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: task.progress > 0 ? task.progress : null,
                backgroundColor: theme.surfaceContainerHighest.opaque(0.4),
                valueColor: AlwaysStoppedAnimation(theme.secondary),
                minHeight: 4,
              ),
            ),
            const SizedBox(height: 6),
          ] else if (task.isDownloading || task.isPaused) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: task.progress,
                backgroundColor: theme.surfaceContainerHighest.opaque(0.4),
                valueColor: AlwaysStoppedAnimation(
                  task.isPaused
                      ? theme.primary.opaque(0.4)
                      : theme.primary,
                ),
                minHeight: 4,
              ),
            ),
            const SizedBox(height: 6),
          ] else if (task.isQueued) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                backgroundColor: theme.surfaceContainerHighest.opaque(0.4),
                valueColor: AlwaysStoppedAnimation(theme.primary.opaque(0.3)),
                minHeight: 4,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              Icon(statusIcon, size: 13, color: statusColor),
              const SizedBox(width: 5),
              AnymeXText(
                statusLabel,
                size: 11.5,
                color: statusColor,
                variant: TextVariant.semiBold,
              ),
              const Spacer(),
              if (task.isDownloading)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: theme.primaryContainer.opaque(0.25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(HugeIcons.strokeRoundedFlash,
                          size: 11, color: theme.primary),
                      const SizedBox(width: 4),
                      AnymeXText(
                        DownloadController.formatSpeed(taskSpeed),
                        size: 10.5,
                        variant: TextVariant.bold,
                        color: theme.primary,
                      ),
                    ],
                  ),
                ),
              if (!task.isManga &&
                  task.status == DownloadStatus.awaitingServerSelection) ...[
                const SizedBox(width: 6),
                AnymexOnTap(
                  onTap: () => controller.retryTask(task.taskId),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.surfaceContainerHighest.opaque(0.5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: AnymeXText(
                      context.l10n.retry,
                      size: 10.5,
                      color: theme.onSurface,
                      variant: TextVariant.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                AnymexOnTap(
                  onTap: () => _showManualServerSelection(
                    context,
                    task.originalTask!,
                    preloadedServers: task.originalTask!.availableServers,
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.tertiaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: AnymeXText(
                      context.l10n.selectServer,
                      size: 10.5,
                      color: theme.onTertiaryContainer,
                      variant: TextVariant.bold,
                    ),
                  ),
                ),
              ] else if (task.isFailed) ...[
                if (!task.isManga) ...[
                  const SizedBox(width: 6),
                  AnymexOnTap(
                    onTap: () => _showManualServerSelection(
                      context,
                      task.originalTask!,
                      preloadedServers: task.originalTask!.availableServers,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.surfaceContainerHighest.opaque(0.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: AnymeXText(
                        context.l10n.selectServer,
                        size: 10.5,
                        color: theme.onSurface,
                        variant: TextVariant.bold,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                AnymexOnTap(
                  onTap: () => controller.retryTask(task.taskId),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: AnymeXText(
                      context.l10n.retry,
                      size: 10.5,
                      color: theme.onPrimary,
                      variant: TextVariant.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (task.errorMessage != null && task.isFailed) ...[
            const SizedBox(height: 5),
            AnymeXText(
              task.errorMessage!,
              size: 11,
              color: theme.error.opaque(0.75),
              maxLines: 2,
            ),
          ],
        ],
      ),
    );
  }

  void _toggleGroupPause(
      _MediaDownloadGroup group, DownloadController controller) {
    if (group.canPauseAny) {
      for (final task in group.tasks) {
        if (task.isDownloading || task.isQueued || task.isRemuxing) {
          controller.pauseDownload(task.taskId);
        }
      }
    } else if (group.canResumeAny) {
      for (final task in group.tasks) {
        if (task.isPaused) {
          controller.resumeDownload(task.taskId);
        }
      }
    }
  }

  void _toggleAllPause(
    List<_MediaDownloadGroup> groups,
    DownloadController controller, {
    required bool pause,
  }) {
    for (final group in groups) {
      for (final task in group.tasks) {
        if (pause) {
          if (task.isDownloading || task.isQueued || task.isRemuxing) {
            controller.pauseDownload(task.taskId);
          }
        } else {
          if (task.isPaused) {
            controller.resumeDownload(task.taskId);
          }
        }
      }
    }
  }

  void _retryGroupFailed(
      _MediaDownloadGroup group, DownloadController controller) {
    final ids = group.tasks
        .where((t) =>
            t.isFailed || t.status == DownloadStatus.awaitingServerSelection)
        .map((t) => t.taskId)
        .toList();
    if (ids.isEmpty) return;
    controller.retryFailedTasks(ids, isManga: group.isManga);
  }

  void _retryAllGroups(
    List<_MediaDownloadGroup> groups,
    DownloadController controller,
  ) {
    for (final group in groups) {
      _retryGroupFailed(group, controller);
    }
  }

  void _clearGroupFailed(
      _MediaDownloadGroup group, DownloadController controller) {
    final ids =
        group.tasks.where((t) => t.isFailed).map((t) => t.taskId).toList();
    if (ids.isEmpty) return;
    controller.cancelAndRemoveTasks(ids, isManga: group.isManga);
  }

  void _confirmCancelGroup(
    BuildContext context,
    _MediaDownloadGroup group,
    DownloadController controller,
  ) {
    final hasProgress = group.tasks.any((t) => t.progress > 0);
    if (group.tasks.length <= 1 && !hasProgress) {
      _cancelGroup(group, controller);
      return;
    }
    AnymeXDialog(
      title: context.l10n.downloadsCancelGroupTitle(group.tasks.length),
      message: context.l10n.downloadsCancelGroupMessage(group.mediaTitle),
      confirmText: context.l10n.downloadsCancelAll,
      cancelText: context.l10n.downloadsKeep,
      onConfirm: () => _cancelGroup(group, controller),
    ).show(context);
  }

  void _cancelGroup(_MediaDownloadGroup group, DownloadController controller) {
    setState(() {
      _collapsedGroupKeys.remove(group.key);
    });
    final ids = group.tasks.map((t) => t.taskId).toList();
    controller.cancelAndRemoveTasks(ids, isManga: group.isManga);
  }

  void _cancelTask(_UnifiedTask task, DownloadController controller) {
    controller.cancelAndRemoveTasks([task.taskId], isManga: task.isManga);
  }

  void _removeTask(_UnifiedTask task, DownloadController controller) {
    if (task.isManga) {
      controller.removeMangaTask(task.taskId);
    } else {
      controller.removeTask(task.taskId);
    }
  }

  void _showManualServerSelection(
    BuildContext context,
    ActiveDownloadTask task, {
    List<Video>? preloadedServers,
  }) {
    final controller = Get.find<DownloadController>();
    final source = controller.resolveTaskSource(task);
    final hasPreloaded =
        preloadedServers != null && preloadedServers.isNotEmpty;

    if (source == null && !hasPreloaded) {
      snackBar(context.l10n.sourceNotFound(task.resolvedSourceName));
      return;
    }

    DownloadServerSelector.show(
      context,
      episodes: [task.episode],
      source: source,
      media: task.media ?? OfflineMedia(name: task.mediaTitle),
      initialServers: hasPreloaded ? preloadedServers : null,
      skipPermissionCheck: true,
      confirmLabel: context.l10n.downloadsSelectServerConfirm,
      onServerSelected: (video, selectedAudios) async {
        await controller.manualSelectServerForTask(
          task,
          video,
          selectedAudios: selectedAudios,
        );
      },
    );
  }
}

class _MediaDownloadGroup {
  final String key;
  final String mediaTitle;
  final bool isManga;
  final String extensionName;
  final String displaySourceName;
  final String? poster;
  final List<_UnifiedTask> tasks;

  _MediaDownloadGroup({
    required this.key,
    required this.mediaTitle,
    required this.isManga,
    required this.extensionName,
    required this.displaySourceName,
    this.poster,
    required this.tasks,
  });

  double get averageProgress {
    if (tasks.isEmpty) return 0.0;
    final total = tasks.fold<double>(0.0, (acc, t) => acc + t.progress);
    return total / tasks.length;
  }

  int get downloadingCount => tasks.where((t) => t.isDownloading).length;
  int get queuedCount => tasks.where((t) => t.isQueued).length;
  int get pausedCount => tasks.where((t) => t.isPaused).length;
  int get completedCount => tasks.where((t) => t.isCompleted).length;
  int get failedCount => tasks.where((t) => t.isFailed).length;
  int get needsServerCount => tasks
      .where((t) => t.status == DownloadStatus.awaitingServerSelection)
      .length;

  bool get canPauseAny =>
      tasks.any((t) => t.isDownloading || t.isQueued || t.isRemuxing);
  bool get canResumeAny => tasks.any((t) => t.isPaused);
  bool get canRetryAny => failedCount > 0 || needsServerCount > 0;
}

class _UnifiedTask {
  final ActiveDownloadTask? originalTask;
  final ActiveMangaDownloadTask? originalMangaTask;
  final String taskId;
  final String mediaTitle;
  final String extensionName;
  final String displaySourceName;
  final String displayId;
  final double progress;
  final String? errorMessage;
  final bool isManga;
  final String qualityOrStatus;
  final OfflineMedia? media;

  final bool isDownloading;
  final bool isRemuxing;
  final bool isPaused;
  final bool isCompleted;
  final bool isFailed;
  final bool isCancelled;
  final bool isQueued;
  final DownloadStatus? status;

  _UnifiedTask.fromAnime(ActiveDownloadTask task)
      : originalTask = task,
        originalMangaTask = null,
        taskId = task.taskId,
        mediaTitle = task.mediaTitle,
        extensionName = task.extensionName,
        displaySourceName = task.resolvedSourceName,
        displayId = task.episodeDisplayId,
        progress = task.progress,
        errorMessage = task.errorMessage,
        isManga = false,
        qualityOrStatus = task.videoQuality,
        status = task.status,
        media = task.media,
        isDownloading = task.status == DownloadStatus.downloading,
        isRemuxing = task.status == DownloadStatus.remuxing,
        isPaused = task.status == DownloadStatus.paused,
        isCompleted = task.status == DownloadStatus.completed,
        isFailed = task.status == DownloadStatus.failed,
        isCancelled = task.status == DownloadStatus.cancelled,
        isQueued = task.status == DownloadStatus.queued;

  _UnifiedTask.fromManga(ActiveMangaDownloadTask task)
      : originalTask = null,
        originalMangaTask = task,
        taskId = task.taskId,
        mediaTitle = task.mediaTitle,
        extensionName = task.extensionName,
        displaySourceName = task.extensionName,
        displayId = task.chapterDisplay,
        progress = task.progress,
        errorMessage = task.errorMessage,
        isManga = true,
        qualityOrStatus = task.status == MangaDownloadStatus.fetchingPages
            ? Get.context!.l10n.pagesLabel
            : Get.context!.l10n.imagesLabel,
        status = null,
        media = task.media,
        isDownloading = task.status == MangaDownloadStatus.downloading ||
            task.status == MangaDownloadStatus.fetchingPages,
        isRemuxing = false,
        isPaused = task.status == MangaDownloadStatus.paused,
        isCompleted = task.status == MangaDownloadStatus.completed,
        isFailed = task.status == MangaDownloadStatus.failed,
        isCancelled = task.status == MangaDownloadStatus.cancelled,
        isQueued = task.status == MangaDownloadStatus.queued;
}
