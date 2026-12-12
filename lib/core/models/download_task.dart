import 'track.dart';

enum QualityProfile {
  low('low', 'Hemat Data', 'Opus 64 kbps', 64),
  normal('normal', 'Standar', 'Opus 128 kbps', 128),
  high('high', 'Tinggi', 'Opus 160 kbps', 160),
  ultra('ultra', 'Maksimal', 'AAC 256 kbps', 256),
  mp3('mp3', 'File MP3', 'MP3 192 kbps (.mp3)', 192);

  final String key;
  final String label;
  final String codecDescription;
  final int targetBitrateKbps;

  const QualityProfile(
    this.key,
    this.label,
    this.codecDescription,
    this.targetBitrateKbps,
  );

  bool get isMp3 => this == QualityProfile.mp3;

  static QualityProfile fromKey(String? key) => QualityProfile.values.firstWhere(
        (e) => e.key == key,
        orElse: () => QualityProfile.high,
      );
}

class DownloadTask {
  final String trackId;
  final int priority;
  final QualityProfile qualityProfile;
  final int bytesDownloaded;
  final int totalBytes;
  final int retryCount;
  final String? errorMessage;
  final int addedAt;
  final DownloadState state;
  final Track? track;

  const DownloadTask({
    required this.trackId,
    this.priority = 0,
    this.qualityProfile = QualityProfile.high,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.retryCount = 0,
    this.errorMessage,
    required this.addedAt,
    this.state = DownloadState.queued,
    this.track,
  });

  double get progress {
    if (state == DownloadState.completed) return 1.0;
    if (totalBytes <= 0) return 0.0;
    return (bytesDownloaded / totalBytes).clamp(0.0, 1.0);
  }

  DownloadTask copyWith({
    String? trackId,
    int? priority,
    QualityProfile? qualityProfile,
    int? bytesDownloaded,
    int? totalBytes,
    int? retryCount,
    String? errorMessage,
    int? addedAt,
    DownloadState? state,
    Track? track,
  }) =>
      DownloadTask(
        trackId: trackId ?? this.trackId,
        priority: priority ?? this.priority,
        qualityProfile: qualityProfile ?? this.qualityProfile,
        bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
        totalBytes: totalBytes ?? this.totalBytes,
        retryCount: retryCount ?? this.retryCount,
        errorMessage: errorMessage ?? this.errorMessage,
        addedAt: addedAt ?? this.addedAt,
        state: state ?? this.state,
        track: track ?? this.track,
      );

  Map<String, Object?> toDbRow() => {
        'track_id': trackId,
        'priority': priority,
        'quality_profile': qualityProfile.key,
        'bytes_downloaded': bytesDownloaded,
        'total_bytes': totalBytes,
        'retry_count': retryCount,
        'error_message': errorMessage,
        'added_at': addedAt,
      };

  factory DownloadTask.fromDbRow(Map<String, Object?> row, {Track? track}) =>
      DownloadTask(
        trackId: row['track_id'] as String,
        priority: (row['priority'] as num?)?.toInt() ?? 0,
        qualityProfile: QualityProfile.fromKey(row['quality_profile'] as String?),
        bytesDownloaded: (row['bytes_downloaded'] as num?)?.toInt() ?? 0,
        totalBytes: (row['total_bytes'] as num?)?.toInt() ?? 0,
        retryCount: (row['retry_count'] as num?)?.toInt() ?? 0,
        errorMessage: row['error_message'] as String?,
        addedAt: (row['added_at'] as num?)?.toInt() ?? 0,
        state: track?.downloadState ??
            (row['error_message'] != null
                ? DownloadState.failed
                : DownloadState.queued),
        track: track,
      );
}
