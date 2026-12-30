import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/messenger_models.dart';
import 'account_service.dart';
import 'messenger_service.dart';
import 'native_telecom_service.dart';

enum WebRtcCallState {
  idle,
  outgoing,
  incoming,
  connecting,
  connected,
  ended,
}

class WebRtcCallService extends ChangeNotifier {
  static final WebRtcCallService instance = WebRtcCallService._internal();
  factory WebRtcCallService() => instance;
  WebRtcCallService._internal() {
    _signalSub =
        MessengerService.instance.onCallSignal.listen(_handleCallSignal);
  }

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  final List<RTCIceCandidate> _pendingRemoteIce = [];
  final Set<String> _appliedIceKeys = {};
  bool _remoteDescriptionSet = false;

  StreamSubscription? _signalSub;
  Timer? _durationTimer;
  Timer? _statePollTimer;
  Timer? _ringTimeoutTimer;
  Timer? _disconnectGraceTimer;

  WebRtcCallState _state = WebRtcCallState.idle;
  bool _isCaller = false;
  String? _activeCallId;
  ChatPeer? _peer;
  final List<ChatPeer> _groupParticipants = [];
  bool _isVideo = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isCameraOff = false;
  bool _isFrontCamera = true;
  bool _isScreenSharing = false;
  int _durationSec = 0;
  final ValueNotifier<int> durationNotifier = ValueNotifier<int>(0);
  String _statusLabel = '';

  WebRtcCallState get state => _state;
  String? get activeCallId => _activeCallId;
  ChatPeer? get peer => _peer;
  List<ChatPeer> get groupParticipants => List.unmodifiable(_groupParticipants);
  bool get isGroupCall => _groupParticipants.length > 1;
  bool get isVideo => _isVideo;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isCameraOff => _isCameraOff;
  bool get isFrontCamera => _isFrontCamera;
  bool get isScreenSharing => _isScreenSharing;
  int get durationSec => _durationSec;
  String get statusLabel => _statusLabel;

  String get formattedDuration {
    final mins = (_durationSec ~/ 60).toString().padLeft(2, '0');
    final secs = (_durationSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _ensureRenderers() async {
    if (_renderersInitialized) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  Future<RTCPeerConnection> _createConnection(String peerId) async {
    final config = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
        {'urls': 'stun:stun.cloudflare.com:3478'},
        {'urls': 'stun:stun.relay.metered.ca:80'},
        {
          'urls': 'turn:global.relay.metered.ca:80',
          'username': 'e8dd65b92f6dde43c01e6b6b',
          'credential': 'uWdWNmkhvyqTWjsm',
        },
        {
          'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
          'username': 'e8dd65b92f6dde43c01e6b6b',
          'credential': 'uWdWNmkhvyqTWjsm',
        },
        {
          'urls': 'turn:global.relay.metered.ca:443',
          'username': 'e8dd65b92f6dde43c01e6b6b',
          'credential': 'uWdWNmkhvyqTWjsm',
        },
        {
          'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
          'username': 'e8dd65b92f6dde43c01e6b6b',
          'credential': 'uWdWNmkhvyqTWjsm',
        },
      ],
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceCandidatePoolSize': 4,
    };
    final pc = await createPeerConnection(config);

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final callId = _activeCallId;
      if (callId == null || candidate.candidate == null) return;
      MessengerService.instance.sendCallIce(
        callId: callId,
        toId: peerId,
        candidate: {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      );
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
        notifyListeners();
      }
    };

    pc.onAddStream = (MediaStream stream) {
      remoteRenderer.srcObject = stream;
      notifyListeners();
    };

    pc.onConnectionState = (RTCPeerConnectionState s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _disconnectGraceTimer?.cancel();
        _disconnectGraceTimer = null;
        _markConnected();
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        if (_state == WebRtcCallState.connected ||
            _state == WebRtcCallState.connecting) {
          _scheduleDisconnectRecovery();
        }
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (_state == WebRtcCallState.connected ||
            _state == WebRtcCallState.connecting) {
          endCall(reason: 'ended');
        }
      }
    };

    pc.onIceConnectionState = (RTCIceConnectionState s) {
      if (s == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          s == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _disconnectGraceTimer?.cancel();
        _disconnectGraceTimer = null;
        _markConnected();
      } else if (s == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
          s == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        if (_state == WebRtcCallState.connected ||
            _state == WebRtcCallState.connecting) {
          _scheduleDisconnectRecovery();
        }
      }
    };

    return pc;
  }

  Future<void> _openLocalMedia(bool video) async {
    await _ensureRenderers();
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'min': 640, 'ideal': 1280, 'max': 1280},
              'height': {'min': 480, 'ideal': 720, 'max': 720},
              'frameRate': {'ideal': 24, 'max': 30},
            }
          : false,
    };
    final stream = await navigator.mediaDevices.getUserMedia(constraints);
    _localStream = stream;
    localRenderer.srcObject = video ? stream : null;
    for (final track in stream.getTracks()) {
      final sender = await _pc?.addTrack(track, stream);
      // Crisp 720p HD @ 2.2 Mbps with balanced degradation so video never pixelates or lags
      if (track.kind == 'video' && sender != null) {
        try {
          final params = sender.parameters;
          final encodings = params.encodings ?? [RTCRtpEncoding()];
          for (final enc in encodings) {
            enc.minBitrate = 450000;
            enc.maxBitrate = 2200000;
            enc.maxFramerate = 24;
          }
          params.encodings = encodings;
          params.degradationPreference =
              RTCDegradationPreference.BALANCED;
          await sender.setParameters(params);
        } catch (_) {}
      }
    }
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
  }

  /// Resolves a CloudeX Virtual Number (e.g. +60 11-xxxx xxxx) via the server
  /// and connects over free internet WebRTC without carrier SIM charges.
  Future<bool> startCallByVirtualNumber(
    String virtualNumber, {
    bool isVideo = false,
  }) async {
    final target =
        await MessengerService.instance.lookupVirtualNumber(virtualNumber);
    if (target == null) return false;
    final uid = target['userId']?.toString() ?? '';
    if (uid.isEmpty) return false;
    final peer = ChatPeer(
      cloudexId: uid,
      username: target['username']?.toString() ?? uid.toLowerCase(),
      displayName: target['displayName']?.toString() ?? virtualNumber,
      avatarUrl: target['avatarUrl']?.toString() ?? '',
      online: target['online'] == true,
    );
    return startCall(peer, isVideo: isVideo);
  }

  Future<bool> startCall(ChatPeer peer, {required bool isVideo}) async {
    if (_state != WebRtcCallState.idle) return false;

    final granted =
        await MessengerService.instance.requestCallPermissions(video: isVideo);
    if (!granted) return false;

    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return false;

    final callId = 'call_${DateTime.now().millisecondsSinceEpoch}';
    _isCaller = true;
    _activeCallId = callId;
    _peer = peer;
    _groupParticipants
      ..clear()
      ..add(peer);
    _isVideo = isVideo;
    _isMuted = false;
    _isCameraOff = false;
    _isScreenSharing = false;
    _isFrontCamera = true;
    _isSpeakerOn = isVideo;
    _durationSec = 0;
    _remoteDescriptionSet = false;
    _pendingRemoteIce.clear();
    _appliedIceKeys.clear();
    _state = WebRtcCallState.outgoing;
    _statusLabel = 'Calling ${peer.displayName}...';
    notifyListeners();

    try {
      _pc = await _createConnection(peer.cloudexId);
      await _openLocalMedia(isVideo);

      final offer = await _pc!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      await _pc!.setLocalDescription(offer);

      final sent = await MessengerService.instance.sendCallStart(
        callId: callId,
        peer: peer,
        callType: isVideo ? 'video' : 'audio',
        offer: {'sdp': offer.sdp, 'type': offer.type},
      );
      if (!sent) {
        await _cleanupCall(endedLabel: 'Could not reach server');
        return false;
      }

      unawaited(NativeTelecomService.instance.placeOutgoingCall(
        targetNumber: peer.cloudexId,
        displayName: peer.displayName,
        isVideo: isVideo,
      ));
      _startStatePolling(callId);
      _ringTimeoutTimer?.cancel();
      _ringTimeoutTimer = Timer(const Duration(seconds: 42), () {
        if (_state == WebRtcCallState.outgoing) {
          endCall(reason: 'missed');
        }
      });
      return true;
    } catch (e) {
      await _cleanupCall(endedLabel: 'Call error: $e');
      return false;
    }
  }

  Future<bool> acceptIncomingCall(IncomingCallSignal signal) async {
    if (_state != WebRtcCallState.idle && _state != WebRtcCallState.incoming) {
      return false;
    }
    final isVideo = signal.isVideo;
    final granted =
        await MessengerService.instance.requestCallPermissions(video: isVideo);
    if (!granted) return false;

    MessengerService.instance.clearIncomingCall(signal.callId);

    _isCaller = false;
    _activeCallId = signal.callId;
    _peer = ChatPeer(
      cloudexId: signal.callerId,
      username: signal.callerId.toLowerCase(),
      displayName: signal.callerName,
      online: true,
    );
    _isVideo = isVideo;
    _isMuted = false;
    _isCameraOff = false;
    _isFrontCamera = true;
    _isSpeakerOn = isVideo;
    _durationSec = 0;
    _remoteDescriptionSet = false;
    _pendingRemoteIce.clear();
    _appliedIceKeys.clear();
    _state = WebRtcCallState.connecting;
    _statusLabel = 'Connecting...';
    notifyListeners();
    unawaited(NativeTelecomService.instance.reportIncomingCall(
      callId: signal.callId,
      callerName: signal.callerName,
      callerNumber: signal.callerId,
      isVideo: isVideo,
    ));

    try {
      _pc = await _createConnection(signal.callerId);
      await _openLocalMedia(isVideo);

      var offerMap = signal.offer;
      var callerIce = signal.callerIce;
      if (offerMap == null) {
        final fetched = await MessengerService.instance.fetchCallState(signal.callId);
        if (fetched?['offer'] is Map) {
          offerMap = Map<String, dynamic>.from(fetched!['offer'] as Map);
        }
        if (fetched?['callerIce'] is List) {
          callerIce = (fetched!['callerIce'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        }
      }

      if (offerMap == null) {
        await _cleanupCall(endedLabel: 'Call unavailable');
        return false;
      }

      await _pc!.setRemoteDescription(
        RTCSessionDescription(
          offerMap['sdp']?.toString(),
          offerMap['type']?.toString() ?? 'offer',
        ),
      );
      _remoteDescriptionSet = true;

      for (final c in callerIce) {
        await _addRemoteCandidateMap(c);
      }
      await _flushPendingIce();

      final answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);

      final extraCallerIce = await MessengerService.instance.sendCallAnswer(
        callId: signal.callId,
        answer: {'sdp': answer.sdp, 'type': answer.type},
      );
      for (final c in extraCallerIce) {
        await _addRemoteCandidateMap(c);
      }

      _startStatePolling(signal.callId);
      return true;
    } catch (_) {
      await endCall(reason: 'ended');
      return false;
    }
  }

  Future<void> declineIncomingCall(IncomingCallSignal signal) async {
    await MessengerService.instance.sendCallEnd(
      callId: signal.callId,
      reason: 'declined',
      durationSec: 0,
    );
  }

  Future<void> endCall({String? reason}) async {
    final callId = _activeCallId;
    final dur = _durationSec;
    final resolvedReason = reason ??
        (_state == WebRtcCallState.outgoing || _state == WebRtcCallState.connecting
            ? 'missed'
            : 'ended');

    await _cleanupCall(endedLabel: 'Call ended');
    if (callId != null) {
      await MessengerService.instance.sendCallEnd(
        callId: callId,
        reason: resolvedReason,
        durationSec: dur,
      );
    }
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    for (final track in _localStream?.getAudioTracks() ?? const []) {
      track.enabled = !_isMuted;
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (!_isVideo) return;
    _isCameraOff = !_isCameraOff;
    for (final track in _localStream?.getVideoTracks() ?? const []) {
      track.enabled = !_isCameraOff;
    }
    notifyListeners();
  }

  Future<void> switchCamera() async {
    if (!_isVideo || _localStream == null) return;
    final videoTracks = _localStream!.getVideoTracks();
    if (videoTracks.isEmpty) return;
    try {
      await Helper.switchCamera(videoTracks.first);
      _isFrontCamera = !_isFrontCamera;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggleScreenShare() async {
    if (_state == WebRtcCallState.idle) return;
    if (_isScreenSharing) {
      await _stopScreenShare();
      return;
    }
    try {
      await _ensureRenderers();
      // Arm MainActivity so CloudexScreenShareService (mediaProjection FGS)
      // starts ONLY AFTER the user approves Android's screen-capture dialog
      // (required by Android 14-17; starting it earlier throws SecurityException).
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await MessengerService.instance.startScreenShareService();
      }

      // Pass plain 'video': true so Android triggers its native
      // "Share a single app / Share entire screen" MediaProjection picker.
      final displayStream =
          await navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': true,
        'audio': kIsWeb,
      });
      final screenTracks = displayStream.getVideoTracks();
      if (screenTracks.isEmpty) {
        await displayStream.dispose();
        unawaited(MessengerService.instance.stopScreenShareService());
        return;
      }
      _screenStream = displayStream;
      final screenTrack = screenTracks.first;
      screenTrack.onEnded = () {
        if (_isScreenSharing) {
          _stopScreenShare();
        }
      };

      bool needsRenegotiation = false;
      if (_pc != null) {
        final senders = await _pc!.getSenders();
        bool replaced = false;
        for (final s in senders) {
          if (s.track?.kind == 'video') {
            await s.replaceTrack(screenTrack);
            replaced = true;
            break;
          }
        }
        if (!replaced) {
          await _pc!.addTrack(screenTrack, displayStream);
          needsRenegotiation = true;
        }
      }

      localRenderer.srcObject = displayStream;
      _isScreenSharing = true;
      _isVideo = true;
      _isCameraOff = false;
      _statusLabel = 'Sharing screen';
      notifyListeners();

      if (needsRenegotiation &&
          _pc != null &&
          _activeCallId != null &&
          _peer != null) {
        try {
          final offer = await _pc!.createOffer({
            'offerToReceiveAudio': true,
            'offerToReceiveVideo': true,
          });
          await _pc!.setLocalDescription(offer);
          MessengerService.instance.sendCallRenegotiate(
            callId: _activeCallId!,
            toId: _peer!.cloudexId,
            sdp: {'sdp': offer.sdp, 'type': offer.type},
          );
        } catch (_) {}
      }
    } catch (_) {
      _isScreenSharing = false;
      unawaited(MessengerService.instance.stopScreenShareService());
      notifyListeners();
    }
  }

  Future<void> _stopScreenShare() async {
    try {
      for (final t in _screenStream?.getTracks() ?? const []) {
        await t.stop();
      }
      await _screenStream?.dispose();
    } catch (_) {}
    _screenStream = null;
    _isScreenSharing = false;
    unawaited(MessengerService.instance.stopScreenShareService());

    final camTracks = _localStream?.getVideoTracks() ?? const [];
    if (_pc != null && camTracks.isNotEmpty) {
      try {
        final senders = await _pc!.getSenders();
        for (final s in senders) {
          if (s.track?.kind == 'video') {
            await s.replaceTrack(camTracks.first);
          }
        }
      } catch (_) {}
    }
    localRenderer.srcObject = camTracks.isNotEmpty ? _localStream : null;
    _statusLabel = _state == WebRtcCallState.connected ? 'Connected' : '';
    notifyListeners();
  }

  Future<void> inviteParticipantToCall(ChatPeer guest) async {
    if (_state == WebRtcCallState.idle) return;
    if (!_groupParticipants.any((p) => p.cloudexId == guest.cloudexId)) {
      _groupParticipants.add(guest);
      notifyListeners();
    }
    try {
      await MessengerService.instance.sendTextMessage(
        peer: guest,
        text: '📞 Joining CloudeX Group Call (${_activeCallId ?? 'live'})',
      );
    } catch (_) {}
  }

  void _scheduleDisconnectRecovery() {
    if (_disconnectGraceTimer != null) return;
    _statusLabel = 'Reconnecting...';
    notifyListeners();
    try {
      _pc?.restartIce();
    } catch (_) {}
    _disconnectGraceTimer = Timer(const Duration(seconds: 10), () {
      _disconnectGraceTimer = null;
      if (_state == WebRtcCallState.connected ||
          _state == WebRtcCallState.connecting) {
        final s = _pc?.connectionState;
        if (s != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          endCall(reason: 'ended');
        }
      }
    });
  }

  void _markConnected() {
    if (_state == WebRtcCallState.connected) return;
    _ringTimeoutTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    _disconnectGraceTimer = null;
    _state = WebRtcCallState.connected;
    _statusLabel = 'Connected';
    _durationSec = 0;
    durationNotifier.value = 0;
    _durationTimer?.cancel();
    // Update durationNotifier ONLY so RTCVideoView never rebuilds every second!
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _durationSec++;
      durationNotifier.value = _durationSec;
    });
    unawaited(WakelockPlus.enable().catchError((_) {}));
    unawaited(NativeTelecomService.instance.markConnected());
    notifyListeners();
  }

  void _startStatePolling(String callId) {
    _statePollTimer?.cancel();
    _statePollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_activeCallId != callId || _state == WebRtcCallState.idle) {
        _statePollTimer?.cancel();
        return;
      }
      final stateData = await MessengerService.instance.fetchCallState(callId);
      if (stateData == null) return;
      if (stateData['active'] == false) {
        final r = stateData['status']?.toString() ?? 'ended';
        await _cleanupCall(
          endedLabel: r == 'declined' ? 'Call declined' : 'Call ended',
        );
        return;
      }
      if (_isCaller &&
          !_remoteDescriptionSet &&
          stateData['answer'] is Map) {
        await _applyRemoteAnswer(
          Map<String, dynamic>.from(stateData['answer'] as Map),
          (stateData['calleeIce'] as List<dynamic>? ?? const []),
        );
      }
      final peerIceList = _isCaller
          ? (stateData['calleeIce'] as List<dynamic>? ?? const [])
          : (stateData['callerIce'] as List<dynamic>? ?? const []);
      if (_remoteDescriptionSet) {
        for (final item in peerIceList) {
          if (item is Map) {
            await _addRemoteCandidateMap(Map<String, dynamic>.from(item));
          }
        }
      }
    });
  }

  Future<void> _applyRemoteAnswer(
    Map<String, dynamic> answerMap,
    List<dynamic> calleeIce,
  ) async {
    if (_remoteDescriptionSet || _pc == null) return;
    _ringTimeoutTimer?.cancel();
    _state = WebRtcCallState.connecting;
    _statusLabel = 'Connecting...';
    notifyListeners();

    await _pc!.setRemoteDescription(
      RTCSessionDescription(
        answerMap['sdp']?.toString(),
        answerMap['type']?.toString() ?? 'answer',
      ),
    );
    _remoteDescriptionSet = true;
    for (final c in calleeIce) {
      if (c is Map) {
        await _addRemoteCandidateMap(Map<String, dynamic>.from(c));
      }
    }
    await _flushPendingIce();
  }

  void _handleCallSignal(Map<String, dynamic> data) {
    final type = data['type']?.toString() ?? '';
    final cid = data['callId']?.toString() ?? '';

    if (type == 'call_answered' && cid == _activeCallId) {
      final answer = data['answer'];
      if (answer is Map) {
        _applyRemoteAnswer(
          Map<String, dynamic>.from(answer),
          data['calleeIce'] as List<dynamic>? ?? const [],
        );
      }
    } else if (type == 'call_ice' && cid == _activeCallId) {
      final cand = data['candidate'];
      final fromId = data['fromId']?.toString() ?? '';
      final myId = AccountService.instance.account.cloudexId;
      if (cand is Map && fromId != myId) {
        _addRemoteCandidateMap(Map<String, dynamic>.from(cand));
      }
    } else if (type == 'call_renegotiate' && cid == _activeCallId) {
      final sdpMap = data['sdp'];
      final fromId = data['fromId']?.toString() ?? '';
      final myId = AccountService.instance.account.cloudexId;
      if (sdpMap is Map && fromId != myId && _pc != null) {
        unawaited(_handleRenegotiate(Map<String, dynamic>.from(sdpMap), fromId));
      }
    } else if (type == 'call_ended' && cid == _activeCallId) {
      final reason = data['reason']?.toString() ?? 'ended';
      _cleanupCall(
        endedLabel: reason == 'declined' ? 'Call declined' : 'Call ended',
      );
    }
  }

  Future<void> _handleRenegotiate(
    Map<String, dynamic> sdpMap,
    String fromId,
  ) async {
    if (_pc == null || _activeCallId == null) return;
    final sdpType = sdpMap['type']?.toString() ?? '';
    final sdpStr = sdpMap['sdp']?.toString() ?? '';
    if (sdpStr.isEmpty) return;
    try {
      await _pc!.setRemoteDescription(RTCSessionDescription(sdpStr, sdpType));
      if (sdpType == 'offer') {
        final answer = await _pc!.createAnswer();
        await _pc!.setLocalDescription(answer);
        MessengerService.instance.sendCallRenegotiate(
          callId: _activeCallId!,
          toId: fromId,
          sdp: {'sdp': answer.sdp, 'type': answer.type},
        );
        if (!_isVideo) {
          _isVideo = true;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _addRemoteCandidateMap(Map<String, dynamic> raw) async {
    final candStr = raw['candidate']?.toString();
    if (candStr == null || candStr.isEmpty) return;
    if (!_appliedIceKeys.add(candStr)) return;

    final candidate = RTCIceCandidate(
      candStr,
      raw['sdpMid']?.toString(),
      (raw['sdpMLineIndex'] as num?)?.toInt(),
    );
    if (_remoteDescriptionSet && _pc != null) {
      try {
        await _pc!.addCandidate(candidate);
      } catch (_) {}
    } else {
      _pendingRemoteIce.add(candidate);
    }
  }

  Future<void> _flushPendingIce() async {
    if (_pc == null || !_remoteDescriptionSet) return;
    final copy = List<RTCIceCandidate>.from(_pendingRemoteIce);
    _pendingRemoteIce.clear();
    for (final c in copy) {
      try {
        await _pc!.addCandidate(c);
      } catch (_) {}
    }
  }

  Future<void> _cleanupCall({String endedLabel = 'Call ended'}) async {
    _durationTimer?.cancel();
    _statePollTimer?.cancel();
    _ringTimeoutTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    _disconnectGraceTimer = null;
    _remoteDescriptionSet = false;
    _pendingRemoteIce.clear();
    _appliedIceKeys.clear();
    unawaited(WakelockPlus.disable().catchError((_) {}));
    unawaited(MessengerService.instance.stopScreenShareService());

    try {
      for (final track in _localStream?.getTracks() ?? const []) {
        await track.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      for (final track in _screenStream?.getTracks() ?? const []) {
        await track.stop();
      }
      await _screenStream?.dispose();
    } catch (_) {}
    _screenStream = null;
    _isScreenSharing = false;
    _groupParticipants.clear();

    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;

    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {}

    final hadActiveCall = _activeCallId != null;
    _activeCallId = null;

    if (hadActiveCall) {
      unawaited(NativeTelecomService.instance.markDisconnected());
      _state = WebRtcCallState.ended;
      _statusLabel = endedLabel;
      notifyListeners();
      await Future.delayed(const Duration(milliseconds: 1200));
    }

    _state = WebRtcCallState.idle;
    _peer = null;
    _durationSec = 0;
    _statusLabel = '';
    notifyListeners();
  }

  @override
  void dispose() {
    _signalSub?.cancel();
    _durationTimer?.cancel();
    _statePollTimer?.cancel();
    _ringTimeoutTimer?.cancel();
    super.dispose();
  }
}
