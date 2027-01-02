import 'dart:async';
import 'dart:io';

import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/database/isar_models/track.dart' as hive;
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/utils/logger.dart';
import 'package:anymex_extension_runtime_bridge/anymex_extension_runtime_bridge.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

class RemuxTrackInput {
  final String filePath;
  final String title;
  final String? language;

  const RemuxTrackInput({
    required this.filePath,
    required this.title,
    this.language,
  });
}

class RemuxMetadata {
  final String? showTitle;
  final String? episodeTitle;
  final String? episodeNumber;
  final String? seasonNumber;
  final String? comment;

  const RemuxMetadata({
    this.showTitle,
    this.episodeTitle,
    this.episodeNumber,
    this.seasonNumber,
    this.comment,
  });

  bool get hasAny =>
      (showTitle?.trim().isNotEmpty ?? false) ||
      (episodeTitle?.trim().isNotEmpty ?? false) ||
      (episodeNumber?.trim().isNotEmpty ?? false) ||
      (seasonNumber?.trim().isNotEmpty ?? false) ||
      (comment?.trim().isNotEmpty ?? false);
}

class RemuxOptions {
  final bool enabled;
  final String outputContainer;
  final bool remuxDirectFiles;
  final bool embedSubtitles;
  final bool embedAudio;
  final bool setDefaultSubtitle;
  final bool keepSeparateSubtitles;
  final bool keepSeparateAudio;
  final bool fastStartMp4;
  final bool fallbackOnError;
  final bool embedMetadata;
  final bool embedCoverArt;
  final String customArgs;

  const RemuxOptions({
    this.enabled = true,
    this.outputContainer = 'mkv',
    this.remuxDirectFiles = true,
    this.embedSubtitles = true,
    this.embedAudio = true,
    this.setDefaultSubtitle = true,
    this.keepSeparateSubtitles = false,
    this.keepSeparateAudio = false,
    this.fastStartMp4 = true,
    this.fallbackOnError = true,
    this.embedMetadata = true,
    this.embedCoverArt = false,
    this.customArgs = '',
  });

  factory RemuxOptions.fromStorage() {
    final container = DownloadKeys.outputContainer.get<String>('mkv');
    return RemuxOptions(
      enabled: DownloadKeys.enableFfmpegRemux.get<bool>(true),
      outputContainer: _normalizeContainer(container),
      remuxDirectFiles: DownloadKeys.remuxDirectFiles.get<bool>(true),
      embedSubtitles: DownloadKeys.embedSubtitles.get<bool>(true),
      embedAudio: DownloadKeys.embedAudio.get<bool>(true),
      setDefaultSubtitle: DownloadKeys.setDefaultSubtitle.get<bool>(true),
      keepSeparateSubtitles: DownloadKeys.keepSeparateSubtitles.get<bool>(false),
      keepSeparateAudio: DownloadKeys.keepSeparateAudio.get<bool>(false),
      fastStartMp4: DownloadKeys.fastStartMp4.get<bool>(true),
      fallbackOnError: DownloadKeys.fallbackOnRemuxError.get<bool>(true),
      embedMetadata: DownloadKeys.embedMetadata.get<bool>(true),
      embedCoverArt: DownloadKeys.embedCoverArt.get<bool>(false),
      customArgs: DownloadKeys.customFfmpegArgs.get<String>(''),
    );
  }

  static String _normalizeContainer(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'mp4':
        return 'mp4';
      case 'mov':
        return 'mov';
      case 'm4v':
        return 'm4v';
      case 'ts':
        return 'ts';
      case 'original':
        return 'original';
      default:
        return 'mkv';
    }
  }
}

class RemuxRequest {
  final String taskId;
  final String inputPath;
  final bool isDirect;
  final RemuxOptions options;
  final List<RemuxTrackInput> subtitleTracks;
  final List<RemuxTrackInput> audioTracks;
  final RemuxMetadata? metadata;
  final String? coverArtPath;
  final void Function(double progress)? onProgress;

  const RemuxRequest({
    required this.taskId,
    required this.inputPath,
    required this.isDirect,
    required this.options,
    this.subtitleTracks = const [],
    this.audioTracks = const [],
    this.metadata,
    this.coverArtPath,
    this.onProgress,
  });
}

class RemuxResult {
  final bool success;
  final bool cancelled;
  final String outputPath;
  final bool embeddedSubtitles;
  final bool embeddedAudio;
  final String? errorMessage;

  const RemuxResult({
    required this.success,
    required this.outputPath,
    this.cancelled = false,
    this.embeddedSubtitles = false,
    this.embeddedAudio = false,
    this.errorMessage,
  });
}

class MediaRemuxService {
  MediaRemuxService._();

  static final MediaRemuxService instance = MediaRemuxService._();

  static const Set<String> textSubtitleExtensions = {
    '.srt',
    '.vtt',
    '.ass',
    '.ssa',
  };

  static const Set<String> _blockedCustomFlagsWithValue = {
    '-i',
    '-f',
    '-map',
    '-map_metadata',
    '-map_chapters',
    '-loglevel',
  };

  static const Set<String> _blockedCustomStandaloneFlags = {
    '-y',
    '-n',
  };

  final Map<String, int> _activeSessionIds = {};
  final Set<String> _cancelledTaskIds = {};

  static bool get isSupported => FfmpegAddon.isSupported;

  static FfmpegAddon get addon {
    final manager = Get.isRegistered<AddonManager>()
        ? Get.find<AddonManager>()
        : Get.put(AddonManager());
    return manager.get<FfmpegAddon>();
  }

  static Future<bool> isAddonInstalled() async {
    if (!isSupported) return false;
    try {
      return await addon.isInstalled();
    } catch (_) {
      return false;
    }
  }

  static String resolveTargetExtension(
    String inputPath,
    String outputContainer,
  ) {
    final sourceExt = p.extension(inputPath).toLowerCase();
    switch (RemuxOptions._normalizeContainer(outputContainer)) {
      case 'mkv':
        return '.mkv';
      case 'mp4':
        return '.mp4';
      case 'mov':
        return '.mov';
      case 'm4v':
        return '.m4v';
      case 'ts':
        return '.ts';
      default:
        return sourceExt.isNotEmpty ? sourceExt : '.mkv';
    }
  }

  static String resolveOutputPath(String inputPath, String outputContainer) {
    final targetExt = resolveTargetExtension(inputPath, outputContainer);
    final sourceExt = p.extension(inputPath).toLowerCase();
    if (sourceExt == targetExt) {
      return inputPath;
    }
    return p.setExtension(inputPath, targetExt);
  }

  static bool isMp4Family(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.mp4' || lower == '.mov' || lower == '.m4v';
  }

  static bool containerSupportsTextSubtitles(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.mkv' || isMp4Family(lower);
  }

  static bool containerSupportsExtraAudio(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.mkv' || isMp4Family(lower);
  }

  static bool containerSupportsCoverArt(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.mkv' || isMp4Family(lower);
  }

  static bool containerSupportsMetadata(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.mkv' || isMp4Family(lower);
  }

  static bool isSupportedCoverExtension(String ext) {
    final lower = ext.toLowerCase();
    return lower == '.jpg' || lower == '.jpeg' || lower == '.png';
  }

  static bool shouldRemux({
    required String inputPath,
    required bool isDirect,
    required RemuxOptions options,
    required List<RemuxTrackInput> subtitleTracks,
    required List<RemuxTrackInput> audioTracks,
    bool hasMetadata = false,
    bool hasCoverArt = false,
    bool ignorePlatformSupport = false,
  }) {
    if (!ignorePlatformSupport && !isSupported) return false;
    if (!options.enabled) return false;
    if (isDirect && !options.remuxDirectFiles) return false;

    final sourceExt = p.extension(inputPath).toLowerCase();
    final targetExt = resolveTargetExtension(inputPath, options.outputContainer);

    if (sourceExt != targetExt) return true;

    final hasUsableSubs = options.embedSubtitles &&
        subtitleTracks.isNotEmpty &&
        containerSupportsTextSubtitles(targetExt);
    if (hasUsableSubs) return true;

    final hasUsableAudios = options.embedAudio &&
        audioTracks.isNotEmpty &&
        containerSupportsExtraAudio(targetExt);
    if (hasUsableAudios) return true;

    if (options.embedMetadata &&
        hasMetadata &&
        containerSupportsMetadata(targetExt)) {
      return true;
    }

    if (options.embedCoverArt &&
        hasCoverArt &&
        containerSupportsCoverArt(targetExt)) {
      return true;
    }

    if (sanitizeCustomArgs(options.customArgs).isNotEmpty) return true;

    return false;
  }

  static bool isHlsPlaylistFile(File file) {
    try {
      final raf = file.openSync();
      try {
        final header = raf.readSync(64);
        final text = String.fromCharCodes(header)
            .replaceFirst('\uFEFF', '')
            .trimLeft();
        return text.startsWith('#EXTM3U');
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  static List<RemuxTrackInput> tracksToInputs(
    List<hive.Track>? tracks, {
    required String fallbackLabel,
    bool onlyTextSubtitles = false,
  }) {
    if (tracks == null || tracks.isEmpty) return const [];
    final out = <RemuxTrackInput>[];
    for (final track in tracks) {
      final filePath = track.file?.trim() ?? '';
      if (filePath.isEmpty) continue;
      if (filePath.startsWith('http://') || filePath.startsWith('https://')) {
        continue;
      }
      final file = File(filePath);
      if (!file.existsSync()) continue;
      if (onlyTextSubtitles) {
        final ext = p.extension(filePath).toLowerCase();
        if (!textSubtitleExtensions.contains(ext)) continue;
      } else if (isHlsPlaylistFile(file)) {
        Logger.w('Skipping HLS playlist saved as audio track: $filePath');
        continue;
      }
      final rawLabel = (track.label ?? '').trim();
      final title = rawLabel.isNotEmpty
          ? rawLabel
          : p.basenameWithoutExtension(filePath).trim();
      out.add(RemuxTrackInput(
        filePath: filePath,
        title: title.isNotEmpty ? title : fallbackLabel,
        language: inferLanguageCode(title),
      ));
    }
    return out;
  }

  static String? inferLanguageCode(String rawLabel) {
    final lower = rawLabel.toLowerCase();
    final tokens = lower
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.isNotEmpty)
        .toSet();

    const Map<String, List<String>> aliases = {
      'eng': ['english', 'eng', 'en'],
      'jpn': ['japanese', 'jpn', 'ja', 'jap'],
      'spa': ['spanish', 'espanol', 'spa', 'es', 'latam', 'castilian'],
      'fra': ['french', 'francais', 'fra', 'fre', 'fr'],
      'deu': ['german', 'deutsch', 'deu', 'ger', 'de'],
      'ita': ['italian', 'italiano', 'ita', 'it'],
      'por': ['portuguese', 'portugues', 'por', 'pt', 'br'],
      'rus': ['russian', 'rus', 'ru'],
      'ara': ['arabic', 'ara', 'ar'],
      'hin': ['hindi', 'hin', 'hi'],
      'kor': ['korean', 'kor', 'ko'],
      'zho': ['chinese', 'mandarin', 'cantonese', 'zho', 'chi', 'zh'],
      'ind': ['indonesian', 'indo', 'ind', 'id'],
      'tha': ['thai', 'tha', 'th'],
      'vie': ['vietnamese', 'vie', 'vi'],
      'tur': ['turkish', 'tur', 'tr'],
      'pol': ['polish', 'pol', 'pl'],
      'nld': ['dutch', 'nld', 'dut', 'nl'],
      'swe': ['swedish', 'swe', 'sv'],
      'fil': ['filipino', 'tagalog', 'fil', 'tl'],
    };

    for (final entry in aliases.entries) {
      for (final alias in entry.value) {
        if (tokens.contains(alias)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  static List<String> sanitizeCustomArgs(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];

    final tokens = <String>[];
    final buf = StringBuffer();
    String? quote;
    var escaping = false;

    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (escaping) {
        buf.write(ch);
        escaping = false;
        continue;
      }
      if (ch == '\\' && quote != "'") {
        escaping = true;
        continue;
      }
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          buf.write(ch);
        }
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        continue;
      }
      if (RegExp(r'\s').hasMatch(ch)) {
        if (buf.isNotEmpty) {
          tokens.add(buf.toString());
          buf.clear();
        }
        continue;
      }
      buf.write(ch);
    }
    if (buf.isNotEmpty) {
      tokens.add(buf.toString());
    }

    final filtered = <String>[];
    var skipNext = false;
    for (final token in tokens) {
      if (skipNext) {
        skipNext = false;
        continue;
      }
      final lower = token.toLowerCase();
      if (_blockedCustomStandaloneFlags.contains(lower)) {
        continue;
      }
      if (_blockedCustomFlagsWithValue.contains(lower)) {
        skipNext = true;
        continue;
      }
      filtered.add(token);
    }
    return filtered;
  }

  static ({
    List<String> args,
    String outputPath,
    String tempOutputPath,
    bool willEmbedSubs,
    bool willEmbedAudio,
    bool willEmbedCover,
  }) buildArguments(
    RemuxRequest request, {
    int existingVideoStreams = 1,
    int existingAudioStreams = 0,
    int existingSubtitleStreams = 0,
    int existingAttachmentStreams = 0,
    bool? inputHasAacAudio,
    List<String> existingSubtitleCodecs = const [],
  }) {
    final inputPath = request.inputPath;
    final sourceExt = p.extension(inputPath).toLowerCase();
    final targetExt =
        resolveTargetExtension(inputPath, request.options.outputContainer);
    final outputPath =
        resolveOutputPath(inputPath, request.options.outputContainer);
    final tempOutputPath = '$outputPath.remux.tmp';
    final mp4Family = isMp4Family(targetExt);

    final embedAudio = request.options.embedAudio &&
        request.audioTracks.isNotEmpty &&
        containerSupportsExtraAudio(targetExt);
    final audioTracks =
        embedAudio ? request.audioTracks : const <RemuxTrackInput>[];

    final embedSubs = request.options.embedSubtitles &&
        request.subtitleTracks.isNotEmpty &&
        containerSupportsTextSubtitles(targetExt);
    final subTracks =
        embedSubs ? request.subtitleTracks : const <RemuxTrackInput>[];

    final rawCover = request.coverArtPath?.trim() ?? '';
    final coverExt = rawCover.isNotEmpty ? p.extension(rawCover).toLowerCase() : '';
    final willEmbedCover = request.options.embedCoverArt &&
        rawCover.isNotEmpty &&
        containerSupportsCoverArt(targetExt) &&
        isSupportedCoverExtension(coverExt);

    final args = <String>['-hide_banner', '-y', '-i', inputPath];

    for (final a in audioTracks) {
      args.addAll(['-i', a.filePath]);
    }
    for (final s in subTracks) {
      args.addAll(['-i', s.filePath]);
    }

    int? mp4CoverInputIndex;
    if (willEmbedCover && mp4Family) {
      mp4CoverInputIndex = 1 + audioTracks.length + subTracks.length;
      args.addAll(['-i', rawCover]);
    }

    args.addAll(['-map', '0:v']);
    if (mp4CoverInputIndex != null) {
      args.addAll(['-map', '$mp4CoverInputIndex:v']);
    }
    args.addAll(['-map', '0:a?']);
    for (var i = 0; i < audioTracks.length; i++) {
      args.addAll(['-map', '${1 + i}:a?']);
    }

    if (targetExt != '.ts') {
      args.addAll(['-map', '0:s?']);
      for (var i = 0; i < subTracks.length; i++) {
        final inputIdx = 1 + audioTracks.length + i;
        args.addAll(['-map', '$inputIdx:s?']);
      }
    }

    if (targetExt == '.mkv') {
      args.addAll(['-map', '0:t?']);
    }

    args.addAll(['-c:v', 'copy', '-c:a', 'copy']);

    if (mp4Family) {
      if (sourceExt == '.ts' && (inputHasAacAudio ?? true)) {
        args.addAll(['-bsf:a', 'aac_adtstoasc']);
      }
      if (embedSubs || existingSubtitleStreams > 0) {
        args.addAll(['-c:s', 'mov_text']);
      }
      if (mp4CoverInputIndex != null) {
        final coverOutVideoIdx =
            existingVideoStreams > 0 ? existingVideoStreams : 1;
        args.addAll(['-disposition:v:$coverOutVideoIdx', 'attached_pic']);
      }
      if (request.options.fastStartMp4) {
        args.addAll(['-movflags', '+faststart']);
      }
    } else if (targetExt == '.mkv') {
      args.addAll(['-c:s', 'copy']);
      for (var i = 0; i < existingSubtitleCodecs.length; i++) {
        final codec = existingSubtitleCodecs[i].toLowerCase();
        if (codec == 'mov_text' || codec == 'webvtt') {
          args.addAll(['-c:s:$i', 'srt']);
        }
      }
      if (willEmbedCover) {
        final mime = coverExt == '.png' ? 'image/png' : 'image/jpeg';
        final attachName = coverExt == '.png' ? 'cover.png' : 'cover.jpg';
        args.addAll([
          '-attach',
          rawCover,
          '-metadata:s:t:$existingAttachmentStreams',
          'mimetype=$mime',
          '-metadata:s:t:$existingAttachmentStreams',
          'filename=$attachName',
        ]);
      }
    }

    for (var i = 0; i < audioTracks.length; i++) {
      final t = audioTracks[i];
      final outIdx = existingAudioStreams + i;
      if (t.title.trim().isNotEmpty) {
        args.addAll(['-metadata:s:a:$outIdx', 'title=${t.title.trim()}']);
      }
      final lang = t.language?.trim();
      if (lang != null && lang.isNotEmpty) {
        args.addAll(['-metadata:s:a:$outIdx', 'language=$lang']);
      }
    }

    for (var i = 0; i < subTracks.length; i++) {
      final t = subTracks[i];
      final outIdx = existingSubtitleStreams + i;
      if (targetExt == '.mkv' && t.filePath.toLowerCase().endsWith('.vtt')) {
        args.addAll(['-c:s:$outIdx', 'srt']);
      }
      if (t.title.trim().isNotEmpty) {
        args.addAll(['-metadata:s:s:$outIdx', 'title=${t.title.trim()}']);
      }
      final lang = t.language?.trim();
      if (lang != null && lang.isNotEmpty) {
        args.addAll(['-metadata:s:s:$outIdx', 'language=$lang']);
      }
    }

    if (subTracks.isNotEmpty && request.options.setDefaultSubtitle) {
      args.addAll(['-disposition:s:$existingSubtitleStreams', 'default']);
    }

    final meta = request.metadata;
    if (request.options.embedMetadata &&
        meta != null &&
        meta.hasAny &&
        containerSupportsMetadata(targetExt)) {
      void addMeta(String key, String? value) {
        final trimmed = value?.trim() ?? '';
        if (trimmed.isNotEmpty) {
          args.addAll(['-metadata', '$key=$trimmed']);
        }
      }

      addMeta('title', meta.episodeTitle);
      addMeta('show', meta.showTitle);
      addMeta('episode_id', meta.episodeNumber);
      addMeta('season_number', meta.seasonNumber);
      addMeta('episode_sort', meta.episodeNumber);
      addMeta('comment', meta.comment);
    }

    final customTokens = sanitizeCustomArgs(request.options.customArgs);
    if (customTokens.isNotEmpty) {
      args.addAll(customTokens);
    }

    switch (targetExt) {
      case '.mkv':
        args.addAll(['-f', 'matroska']);
        break;
      case '.mp4':
        args.addAll(['-f', 'mp4']);
        break;
      case '.mov':
        args.addAll(['-f', 'mov']);
        break;
      case '.m4v':
        args.addAll(['-f', 'ipod']);
        break;
      case '.ts':
        args.addAll(['-f', 'mpegts']);
        break;
    }

    args.add(tempOutputPath);

    return (
      args: args,
      outputPath: outputPath,
      tempOutputPath: tempOutputPath,
      willEmbedSubs: subTracks.isNotEmpty,
      willEmbedAudio: audioTracks.isNotEmpty,
      willEmbedCover: willEmbedCover,
    );
  }

  static Future<String?> downloadCoverArtToTemp({
    required String? imageUrl,
    required String targetDir,
    required String taskId,
  }) async {
    final raw = imageUrl?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      final f = File(raw);
      if (f.existsSync() && isSupportedCoverExtension(p.extension(raw))) {
        return raw;
      }
      return null;
    }

    final lower = raw.toLowerCase().split('?').first;
    final ext = lower.endsWith('.png') ? '.png' : '.jpg';
    try {
      final res = await http
          .get(Uri.parse(raw))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final outPath = p.join(targetDir, '.cover_$taskId$ext');
      final file = File(outPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(res.bodyBytes, flush: true);
      return outPath;
    } catch (e) {
      Logger.w('Cover art download skipped: $e');
      return null;
    }
  }

  Future<({
    double? durationSeconds,
    int videoStreams,
    int audioStreams,
    int subtitleStreams,
    int attachmentStreams,
    bool? hasAacAudio,
    List<String> subtitleCodecs,
  })> probeMediaInfo(String inputPath) async {
    if (!isSupported) {
      return (
        durationSeconds: null,
        videoStreams: 1,
        audioStreams: 0,
        subtitleStreams: 0,
        attachmentStreams: 0,
        hasAacAudio: null,
        subtitleCodecs: const <String>[],
      );
    }
    try {
      if (!await addon.isInstalled()) {
        return (
          durationSeconds: null,
          videoStreams: 1,
          audioStreams: 0,
          subtitleStreams: 0,
          attachmentStreams: 0,
          hasAacAudio: null,
          subtitleCodecs: const <String>[],
        );
      }
      final info = await addon.getMediaInformation(inputPath, timeoutMs: 15000);
      final format = info?['format'];
      final durationStr =
          format is Map ? format['duration']?.toString() : null;
      final parsed = double.tryParse(durationStr ?? '');
      var videoStreams = 0;
      var audioStreams = 0;
      var subtitleStreams = 0;
      var attachmentStreams = 0;
      bool? hasAac;
      final subtitleCodecs = <String>[];
      final streams = info?['streams'];
      if (streams is List) {
        for (final stream in streams) {
          if (stream is! Map) continue;
          final type = (stream['codec_type']?.toString() ?? '').toLowerCase();
          final codec = (stream['codec_name']?.toString() ?? '').toLowerCase();
          if (type == 'video') {
            videoStreams++;
          } else if (type == 'audio') {
            audioStreams++;
            hasAac = (hasAac ?? false) || codec.contains('aac');
          } else if (type == 'subtitle') {
            subtitleStreams++;
            subtitleCodecs.add(codec);
          } else if (type == 'attachment') {
            attachmentStreams++;
          }
        }
      }
      return (
        durationSeconds: (parsed != null && parsed > 0) ? parsed : null,
        videoStreams: videoStreams > 0 ? videoStreams : 1,
        audioStreams: audioStreams,
        subtitleStreams: subtitleStreams,
        attachmentStreams: attachmentStreams,
        hasAacAudio: audioStreams > 0 ? hasAac : null,
        subtitleCodecs: subtitleCodecs,
      );
    } catch (e) {
      Logger.w('FFprobe media info probe skipped: $e');
      return (
        durationSeconds: null,
        videoStreams: 1,
        audioStreams: 0,
        subtitleStreams: 0,
        attachmentStreams: 0,
        hasAacAudio: null,
        subtitleCodecs: const <String>[],
      );
    }
  }

  Future<double?> probeDurationSeconds(String inputPath) async {
    final info = await probeMediaInfo(inputPath);
    return info.durationSeconds;
  }

  Future<void> cancel(String taskId) async {
    _cancelledTaskIds.add(taskId);
    final sessionId = _activeSessionIds.remove(taskId);
    if (sessionId != null) {
      try {
        await addon.cancel(sessionId);
      } catch (e) {
        Logger.w('Failed to cancel FFmpeg session $sessionId: $e');
      }
    }
  }

  Future<void> _queue = Future.value();

  Future<RemuxResult> remux(RemuxRequest request) {
    _cancelledTaskIds.remove(request.taskId);
    final result = _queue.then((_) => _remux(request));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<RemuxResult> _remux(RemuxRequest request) async {
    if (_cancelledTaskIds.remove(request.taskId)) {
      return RemuxResult(
        success: false,
        cancelled: true,
        outputPath: request.inputPath,
      );
    }
    final l10n = Get.context?.l10n;
    if (!isSupported) {
      return RemuxResult(
        success: false,
        outputPath: request.inputPath,
        errorMessage: l10n?.ffmpegUnsupportedArchError ??
            'FFmpeg is not supported on this architecture.',
      );
    }

    if (!await isAddonInstalled()) {
      return RemuxResult(
        success: false,
        outputPath: request.inputPath,
        errorMessage: l10n?.ffmpegAddonNotInstalledError ??
            'FFmpeg add-on is not installed.',
      );
    }

    final inputFile = File(request.inputPath);
    if (!await inputFile.exists() || await inputFile.length() == 0) {
      return RemuxResult(
        success: false,
        outputPath: request.inputPath,
        errorMessage: l10n?.ffmpegInputMissingError ??
            'Input video file is missing or empty.',
      );
    }

    final mediaInfo = await probeMediaInfo(request.inputPath);
    if (_cancelledTaskIds.remove(request.taskId)) {
      return RemuxResult(
        success: false,
        cancelled: true,
        outputPath: request.inputPath,
      );
    }

    final durationSeconds = mediaInfo.durationSeconds;
    final plan = buildArguments(
      request,
      existingVideoStreams: mediaInfo.videoStreams,
      existingAudioStreams: mediaInfo.audioStreams,
      existingSubtitleStreams: mediaInfo.subtitleStreams,
      existingAttachmentStreams: mediaInfo.attachmentStreams,
      inputHasAacAudio: mediaInfo.hasAacAudio,
      existingSubtitleCodecs: mediaInfo.subtitleCodecs,
    );
    final tempFile = File(plan.tempOutputPath);
    if (await tempFile.exists()) {
      try {
        await tempFile.delete();
      } catch (_) {}
    }

    final recentLogs = <String>[];

    try {
      final result = await addon.execute(
        plan.args,
        onSessionStarted: (sessionId) {
          _activeSessionIds[request.taskId] = sessionId;
          if (_cancelledTaskIds.contains(request.taskId)) {
            unawaited(addon.cancel(sessionId));
          }
        },
        onLog: (message) {
          final msg = message.trim();
          if (msg.isNotEmpty) {
            recentLogs.add(msg);
            if (recentLogs.length > 25) recentLogs.removeAt(0);
          }
        },
        onStatistics: (stats) {
          if (request.onProgress == null ||
              durationSeconds == null ||
              durationSeconds <= 0) {
            return;
          }
          final timeSec = stats.timeMs / 1000.0;
          if (timeSec > 0) {
            request.onProgress!((timeSec / durationSeconds).clamp(0.0, 0.99));
          }
        },
      );

      _activeSessionIds.remove(request.taskId);
      final wasCancelled =
          result.isCancelled || _cancelledTaskIds.remove(request.taskId);

      if (wasCancelled) {
        await _safeDelete(tempFile);
        return RemuxResult(
          success: false,
          cancelled: true,
          outputPath: request.inputPath,
        );
      }

      if (!result.isSuccess ||
          !await tempFile.exists() ||
          await tempFile.length() == 0) {
        final errLine = _extractConciseError(result.output, recentLogs);
        Logger.w(
          'FFmpeg remux failed (code ${result.returnCode.value}) for ${p.basename(plan.outputPath)}: $errLine',
        );
        Logger.w('FFmpeg args: ${plan.args.join(' ')}');
        Logger.w('FFmpeg output: ${result.output}');
        await _safeDelete(tempFile);
        return RemuxResult(
          success: false,
          outputPath: request.inputPath,
          errorMessage: errLine.isNotEmpty
              ? errLine
              : (l10n?.ffmpegExitedWithCode(result.returnCode.value) ??
                  'FFmpeg exited with code ${result.returnCode.value}'),
        );
      }

      try {
        final outFile = File(plan.outputPath);
        final samePath =
            p.normalize(plan.outputPath) == p.normalize(request.inputPath);
        if (await outFile.exists()) {
          await outFile.delete();
        }
        await tempFile.rename(outFile.path);
        if (!samePath && await inputFile.exists()) {
          await _safeDelete(inputFile);
        }
        request.onProgress?.call(1.0);
        return RemuxResult(
          success: true,
          outputPath: outFile.path,
          embeddedSubtitles: plan.willEmbedSubs,
          embeddedAudio: plan.willEmbedAudio,
        );
      } catch (e) {
        Logger.w('Failed to finalize remuxed file: $e');
        await _safeDelete(tempFile);
        return RemuxResult(
          success: false,
          outputPath: request.inputPath,
          errorMessage: e.toString(),
        );
      }
    } catch (e) {
      _activeSessionIds.remove(request.taskId);
      await _safeDelete(tempFile);
      Logger.w('FFmpeg execute exception: $e');
      return RemuxResult(
        success: false,
        outputPath: request.inputPath,
        errorMessage: e.toString(),
      );
    }
  }

  static Future<void> cleanupEmbeddedTracks(
    List<RemuxTrackInput> tracks,
  ) async {
    final parentDirs = <String>{};
    for (final track in tracks) {
      final file = File(track.filePath);
      if (await file.exists()) {
        try {
          parentDirs.add(file.parent.path);
          await file.delete();
        } catch (_) {}
      }
    }

    for (final dirPath in parentDirs) {
      try {
        final dir = Directory(dirPath);
        if (!await dir.exists()) continue;
        final base = p.basename(dirPath);
        if (!base.endsWith('_subs') && !base.endsWith('_audio')) continue;
        final remaining = await dir.list(followLinks: false).toList();
        if (remaining.isEmpty) {
          await dir.delete();
        }
      } catch (_) {}
    }
  }

  static String _extractConciseError(String fullLogs, List<String> recent) {
    final lines = (fullLogs.isNotEmpty ? fullLogs.split('\n') : recent)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '';
    for (final line in lines.reversed) {
      final lower = line.toLowerCase();
      if (lower.contains('error') ||
          lower.contains('invalid') ||
          lower.contains('failed') ||
          lower.contains('no such file') ||
          lower.contains('not supported') ||
          lower.contains('could not')) {
        return line;
      }
    }
    return lines.last;
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
