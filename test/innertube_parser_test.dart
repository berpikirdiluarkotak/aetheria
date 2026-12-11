import 'package:aetheria/core/models/ytm_models.dart';
import 'package:aetheria/data/services/innertube_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('InnerTubeClient parses Home Feed moods & shelves', () {
    final sampleHome = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'header': {
                      'chipCloudRenderer': {
                        'chips': [
                          {
                            'chipCloudChipRenderer': {
                              'text': {'runs': [{'text': 'Bersantai'}]},
                              'navigationEndpoint': {
                                'browseEndpoint': {
                                  'browseId': 'FEmusic_home',
                                  'params': 'mood_relax',
                                }
                              }
                            }
                          }
                        ]
                      }
                    },
                    'contents': [
                      {
                        'musicCarouselShelfRenderer': {
                          'header': {
                            'musicCarouselShelfBasicHeaderRenderer': {
                              'title': {'runs': [{'text': 'Andalan kamu'}]}
                            }
                          },
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'playlistItemData': {'videoId': 'abc12345678'},
                                'thumbnail': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {'url': 'https://lh3.googleusercontent.com/x=w120-h120-l90-rj'}
                                      ]
                                    }
                                  }
                                },
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {'runs': [{'text': 'Teh Hijau'}]}
                                    }
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {
                                            'text': 'Tulus',
                                            'navigationEndpoint': {
                                              'browseEndpoint': {'browseId': 'UC123'}
                                            }
                                          }
                                        ]
                                      }
                                    }
                                  }
                                ]
                              }
                            }
                          ]
                        }
                      }
                    ]
                  }
                }
              }
            }
          ]
        }
      }
    };

    final feed = InnerTubeClient.parseHomeFeed(sampleHome);
    expect(feed.moods.length, 1);
    expect(feed.moods.first.title, 'Bersantai');
    expect(feed.shelves.length, 1);
    expect(feed.shelves.first.isQuickPicks, isTrue);
    expect(feed.shelves.first.items.first.videoId, 'abc12345678');
    expect(feed.shelves.first.items.first.title, 'Teh Hijau');
    expect(
      feed.shelves.first.items.first.thumbnailUrl,
      contains('=w544-h544-l90-rj'),
    );
  });

  test('InnerTubeClient parses Next Up queue & lyrics browseId', () {
    final sampleNext = <String, dynamic>{
      'contents': {
        'singleColumnMusicWatchNextResultsRenderer': {
          'tabbedRenderer': {
            'watchNextTabbedResultsRenderer': {
              'tabs': [
                {
                  'tabRenderer': {
                    'title': 'Up next',
                    'content': {
                      'musicQueueRenderer': {
                        'content': {
                          'playlistPanelRenderer': {
                            'contents': [
                              {
                                'playlistPanelVideoRenderer': {
                                  'videoId': 'v999',
                                  'title': {'runs': [{'text': 'My Ordinary Life'}]},
                                  'longBylineText': {
                                    'runs': [{'text': 'The Living Tombstone'}]
                                  },
                                  'lengthText': {'runs': [{'text': '3:50'}]},
                                  'thumbnail': {
                                    'thumbnails': [{'url': 'https://i.ytimg.com/vi/v999/hqdefault.jpg'}]
                                  }
                                }
                              }
                            ]
                          }
                        }
                      }
                    }
                  }
                },
                {
                  'tabRenderer': {
                    'title': 'Lyrics',
                    'endpoint': {
                      'browseEndpoint': {'browseId': 'MPLYt_sample123'}
                    }
                  }
                }
              ]
            }
          }
        }
      }
    };

    final next = InnerTubeClient.parseNextResult(sampleNext);
    expect(next.lyricsBrowseId, 'MPLYt_sample123');
    expect(next.upNextTracks.length, 1);
    expect(next.upNextTracks.first.title, 'My Ordinary Life');
    expect(next.upNextTracks.first.durationMs, 230000);
  });

  test('YtmStreamInfo preserves custom HTTP headers and expiry checks', () {
    final stream = YtmStreamInfo(
      trackId: 'iLat8Ly2O1M',
      audioUrl: 'https://example.com/audio.webm',
      codec: 'Opus',
      bitrateKbps: 160,
      itag: 251,
      contentLength: 6431315,
      httpHeaders: const {
        'User-Agent': 'com.google.ios.youtube/1.0 (RealityDevice14,1)',
      },
      expiresAt: DateTime.now().add(const Duration(hours: 5)),
    );
    expect(stream.httpHeaders['User-Agent'], contains('RealityDevice14,1'));
    expect(stream.isExpired, isFalse);
  });
}
