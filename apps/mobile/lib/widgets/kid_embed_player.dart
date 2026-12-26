import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import '../utils/constants.dart';

/// Kid-Safe YouTube Embed Player Widget for Mobile
/// Runs a sandboxed YouTube embed with child-protective shields
/// preventing navigation away from the app.
class KidEmbedPlayer extends StatefulWidget {
  final String youtubeId;
  final bool autoPlay;
  final bool isMuted;
  final double? aspectRatio;
  final double scale;
  final Color shieldColor;
  final double? topShieldHeight;
  final double? bottomShieldHeight;
  final int startSeconds;
  final VoidCallback? onEnded;
  final ValueChanged<String>? onVideoChanged;
  final ValueChanged<String>? onUnknownVideoDetected;

  const KidEmbedPlayer({
    super.key,
    required this.youtubeId,
    this.autoPlay = true,
    this.isMuted = false,
    this.aspectRatio,
    this.scale = 1.0,
    this.shieldColor = KidColors.canvasDark,
    this.topShieldHeight,
    this.bottomShieldHeight,
    this.startSeconds = 0,
    this.onEnded,
    this.onVideoChanged,
    this.onUnknownVideoDetected,
  });

  /// Builds the sandboxed YouTube iframe HTML string.
  /// controls=0 disables YouTube native controls.
  /// allowfullscreen and web-share are trimmed for child safety and sandbox enforcement.
  static String buildEmbedHtml({
    required String youtubeId,
    bool autoPlay = true,
    bool isMuted = false,
    double scale = 1.0,
    double currentPlaybackSeconds = 0.0,
  }) {
    final id = youtubeId;
    final autoPlayFlag = autoPlay ? 1 : 0;
    final muteFlag = isMuted ? 1 : 0;
    final startParam = currentPlaybackSeconds > 0 ? '&start=${currentPlaybackSeconds.toInt()}' : '';
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 100%;
      height: 100%;
      background-color: #000;
      overflow: hidden;
      display: flex;
      align-items: center;
      justify-content: center;
      touch-action: manipulation;
      -webkit-user-select: none;
      user-select: none;
    }
    iframe {
      width: 100%;
      height: 100%;
      border: 0;
      touch-action: manipulation;
      ${scale != 1.0 ? 'transform: scale($scale); transform-origin: center center;' : ''}
    }
  </style>
</head>
<body>
  <iframe
    id="player"
    src="https://www.youtube-nocookie.com/embed/$id?autoplay=$autoPlayFlag&mute=$muteFlag$startParam&controls=0&playsinline=1&modestbranding=1&rel=0&iv_load_policy=3&disablekb=1&enablejsapi=1&origin=https://www.youtube-nocookie.com"
    allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture">
  </iframe>
  <script>
    var tag = document.createElement('script');
    tag.src = "https://www.youtube.com/iframe_api";
    var firstScriptTag = document.getElementsByTagName('script')[0];
    firstScriptTag.parentNode.insertBefore(tag, firstScriptTag);

    var expectedId = "$id";
    var player;

    function extractVideoId(p) {
      try {
        if (p && typeof p.getVideoData === 'function') {
          var d = p.getVideoData();
          if (d && (d.video_id || d.videoId)) {
            return d.video_id || d.videoId;
          }
        }
      } catch(e) {}
      try {
        if (p && typeof p.getVideoUrl === 'function') {
          var u = p.getVideoUrl();
          if (u) {
            var m = u.match(/[?&]v=([^&#]+)/) || u.match(/\\/embed\\/([^?&#]+)/);
            if (m && m[1]) return m[1];
          }
        }
      } catch(e) {}
      return '';
    }

    function checkVideoEscape(p) {
      var currentId = extractVideoId(p);
      if (currentId && currentId !== expectedId) {
        try {
          if (typeof p.stopVideo === 'function') {
            p.stopVideo();
          } else if (typeof p.pauseVideo === 'function') {
            p.pauseVideo();
          }
        } catch(e) {}
        if (window.KidsTubeBridge) {
          window.KidsTubeBridge.postMessage(JSON.stringify({
            event: 'videoChanged',
            videoId: currentId
          }));
        }
        return true;
      }
      return false;
    }

    function onPlayerStateChange(event) {
      if (checkVideoEscape(event.target)) {
        return;
      }
      if (window.KidsTubeBridge) {
        window.KidsTubeBridge.postMessage(JSON.stringify({
          event: 'stateChange',
          state: event.data,
          videoId: expectedId
        }));
      }
      if (event.data === 0) {
        if (window.KidsTubeBridge) {
          window.KidsTubeBridge.postMessage(JSON.stringify({
            event: 'ended',
            videoId: expectedId
          }));
        }
      }
    }

    function muteVideo() {
      try {
        if (window.player && typeof window.player.mute === 'function') {
          window.player.mute();
        }
        var frame = document.getElementById('player');
        if (frame && frame.contentWindow) {
          frame.contentWindow.postMessage('{"event":"command","func":"mute","args":""}', '*');
        }
      } catch(e) {}
    }

    function unMuteVideo() {
      try {
        if (window.player && typeof window.player.unMute === 'function') {
          window.player.unMute();
        }
        var frame = document.getElementById('player');
        if (frame && frame.contentWindow) {
          frame.contentWindow.postMessage('{"event":"command","func":"unMute","args":""}', '*');
        }
      } catch(e) {}
    }

    function onYouTubeIframeAPIReady() {
      player = new YT.Player('player', {
        events: {
          'onReady': function(event) {
            ${isMuted ? "try { event.target.mute(); } catch(e) {}" : ""}
            ${currentPlaybackSeconds > 0 ? "try { if (event.target.getCurrentTime() < ${currentPlaybackSeconds.toInt()}) { event.target.seekTo(${currentPlaybackSeconds.toInt()}, true); } } catch(e) {}" : ""}
            ${autoPlay ? "try { event.target.playVideo(); } catch(e) {}" : ""}
          },
          'onStateChange': onPlayerStateChange
        }
      });
      window.player = player;
    }

    function sendPlay() {
      try {
        if (window.player && typeof window.player.playVideo === 'function') {
          window.player.playVideo();
        }
        var frame = document.getElementById('player');
        if (frame && frame.contentWindow) {
          frame.contentWindow.postMessage('{"event":"command","func":"playVideo","args":""}', 'https://www.youtube-nocookie.com');
        }
      } catch(e) {}
    }

    setInterval(function() {
      try {
        if (window.player) {
          if (checkVideoEscape(window.player)) {
            return;
          }
          if (typeof window.player.getCurrentTime === 'function') {
            var t = window.player.getCurrentTime();
            if (t && t > 0 && window.KidsTubeBridge) {
              window.KidsTubeBridge.postMessage(t.toString());
            }
          }
        }
      } catch(e) {}
    }, 1000);

    ${autoPlay ? """
    window.addEventListener('load', function() {
      setTimeout(sendPlay, 100);
      setTimeout(sendPlay, 300);
      setTimeout(sendPlay, 800);
      setTimeout(sendPlay, 1600);
    });
    """ : ""}
  </script>
</body>
</html>
''';
  }

  @override
  State<KidEmbedPlayer> createState() => KidEmbedPlayerState();
}

class KidEmbedPlayerState extends State<KidEmbedPlayer> {
  late final WebViewController _controller;
  String? _currentHtml;
  String? get currentHtml => _currentHtml;
  double _currentPlaybackSeconds = 0.0;
  bool _isLoading = true;
  bool _hasError = false;
  bool _isPausedOrEnded = false;
  bool _hasEnded = false;
  bool _showShields = true;
  Timer? _shieldDismissTimer;
  Timer? _playRetryTimer1;
  Timer? _playRetryTimer2;

  void reloadCuratedVideo() {
    _currentPlaybackSeconds = 0.0;
    _loadVideo(widget.youtubeId);
  }

  @override
  void initState() {
    super.initState();
    _initController();
    _scheduleShieldDismiss();
  }

  @override
  void dispose() {
    _playRetryTimer1?.cancel();
    _playRetryTimer2?.cancel();
    _shieldDismissTimer?.cancel();
    super.dispose();
  }

  void seekRelative(int seconds) {
    final js = 'try { if (window.player && typeof window.player.getCurrentTime === "function" && typeof window.player.seekTo === "function") { var curr = window.player.getCurrentTime(); var target = Math.max(0, curr + ($seconds)); window.player.seekTo(target, true); } } catch(e) {}';
    _controller.runJavaScript(js);
  }

  void setMuted(bool muted) {
    final js = muted ? 'muteVideo();' : 'unMuteVideo();';
    _controller.runJavaScript(js);
  }

  void playVideo() {
    if (mounted) {
      setState(() {
        _isPausedOrEnded = false;
        _hasEnded = false;
      });
    }
    _sendPlayCommands();
  }

  bool get isPlaying => !_isPausedOrEnded && !_isLoading && !_hasError;

  void pauseVideo() {
    _playRetryTimer1?.cancel();
    _playRetryTimer2?.cancel();
    const jsPause = '''
      try {
        if (window.player && typeof window.player.pauseVideo === 'function') {
          window.player.pauseVideo();
        }
        var frame = document.getElementById('player');
        if (frame && frame.contentWindow) {
          frame.contentWindow.postMessage('{"event":"command","func":"pauseVideo","args":""}', 'https://www.youtube-nocookie.com');
        }
      } catch(e) {}
    ''';
    _controller.runJavaScript(jsPause);
  }

  @override
  void didUpdateWidget(KidEmbedPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.youtubeId != widget.youtubeId) {
      _currentPlaybackSeconds = 0.0;
      _loadVideo(widget.youtubeId);
    } else if (oldWidget.isMuted != widget.isMuted) {
      setMuted(widget.isMuted);
    }
  }

  void _onUserInteraction() {
    if (!mounted) return;
    if (!_showShields) {
      setState(() => _showShields = true);
    }
    _scheduleShieldDismiss();
  }

  void _scheduleShieldDismiss() {
    _shieldDismissTimer?.cancel();
    _shieldDismissTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _showShields) {
        setState(() => _showShields = false);
      }
    });
  }

  void _initController() {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = AndroidWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    _controller = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'KidsTubeBridge',
        onMessageReceived: (JavaScriptMessage msg) {
          final raw = msg.message.trim();
          if (raw.startsWith('{') && raw.endsWith('}')) {
            try {
              final data = jsonDecode(raw);
              if (data is Map<String, dynamic>) {
                final event = data['event'] as String?;
                final videoId = data['videoId'] as String? ?? '';
                if (event == 'stateChange') {
                  final state = (data['state'] as num?)?.toInt();
                  if (mounted && state != null) {
                    if (state == 1) {
                      if (_isPausedOrEnded || _hasEnded) {
                        setState(() {
                          _isPausedOrEnded = false;
                          _hasEnded = false;
                        });
                      }
                    } else if (state == 2 || state == 0) {
                      setState(() {
                        _isPausedOrEnded = true;
                        _hasEnded = state == 0;
                      });
                    }
                  }
                } else if (event == 'ended') {
                  if (mounted) {
                    setState(() {
                      _isPausedOrEnded = true;
                      _hasEnded = true;
                    });
                  }
                  widget.onEnded?.call();
                } else if (event == 'videoChanged') {
                  if (videoId.isNotEmpty && videoId != widget.youtubeId) {
                    widget.onVideoChanged?.call(videoId);
                    widget.onUnknownVideoDetected?.call(videoId);
                    if (widget.onVideoChanged == null && widget.onUnknownVideoDetected == null) {
                      reloadCuratedVideo();
                    }
                  }
                }
              }
            } catch (_) {}
            return;
          }
          final t = double.tryParse(raw);
          if (t != null && t > 0) {
            _currentPlaybackSeconds = t;
            if (_hasError) {
              if (mounted) setState(() => _hasError = false);
            }
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _isLoading = true;
                _hasError = false;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) {
              setState(() => _isLoading = false);
              _onUserInteraction();
              if (widget.isMuted) {
                setMuted(true);
              }
              if (widget.autoPlay) {
                _sendPlayCommands();
              }
            }
          },
          onWebResourceError: (WebResourceError error) {
            // Ignore subresource failures (analytics, ad trackers, beacons, thumbnails)
            // but not a failure of the video frame itself: that would show a broken web page
            final isVideoFrame = (error.url ?? '').contains('/embed/');
            if (error.isForMainFrame == false && !isVideoFrame) {
              return;
            }

            // Ignore aborted requests caused by rapid taps, blocked links, or touch cancellations
            final desc = error.description.toUpperCase();
            if (desc.contains("ABORTED") || error.errorCode == -3 || error.errorCode == -999) {
              return;
            }

            // If the video is already streaming/playing, never interrupt playback with an error overlay
            if (_currentPlaybackSeconds > 0) {
              return;
            }

            if (mounted) {
              setState(() {
                _isLoading = false;
                _hasError = true;
              });
            }
          },
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url;
            // Only permit internal embed playback; block all watch/channel/external links
            if (url.contains('youtube-nocookie.com/embed') ||
                url.contains('youtube.com/embed') ||
                url == 'https://www.youtube-nocookie.com/' ||
                url == 'https://www.youtube-nocookie.com' ||
                url.startsWith('data:') ||
                url.startsWith('about:blank')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      );

    if (_controller.platform is AndroidWebViewController) {
      (_controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    _loadVideo(widget.youtubeId);
  }

  void _sendPlayCommands() {
    const jsPlay = '''
      try {
        if (window.player && typeof window.player.playVideo === 'function') {
          window.player.playVideo();
        }
        var frame = document.getElementById('player');
        if (frame && frame.contentWindow) {
          frame.contentWindow.postMessage('{"event":"command","func":"playVideo","args":""}', 'https://www.youtube-nocookie.com');
        }
      } catch(e) {}
    ''';

    _controller.runJavaScript(jsPlay);

    _playRetryTimer1?.cancel();
    _playRetryTimer1 = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        _controller.runJavaScript(jsPlay);
      }
    });

    _playRetryTimer2?.cancel();
    _playRetryTimer2 = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        _controller.runJavaScript(jsPlay);
      }
    });
  }

  void _loadVideo(String id) {
    _playRetryTimer1?.cancel();
    _playRetryTimer2?.cancel();
    _shieldDismissTimer?.cancel();

    if (mounted) {
      setState(() {
        _hasError = false;
        _isLoading = true;
        _isPausedOrEnded = false;
        _hasEnded = false;
        _showShields = true;
      });
    }
    _scheduleShieldDismiss();

    final startSec = _currentPlaybackSeconds > 0
        ? _currentPlaybackSeconds
        : widget.startSeconds.toDouble();

    final html = KidEmbedPlayer.buildEmbedHtml(
      youtubeId: id,
      autoPlay: widget.autoPlay,
      isMuted: widget.isMuted,
      scale: widget.scale,
      currentPlaybackSeconds: startSec,
    );
    _currentHtml = html;
    _controller.loadHtmlString(html, baseUrl: 'https://www.youtube-nocookie.com');
  }

  @override
  Widget build(BuildContext context) {
    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        // True for compact players (like standard 16:9 portrait player where height is ~200-240px)
        final isCompact = constraints.maxHeight < 280;
        final proportionalHeight = constraints.maxHeight.isFinite ? constraints.maxHeight * 0.16 : 64.0;
        final topHeight = widget.topShieldHeight ?? proportionalHeight.clamp(56.0, 76.0);
        final bottomHeight = widget.bottomShieldHeight ?? proportionalHeight.clamp(54.0, 68.0);
        final blurSigma = isCompact ? 14.0 : 20.0;
        final watermarkWidth = isCompact ? 96.0 : 115.0;
        final watermarkHeight = bottomHeight + (isCompact ? 26.0 : 36.0);

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _onUserInteraction(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Sandboxed Web Player
              WebViewWidget(controller: _controller),

          // 2. Loading Spinner
          if (_isLoading && !_hasError)
            Container(
              color: Colors.black,
              child: const Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: KidColors.primary,
                  ),
                ),
              ),
            ),

          // 3. Error UI with Retry
          if (_hasError)
            Container(
              color: Colors.black,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off_rounded, color: KidColors.red, size: 36),
                    const SizedBox(height: 10),
                    const Text(
                      "Can't play this right now. Check the internet.",
                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: KidColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      ),
                      onPressed: () => _loadVideo(widget.youtubeId),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),

              // 4. SHIELD 1: Always-Active Top Link Blocker (Title, Channel, Share, Copy Link)
              if (!_hasError)
                Positioned(
                  key: const Key('embed_top_link_shield'),
                  top: 0,
                  left: 0,
                  right: 0,
                  height: topHeight,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedOpacity(
                          opacity: _showShields ? 1.0 : 0.0,
                          duration: _showShields
                              ? const Duration(milliseconds: 30)
                              : const Duration(milliseconds: 250),
                          curve: _showShields ? Curves.linear : Curves.easeOut,
                          child: ClipRect(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      widget.shieldColor.withValues(alpha: 0.95),
                                      widget.shieldColor.withValues(alpha: 0.70),
                                      widget.shieldColor.withValues(alpha: 0.0),
                                    ],
                                    stops: const [0.0, 0.65, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _onUserInteraction,
                        ),
                      ),
                    ],
                  ),
                ),

              // 5. SHIELD 2: Always-Active Full-Width Bottom Link Blocker (Watch on YouTube, Logo, CC, Fullscreen)
              if (!_hasError)
                Positioned(
                  key: const Key('embed_bottom_link_shield'),
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: bottomHeight,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedOpacity(
                          opacity: _showShields ? 1.0 : 0.0,
                          duration: _showShields
                              ? const Duration(milliseconds: 30)
                              : const Duration(milliseconds: 250),
                          curve: _showShields ? Curves.linear : Curves.easeOut,
                          child: ClipRect(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.bottomCenter,
                                    end: Alignment.topCenter,
                                    colors: [
                                      widget.shieldColor.withValues(alpha: 0.95),
                                      widget.shieldColor.withValues(alpha: 0.70),
                                      widget.shieldColor.withValues(alpha: 0.0),
                                    ],
                                    stops: const [0.0, 0.65, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _onUserInteraction,
                        ),
                      ),
                    ],
                  ),
                ),

              // 6. SHIELD 3: Bottom-Right Channel Watermark / Subscribe Link Blocker
              if (!_hasError)
                Positioned(
                  key: const Key('embed_watermark_link_shield'),
                  bottom: 0,
                  right: 0,
                  width: watermarkWidth,
                  height: watermarkHeight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _onUserInteraction,
                  ),
                ),

              // 7. SHIELD 4: Paused/Ended Full-Frame Overlay (Blocks YouTube 'More videos' & End-Screen Links)
              if (!_hasError && !_isLoading && _isPausedOrEnded)
                Positioned.fill(
                  key: const Key('embed_paused_link_shield'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: playVideo,
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.62),
                      child: Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: KidColors.primary.withValues(alpha: 0.92),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                          child: Icon(
                            _hasEnded ? Icons.replay_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );

    if (widget.aspectRatio != null) {
      return AspectRatio(
        aspectRatio: widget.aspectRatio!,
        child: content,
      );
    }

    return content;
  }
}
