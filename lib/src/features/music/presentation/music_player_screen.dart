import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/music/domain/music_parser.dart';
import 'package:schlagier/theme/szlagier_theme.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class TrackClip {
  const TrackClip({required this.start, required this.end});

  static TrackClip? forDuration(Duration duration, {int extraSeconds = 0}) {
    if (duration <= Duration.zero) return null;
    final Duration start = Duration(
      seconds: math.min(40, math.max(0, duration.inSeconds - 1)),
    );
    final Duration end = start + Duration(seconds: 30 + extraSeconds);
    return TrackClip(start: start, end: end < duration ? end : duration);
  }

  final Duration start;
  final Duration end;

  Duration clamp(Duration position) =>
      position < start ? start : (position > end ? end : position);
}

class MusicPlayerScreen extends StatefulWidget {
  const MusicPlayerScreen({
    super.key,
    required this.track,
    this.isLocalGame = false,
    this.useMidTrack40sClip = false,
    this.clipExtraSeconds = 0,
  });

  final ParsedTrack track;
  final bool isLocalGame;
  final bool useMidTrack40sClip;
  final int clipExtraSeconds;

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen>
    with SingleTickerProviderStateMixin {
  late final YoutubePlayerController _ytController;
  late final AnimationController _animationController;
  late final StreamSubscription<YoutubeVideoState> _positionSubscription;
  late final StreamSubscription<YoutubePlayerValue> _playerSubscription;
  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  TrackClip? _clip;
  bool _clipLoading = false;
  bool _clipReady = false;
  bool _clipPausePending = false;
  bool _clipFinished = false;
  bool _clipExtending = false;
  bool _checkingDuration = false;
  Timer? _durationTimer;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _ytController = YoutubePlayerController.fromVideoId(
      videoId: widget.track.id,
      autoPlay: !widget.useMidTrack40sClip,
      params: const YoutubePlayerParams(
        showControls: false,
        showFullscreenButton: false,
        mute: false,
      ),
    );
    _positionSubscription = _ytController.videoStateStream.listen((state) {
      if (mounted) setState(() => _position = state.position);
      if (mounted &&
          _clipReady &&
          _clip != null &&
          state.position >= _clip!.end &&
          _isPlaying &&
          !_clipPausePending) {
        unawaited(_pauseAtClipEnd());
      }
    });
    _playerSubscription = _ytController.stream.listen((value) {
      if (!mounted) return;
      final bool playing = value.playerState == PlayerState.playing;
      if (playing && !_animationController.isAnimating) {
        _animationController.repeat();
      } else if (!playing && _animationController.isAnimating) {
        _animationController.stop();
      }
      setState(() {
        _isPlaying = playing;
        if (value.metaData.duration > Duration.zero) {
          _duration = value.metaData.duration;
        }
        if (_clipReady && value.playerState == PlayerState.ended) {
          _clipFinished = true;
        }
      });
      if (widget.useMidTrack40sClip && !_clipLoading && _clip == null) {
        final TrackClip? clip = TrackClip.forDuration(
          value.metaData.duration,
          extraSeconds: widget.clipExtraSeconds,
        );
        if (clip != null) {
          unawaited(_startClip(clip));
        } else if (value.playerState == PlayerState.cued &&
            _durationTimer == null) {
          unawaited(_checkDuration());
          _durationTimer = Timer.periodic(
            const Duration(seconds: 1),
            (_) => unawaited(_checkDuration()),
          );
        }
      }
      if (value.hasError) {
        _showError(
          tr(
            context,
            'Could not play track: {error}',
            args: <String, Object?>{'error': value.error.name},
          ),
        );
      }
    });
  }

  Future<void> _checkDuration() async {
    if (_checkingDuration || _clip != null) return;
    _checkingDuration = true;
    try {
      final double seconds = await _ytController.duration;
      if (!mounted || !seconds.isFinite || seconds <= 0) return;
      final Duration duration = Duration(
        milliseconds: (seconds * 1000).round(),
      );
      final TrackClip? clip = TrackClip.forDuration(
        duration,
        extraSeconds: widget.clipExtraSeconds,
      );
      if (clip != null) {
        setState(() => _duration = duration);
        await _startClip(clip);
      }
    } catch (error) {
      _durationTimer?.cancel();
      if (mounted) {
        _showError(
          tr(
            context,
            'Could not play track: {error}',
            args: <String, Object?>{'error': error},
          ),
        );
      }
    } finally {
      _checkingDuration = false;
    }
  }

  @override
  void didUpdateWidget(covariant MusicPlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.clipExtraSeconds != oldWidget.clipExtraSeconds && _clipReady) {
      unawaited(_syncClipExtension());
    }
  }

  Future<void> _syncClipExtension() async {
    if (_clipExtending || !_clipReady) return;
    _clipExtending = true;
    try {
      while (mounted) {
        final TrackClip? updated = TrackClip.forDuration(
          _duration,
          extraSeconds: widget.clipExtraSeconds,
        );
        if (updated == null || _clip == null || updated.end <= _clip!.end) {
          break;
        }
        final Duration resume = _clipFinished ? _clip!.end : _position;
        await _ytController.loadVideoById(
          videoId: widget.track.id,
          startSeconds: updated.clamp(resume).inMilliseconds / 1000,
          endSeconds: updated.end.inMilliseconds / 1000,
        );
        if (!mounted) return;
        setState(() {
          _clip = updated;
          _clipFinished = false;
        });
      }
    } catch (error) {
      if (mounted) {
        _showError(
          tr(
            context,
            'Could not play track: {error}',
            args: <String, Object?>{'error': error},
          ),
        );
      }
    } finally {
      _clipExtending = false;
    }
  }

  Future<void> _startClip(TrackClip clip) async {
    _clipLoading = true;
    _clip = clip;
    _durationTimer?.cancel();
    try {
      await _ytController.loadVideoById(
        videoId: widget.track.id,
        startSeconds: clip.start.inMilliseconds / 1000,
        endSeconds: clip.end.inMilliseconds / 1000,
      );
      if (mounted) {
        setState(() {
          _position = clip.start;
          _clipReady = true;
        });
        unawaited(_syncClipExtension());
      }
    } catch (error) {
      if (mounted) {
        _showError(
          tr(
            context,
            'Could not play track: {error}',
            args: <String, Object?>{'error': error},
          ),
        );
      }
    } finally {
      _clipLoading = false;
    }
  }

  Future<void> _pauseAtClipEnd() async {
    _clipPausePending = true;
    _clipFinished = true;
    try {
      await _ytController.pauseVideo();
    } catch (error) {
      if (mounted) {
        _showError(
          tr(
            context,
            'Could not change playback: {error}',
            args: <String, Object?>{'error': error},
          ),
        );
      }
    } finally {
      _clipPausePending = false;
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _togglePlayPause() async {
    try {
      if (widget.useMidTrack40sClip && !_clipReady) {
        _showError(tr(context, 'Waiting for track duration.'));
        return;
      }
      if (_isPlaying) {
        await _ytController.pauseVideo();
      } else {
        if (_clip != null && (_clipFinished || _position >= _clip!.end)) {
          if (!await _seekTo(_clip!.start.inMilliseconds / 1000)) return;
        }
        await _ytController.playVideo();
      }
    } catch (error) {
      if (!mounted) return;
      _showError(
        tr(
          context,
          'Could not change playback: {error}',
          args: <String, Object?>{'error': error},
        ),
      );
    }
  }

  Future<bool> _seekTo(double seconds) async {
    try {
      if (widget.useMidTrack40sClip && !_clipReady) {
        _showError(tr(context, 'Waiting for track duration.'));
        return false;
      }
      if (_clip != null) {
        seconds =
            _clip!
                .clamp(Duration(milliseconds: (seconds * 1000).round()))
                .inMilliseconds /
            1000;
      }
      await _ytController.seekTo(seconds: seconds, allowSeekAhead: true);
      if (_clip != null) {
        _clipFinished =
            Duration(milliseconds: (seconds * 1000).round()) >= _clip!.end;
      }
      if (_clip != null &&
          Duration(milliseconds: (seconds * 1000).round()) >= _clip!.end) {
        await _pauseAtClipEnd();
      }
      if (mounted) {
        setState(
          () => _position = Duration(milliseconds: (seconds * 1000).round()),
        );
      }
      return true;
    } catch (error) {
      if (!mounted) return false;
      _showError(
        tr(
          context,
          'Could not seek track: {error}',
          args: <String, Object?>{'error': error},
        ),
      );
      return false;
    }
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    unawaited(_positionSubscription.cancel());
    unawaited(_playerSubscription.cancel());
    _animationController.dispose();
    unawaited(_ytController.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the original scaffold and player reveal behavior.
    // ignore: deprecated_member_use
    return YoutubePlayerScaffold(
      controller: _ytController,
      autoFullScreen: false,
      builder: (context, player) => MusicPlayerView(
        player: player,
        rotation: _animationController,
        isPlaying: _isPlaying,
        position: _position,
        duration: _duration,
        onTogglePlayPause: _togglePlayPause,
        onRewind: () =>
            _seekTo(math.max(0, _position.inMilliseconds / 1000 - 10)),
        onForward: () => _seekTo(_position.inMilliseconds / 1000 + 10),
        onBack: () => Navigator.of(context).pop(),
        backLabel: tr(
          context,
          widget.isLocalGame
              ? 'Scan next card'
              : 'Return to timeline (choose year)',
        ),
      ),
    );
  }
}

class MusicPlayerView extends StatefulWidget {
  const MusicPlayerView({
    super.key,
    required this.player,
    required this.rotation,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.onTogglePlayPause,
    required this.onRewind,
    required this.onForward,
    required this.onBack,
    this.backLabel,
  });

  final Widget player;
  final Animation<double> rotation;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onRewind;
  final VoidCallback onForward;
  final VoidCallback onBack;
  final String? backLabel;

  @override
  State<MusicPlayerView> createState() => _MusicPlayerViewState();
}

class _MusicPlayerViewState extends State<MusicPlayerView> {
  bool _showVideo = false;

  @override
  Widget build(BuildContext context) {
    final double progress = widget.duration.inMilliseconds > 0
        ? (widget.position.inMilliseconds / widget.duration.inMilliseconds)
              .clamp(0.0, 1.0)
        : 0;
    final int seconds = math.max(0, widget.position.inSeconds);
    final String time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

    return Scaffold(
      backgroundColor: SzlagierColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: widget.onBack,
        ),
        title: const Text(
          'SZLAGIER 🎵',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            if (box.maxWidth >= 600 && box.maxWidth > box.maxHeight) {
              return _buildLandscape(context, box, progress, time);
            }
            return _buildPortrait(context, progress, time);
          },
        ),
      ),
    );
  }

  Widget _backButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Container(
        width: double.infinity,
        decoration: SzlagierTheme.glow(
          color: SzlagierColors.acceptance,
          backgroundColor: SzlagierColors.acceptance,
          radius: 30,
        ),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            shadowColor: Colors.transparent,
            minimumSize: const Size.fromHeight(52),
          ),
          onPressed: widget.onBack,
          child: Text(
            widget.backLabel ?? tr(context, 'Return to timeline (choose year)'),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Widget _audioRow(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: _AudioButton(
            icon: Icons.replay_10,
            label: tr(context, 'Rewind 10s'),
            onPressed: widget.onRewind,
          ),
        ),
        Expanded(
          child: _AudioButton(
            icon: widget.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            label: tr(context, widget.isPlaying ? 'Pause' : 'Play'),
            onPressed: widget.onTogglePlayPause,
            primary: true,
          ),
        ),
        Expanded(
          child: _AudioButton(
            icon: Icons.forward_10,
            label: tr(context, 'Forward 10s'),
            onPressed: widget.onForward,
          ),
        ),
      ],
    );
  }

  Widget _buildLandscape(
    BuildContext context,
    BoxConstraints box,
    double progress,
    String time,
  ) {
    return Column(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: box.maxWidth * 0.4 - 20,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _videoFrame(),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: 360,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _Record(
                              diameter: 150,
                              rotation: widget.rotation,
                              isPlaying: widget.isPlaying,
                              progress: progress,
                              time: time,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              tr(context, 'TAJEMNICZY UTWÓR'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            _audioRow(context),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _backButton(),
      ],
    );
  }

  Widget _videoFrame() {
    return Container(
      decoration: BoxDecoration(
        color: SzlagierColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SzlagierColors.purple),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: SzlagierColors.purple.withValues(alpha: 0.35),
            blurRadius: 16,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          onLongPress: () {
            setState(() => _showVideo = !_showVideo);
            Feedback.forLongPress(context);
          },
          child: AnimatedCrossFade(
            duration: const Duration(milliseconds: 300),
            crossFadeState: _showVideo
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            layoutBuilder: (top, topKey, bottom, bottomKey) => Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Positioned.fill(key: bottomKey, child: bottom),
                Positioned.fill(key: topKey, child: top),
              ],
            ),
            firstChild: Container(
              color: const Color(0xFF151515),
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.play_circle_fill, color: Colors.red),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      tr(context, 'Hold to reveal video'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            // The player stays mounted (but unpainted) while hidden so
            // autoplay keeps working.
            secondChild: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                widget.player,
                // Hides the YouTube title / "save to watch later" header.
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 44,
                  child: ColoredBox(color: Color(0xFF151515)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPortrait(BuildContext context, double progress, String time) {
    return Column(
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double diameter = math.min(
                280,
                math.max(
                  120,
                  math.min(
                    constraints.maxWidth - 80,
                    constraints.maxHeight * 0.48,
                  ),
                ),
              );
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 40,
                          vertical: 12,
                        ),
                        height: 110,
                        decoration: BoxDecoration(
                          color: SzlagierColors.panel,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: SzlagierColors.purple),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: SzlagierColors.purple.withValues(
                                alpha: 0.35,
                              ),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: GestureDetector(
                            onLongPress: () {
                              setState(() => _showVideo = !_showVideo);
                              Feedback.forLongPress(context);
                            },
                            child: AnimatedCrossFade(
                              duration: const Duration(milliseconds: 300),
                              crossFadeState: _showVideo
                                  ? CrossFadeState.showSecond
                                  : CrossFadeState.showFirst,
                              firstChild: Container(
                                width: double.infinity,
                                height: 110,
                                color: const Color(0xFF151515),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Icon(
                                      Icons.play_circle_fill,
                                      color: Colors.red,
                                    ),
                                    SizedBox(width: 12),
                                    Flexible(
                                      child: Text(
                                        tr(context, 'Hold to reveal video'),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              secondChild: SizedBox(
                                width: double.infinity,
                                height: 110,
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: SizedBox(
                                    width: 220,
                                    height: 110,
                                    child: widget.player,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _Record(
                        diameter: diameter,
                        rotation: widget.rotation,
                        isPlaying: widget.isPlaying,
                        progress: progress,
                        time: time,
                      ),
                      const SizedBox(height: 24),
                      Text(
                        tr(context, 'TAJEMNICZY UTWÓR'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          tr(
                            context,
                            'Listen carefully and guess the release year',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Expanded(
                            child: _AudioButton(
                              icon: Icons.replay_10,
                              label: tr(context, 'Rewind 10s'),
                              onPressed: widget.onRewind,
                            ),
                          ),
                          Expanded(
                            child: _AudioButton(
                              icon: widget.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              label: tr(
                                context,
                                widget.isPlaying ? 'Pause' : 'Play',
                              ),
                              onPressed: widget.onTogglePlayPause,
                              primary: true,
                            ),
                          ),
                          Expanded(
                            child: _AudioButton(
                              icon: Icons.forward_10,
                              label: tr(context, 'Forward 10s'),
                              onPressed: widget.onForward,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        _backButton(),
      ],
    );
  }
}

class _Record extends StatelessWidget {
  const _Record({
    required this.diameter,
    required this.rotation,
    required this.isPlaying,
    required this.progress,
    required this.time,
  });

  final double diameter;
  final Animation<double> rotation;
  final bool isPlaying;
  final double progress;
  final String time;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[
            SzlagierColors.pink.withValues(alpha: 0.3),
            SzlagierColors.purple.withValues(alpha: 0.18),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SoundBars(animation: rotation, playing: isPlaying),
          SizedBox(
            width: diameter,
            height: diameter,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: RotationTransition(
                    turns: rotation,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: <Color>[
                            Color(0xFF39304B),
                            Color(0xFF11111D),
                            Color(0xFF05050B),
                          ],
                        ),
                        border: Border.all(
                          color: SzlagierColors.purple,
                          width: 2,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: SzlagierColors.pink.withValues(alpha: 0.45),
                            blurRadius: 24,
                          ),
                        ],
                      ),
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: 0.72,
                          heightFactor: 0.72,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Center(
                              child: FractionallySizedBox(
                                widthFactor: 0.55,
                                heightFactor: 0.55,
                                child: Container(
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: <Color>[
                                        SzlagierColors.purple,
                                        SzlagierColors.pink,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: diameter * 0.42,
                  height: diameter * 0.42,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Positioned.fill(
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 4,
                          color: SzlagierColors.pink,
                          backgroundColor: SzlagierColors.purple.withValues(
                            alpha: 0.25,
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '?',
                            style: TextStyle(
                              fontSize: diameter * 0.15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            time,
                            style: TextStyle(
                              fontSize: math.min(20, diameter * 0.08),
                              fontWeight: FontWeight.bold,
                              shadows: const <Shadow>[
                                Shadow(color: Colors.black, blurRadius: 8),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _SoundBars(animation: rotation, playing: isPlaying),
        ],
      ),
    );
  }
}

class _SoundBars extends StatelessWidget {
  const _SoundBars({required this.animation, required this.playing});

  final Animation<double> animation;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(4, (index) {
          final double wave = playing
              ? (math.sin(animation.value * math.pi * 8 + index * 1.5) + 1) / 2
              : 0.2;
          return Container(
            width: 3,
            height: 8 + wave * 28,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: index.isEven ? SzlagierColors.purple : SzlagierColors.pink,
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }),
      ),
    );
  }
}

class _AudioButton extends StatelessWidget {
  const _AudioButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: primary
                ? const LinearGradient(
                    colors: <Color>[SzlagierColors.purple, SzlagierColors.pink],
                  )
                : null,
            color: primary ? null : SzlagierColors.panel,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: SzlagierColors.purple.withValues(alpha: 0.4),
                blurRadius: 16,
              ),
            ],
          ),
          child: IconButton(
            tooltip: label,
            onPressed: onPressed,
            color: Colors.white,
            iconSize: primary ? 40 : 28,
            padding: EdgeInsets.all(primary ? 18 : 12),
            icon: Icon(icon),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ],
    );
  }
}
