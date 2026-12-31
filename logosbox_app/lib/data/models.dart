import 'package:flutter/foundation.dart';

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

@immutable
class VideoItem {
  const VideoItem({
    required this.title,
    required this.date,
    required this.url,
    this.thumbnail = '',
    this.seq = '',
    this.category = '',
    this.detailUrl = '',
    this.source = 'logos',
  });

  final String title;
  final String date;
  final String url;
  final String thumbnail;
  final String seq;
  final String category;
  final String detailUrl;
  final String source;

  /// Matches Android SermonPlaybackResume.key & iOS ChurchFeed.resumeKey format.
  String get resumeKey {
    if (seq.isNotEmpty) return 'id:logos:$seq';
    if (detailUrl.isNotEmpty) return 'url:$detailUrl|$date';
    return 'url:$url|$date';
  }

  VideoItem copyWith({
    String? title,
    String? date,
    String? url,
    String? thumbnail,
    String? seq,
    String? category,
    String? detailUrl,
    String? source,
  }) {
    return VideoItem(
      title: title ?? this.title,
      date: date ?? this.date,
      url: url ?? this.url,
      thumbnail: thumbnail ?? this.thumbnail,
      seq: seq ?? this.seq,
      category: category ?? this.category,
      detailUrl: detailUrl ?? this.detailUrl,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'date': date,
        'url': url,
        'thumbnail': thumbnail,
        'seq': seq,
        'category': category,
        'detailUrl': detailUrl,
        'source': source,
      };

  factory VideoItem.fromJson(Map<String, dynamic> json) {
    return VideoItem(
      title: (json['title'] as String?) ?? '',
      date: (json['date'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      seq: (json['seq'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      detailUrl: (json['detailUrl'] as String?) ?? '',
      source: (json['source'] as String?) ?? 'logos',
    );
  }
}

@immutable
class HomeSection {
  const HomeSection({
    required this.key,
    required this.title,
    required this.videos,
  });

  final String key;
  final String title;
  final List<VideoItem> videos;
}

@immutable
class HomeFeedData {
  const HomeFeedData({
    required this.sections,
    this.bannerImageUrl = '',
    this.bannerStreamUrl = '',
    this.bannerTitle = '',
  });

  final List<HomeSection> sections;
  final String bannerImageUrl;
  final String bannerStreamUrl;
  final String bannerTitle;
}

@immutable
class LiveStatus {
  const LiveStatus({
    required this.open,
    required this.url,
    required this.message,
    this.fromFallback = false,
  });

  final bool open;
  final String url;
  final String message;
  final bool fromFallback;
}

@immutable
class GuideEntry {
  const GuideEntry({
    required this.id,
    required this.title,
    required this.date,
    required this.url,
    this.excerpt = '',
  });

  final String id;
  final String title;
  final String date;
  final String url;
  final String excerpt;

  GuideEntry copyWith({String? excerpt}) {
    return GuideEntry(
      id: id,
      title: title,
      date: date,
      url: url,
      excerpt: excerpt ?? this.excerpt,
    );
  }
}

@immutable
class GuidePage {
  const GuidePage({
    required this.entries,
    required this.hasMore,
  });

  final List<GuideEntry> entries;
  final bool hasMore;
}

@immutable
class ArticlePiece {
  const ArticlePiece({
    this.text = '',
    this.imageUrl = '',
  });

  final String text;
  final String imageUrl;

  bool get isImage => imageUrl.isNotEmpty;
}

enum NewspaperSection {
  events('교회 행사', '344r354'),
  testimonies('간증', '348r371'),
  sermons('설교', '346r362');

  const NewspaperSection(this.label, this.code);

  final String label;
  final String code;

  String get url => 'https://news.yonsei.or.kr/mc/page/subp.html?cd=$code';
}

enum NewsTopic {
  condolence,
  wedding,
  birth,
  business,
  other,
}

@immutable
class WorshipEvent {
  const WorshipEvent({
    required this.name,
    required this.time,
    required this.place,
  });

  final String name;
  final String time;
  final String place;
}

@immutable
class WorshipGroup {
  const WorshipGroup({
    required this.title,
    required this.events,
  });

  final String title;
  final List<WorshipEvent> events;
}

@immutable
class YbsSection {
  const YbsSection(this.title, this.code);

  final String title;
  final String code;
}

@immutable
class YbsGroup {
  const YbsGroup({
    required this.key,
    required this.title,
    required this.description,
    required this.sections,
  });

  final String key;
  final String title;
  final String description;
  final List<YbsSection> sections;
}

@immutable
class YbsVideo {
  const YbsVideo({
    required this.title,
    required this.pageUrl,
    required this.thumbnail,
    required this.date,
  });

  final String title;
  final String pageUrl;
  final String thumbnail;
  final String date;
}

@immutable
class ResumeRecord {
  const ResumeRecord({
    required this.key,
    required this.title,
    required this.url,
    required this.date,
    required this.thumbnail,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMs,
    this.audioOnly = false,
  });

  final String key;
  final String title;
  final String url;
  final String date;
  final String thumbnail;
  final int positionMs;
  final int durationMs;
  final int updatedAtMs;
  final bool audioOnly;

  double get progress {
    if (durationMs <= 0) return 0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'url': url,
        'date': date,
        'thumbnail': thumbnail,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAtMs': updatedAtMs,
        'audioOnly': audioOnly,
      };

  factory ResumeRecord.fromJson(Map<String, dynamic> json) {
    return ResumeRecord(
      key: (json['key'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      date: (json['date'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      audioOnly: (json['audioOnly'] as bool?) ?? false,
    );
  }

  VideoItem toVideoItem() => VideoItem(
        title: title,
        date: date,
        url: url,
        thumbnail: thumbnail,
      );
}

enum AppThemePreference {
  system('system', '시스템'),
  light('light', '라이트'),
  dark('dark', '다크');

  const AppThemePreference(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static AppThemePreference fromStorage(String? value) {
    for (final mode in values) {
      if (mode.storageValue == value) return mode;
    }
    return AppThemePreference.system;
  }
}

enum HomeCardId {
  live('live', '실시간 방송 · 빠른 실행'),
  search('search', '영상 검색'),
  guide('guide', '주보 · 예배안내'),
  news('news', '교우소식'),
  newspaper('newspaper', '연세뉴스'),
  topics('topics', '주제별 말씀'),
  feed('feed', '최신 영상');

  const HomeCardId(this.id, this.label);

  final String id;
  final String label;

  static HomeCardId? fromId(String id) {
    for (final item in values) {
      if (item.id == id) return item;
    }
    return null;
  }
}

@immutable
class HomeCardSetting {
  const HomeCardSetting({
    required this.id,
    required this.visible,
  });

  final HomeCardId id;
  final bool visible;

  HomeCardSetting copyWith({bool? visible}) {
    return HomeCardSetting(id: id, visible: visible ?? this.visible);
  }
}

enum LiveAudioSource { church, cts }

@immutable
class NativeCapabilities {
  const NativeCapabilities({
    required this.platform,
    required this.supportsPip,
    required this.supportsBackgroundRecording,
    required this.supportsWearSync,
    required this.engineStage,
    this.sdkInt = 0,
  });

  final String platform;
  final bool supportsPip;
  final bool supportsBackgroundRecording;
  final bool supportsWearSync;
  final String engineStage;
  final int sdkInt;

  static const fallback = NativeCapabilities(
    platform: 'cross-platform',
    supportsPip: false,
    supportsBackgroundRecording: false,
    supportsWearSync: false,
    engineStage: 'phase1',
  );
}

@immutable
class PlaybackSettings {
  const PlaybackSettings({
    this.backgroundAudio = true,
    this.pipButton = true,
    this.liveWait = true,
    this.liveIntervalSec = 20,
    this.liveAutoRecord = 'off',
    this.orientation = 'auto',
    this.pipHome = true,
    this.wifiOnly = false,
    this.downloadWifiOnly = false,
    this.videoRecord = true,
    this.audioRecord = true,
    this.scheduleEnabled = true,
    this.notificationDetail = true,
    this.usageStatsSend = true,
    this.showControls = true,
    this.videoFormat = 'mp4',
    this.backgroundRecord = true,
    this.hasAnyPref = false,
  });

  final bool backgroundAudio;
  final bool pipButton;
  final bool liveWait;
  final int liveIntervalSec;
  final String liveAutoRecord;
  final String orientation;
  final bool pipHome;
  final bool wifiOnly;
  final bool downloadWifiOnly;
  final bool videoRecord;
  final bool audioRecord;
  final bool scheduleEnabled;
  final bool notificationDetail;
  final bool usageStatsSend;
  final bool showControls;
  final String videoFormat;
  final bool backgroundRecord;
  final bool hasAnyPref;

  PlaybackSettings copyWith({
    bool? backgroundAudio,
    bool? pipButton,
    bool? liveWait,
    int? liveIntervalSec,
    String? liveAutoRecord,
    String? orientation,
    bool? pipHome,
    bool? wifiOnly,
    bool? downloadWifiOnly,
    bool? videoRecord,
    bool? audioRecord,
    bool? scheduleEnabled,
    bool? notificationDetail,
    bool? usageStatsSend,
    bool? showControls,
    String? videoFormat,
    bool? backgroundRecord,
    bool? hasAnyPref,
  }) =>
      PlaybackSettings(
        backgroundAudio: backgroundAudio ?? this.backgroundAudio,
        pipButton: pipButton ?? this.pipButton,
        liveWait: liveWait ?? this.liveWait,
        liveIntervalSec: liveIntervalSec ?? this.liveIntervalSec,
        liveAutoRecord: liveAutoRecord ?? this.liveAutoRecord,
        orientation: orientation ?? this.orientation,
        pipHome: pipHome ?? this.pipHome,
        wifiOnly: wifiOnly ?? this.wifiOnly,
        downloadWifiOnly: downloadWifiOnly ?? this.downloadWifiOnly,
        videoRecord: videoRecord ?? this.videoRecord,
        audioRecord: audioRecord ?? this.audioRecord,
        scheduleEnabled: scheduleEnabled ?? this.scheduleEnabled,
        notificationDetail: notificationDetail ?? this.notificationDetail,
        usageStatsSend: usageStatsSend ?? this.usageStatsSend,
        showControls: showControls ?? this.showControls,
        videoFormat: videoFormat ?? this.videoFormat,
        backgroundRecord: backgroundRecord ?? this.backgroundRecord,
        hasAnyPref: hasAnyPref ?? this.hasAnyPref,
      );
}

@immutable
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.videos,
    required this.createdAtMs,
  });

  final String id;
  final String name;
  final List<VideoItem> videos;
  final int createdAtMs;

  bool containsVideo(VideoItem video) {
    return videos.any(
      (v) =>
          v.resumeKey == video.resumeKey ||
          (v.url.isNotEmpty && v.url == video.url),
    );
  }

  UserPlaylist copyWith({
    String? name,
    List<VideoItem>? videos,
  }) {
    return UserPlaylist(
      id: id,
      name: name ?? this.name,
      videos: videos ?? this.videos,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAtMs': createdAtMs,
        'videos': videos.map((v) => v.toJson()).toList(growable: false),
      };

  factory UserPlaylist.fromJson(Map<String, dynamic> json) {
    final rawVideos = json['videos'];
    final parsed = <VideoItem>[];
    if (rawVideos is List) {
      for (final item in rawVideos) {
        if (item is Map<String, dynamic>) {
          final v = VideoItem.fromJson(item);
          if (v.url.isNotEmpty && v.title.isNotEmpty) {
            parsed.add(v);
          }
        }
      }
    }
    return UserPlaylist(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      videos: List<VideoItem>.unmodifiable(parsed),
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 5.26.183: a saved sermon moment (설교 구간 북마크·메모).
@immutable
class SermonBookmark {
  const SermonBookmark({
    required this.id,
    required this.video,
    required this.videoKey,
    required this.positionMs,
    required this.createdAtMs,
    this.memo = '',
    this.audioOnly = false,
  });

  final String id;
  final VideoItem video;
  final String videoKey;
  final int positionMs;
  final int createdAtMs;
  final String memo;
  final bool audioOnly;

  int get positionSeconds => positionMs ~/ 1000;

  SermonBookmark copyWith({String? memo}) => SermonBookmark(
        id: id,
        video: video,
        videoKey: videoKey,
        positionMs: positionMs,
        createdAtMs: createdAtMs,
        memo: memo ?? this.memo,
        audioOnly: audioOnly,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'videoKey': videoKey,
        'video': video.toJson(),
        'positionMs': positionMs,
        'positionSeconds': positionSeconds,
        'memo': memo,
        'audioOnly': audioOnly,
        'createdAtMs': createdAtMs,
      };

  static SermonBookmark? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final videoRaw = json['video'];
    final video = videoRaw is Map
        ? VideoItem.fromJson(Map<String, dynamic>.from(videoRaw))
        : VideoItem(
            title: (json['title'] as String?) ?? '',
            date: (json['date'] as String?) ?? '',
            url: (json['url'] as String?) ?? '',
            thumbnail: (json['thumbnail'] as String?) ?? '',
          );
    if (video.url.isEmpty) return null;
    final ms = (json['positionMs'] as num?)?.toInt() ??
        (((json['positionSeconds'] as num?)?.toInt() ?? 0) * 1000);
    final key = (json['videoKey'] as String?) ?? '';
    final created = (json['createdAtMs'] as num?)?.toInt() ?? 0;
    final id = (json['id'] as String?) ?? '';
    return SermonBookmark(
      id: id.isNotEmpty ? id : 'bm_${created}_${ms}_${video.url.hashCode}',
      video: video,
      videoKey: key.isNotEmpty ? key : video.resumeKey,
      positionMs: ms < 0 ? 0 : ms,
      createdAtMs: created,
      memo: (json['memo'] as String?) ?? '',
      audioOnly: json['audioOnly'] == true,
    );
  }
}
