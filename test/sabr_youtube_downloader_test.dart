import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:cloudex/services/sabr_youtube_downloader.dart';

Uint8List _umpVarint(int v) {
  if (v < 0x80) return Uint8List.fromList([v]);
  if (v < 0x4000) {
    return Uint8List.fromList([0x80 | (v & 0x3f), (v >> 6) & 0xff]);
  }
  return Uint8List.fromList([
    0xc0 | (v & 0x1f),
    (v >> 5) & 0xff,
    (v >> 13) & 0xff,
  ]);
}

Uint8List _umpPart(int type, Uint8List data) {
  final bb = BytesBuilder(copy: false)
    ..add(_umpVarint(type))
    ..add(_umpVarint(data.length))
    ..add(data);
  return bb.toBytes();
}

Uint8List _mediaHeader({
  required int headerId,
  required String videoId,
  required int itag,
  required int lmt,
  required bool isInit,
  required int seq,
  required int startMs,
  required int durationMs,
}) {
  final tr = BytesBuilder(copy: false)
    ..add(SabrYouTubeDownloader.pbVarint(1, startMs))
    ..add(SabrYouTubeDownloader.pbVarint(2, durationMs))
    ..add(SabrYouTubeDownloader.pbVarint(3, 1000));
  final bb = BytesBuilder(copy: false)
    ..add(SabrYouTubeDownloader.pbVarint(1, headerId))
    ..add(SabrYouTubeDownloader.pbBytes(2, Uint8List.fromList(utf8.encode(videoId))))
    ..add(SabrYouTubeDownloader.pbVarint(3, itag))
    ..add(SabrYouTubeDownloader.pbVarint(4, lmt))
    ..add(SabrYouTubeDownloader.pbVarint(8, isInit ? 1 : 0))
    ..add(SabrYouTubeDownloader.pbVarint(9, seq))
    ..add(SabrYouTubeDownloader.pbBytes(15, tr.toBytes()));
  return bb.toBytes();
}

void main() {
  test('UMP varint and MediaHeader decode round-trip cleanly', () {
    final hdrBytes = _mediaHeader(
      headerId: 3,
      videoId: 'jmIBoQ2lbgQ',
      itag: 135,
      lmt: 1791840964606482,
      isInit: false,
      seq: 7,
      startMs: 12000,
      durationMs: 5000,
    );
    final hdr = SabrYouTubeDownloader.decodeMediaHeader(hdrBytes);
    expect(hdr.headerId, 3);
    expect(hdr.videoId, 'jmIBoQ2lbgQ');
    expect(hdr.itag, 135);
    expect(hdr.lmt, 1791840964606482);
    expect(hdr.isInitSeg, false);
    expect(hdr.seq, 7);
    expect(hdr.startMs, 12000);
    expect(hdr.durationMs, 5000);

    final (v1, p1) = SabrYouTubeDownloader.readUmpVarint(_umpVarint(42), 0);
    expect(v1, 42);
    expect(p1, 1);

    final (v2, p2) = SabrYouTubeDownloader.readUmpVarint(_umpVarint(5123), 0);
    expect(v2, 5123);
    expect(p2, 2);
  });

  test('extractSabrPoTokenLength detects StreamerContext.poToken inside SABR body', () {
    final pot = Uint8List.fromList(List.generate(88, (i) => i & 0xff));
    final sc = BytesBuilder(copy: false)
      ..add(SabrYouTubeDownloader.pbBytes(1, Uint8List.fromList([1, 2, 3])))
      ..add(SabrYouTubeDownloader.pbBytes(2, pot));
    final req = BytesBuilder(copy: false)
      ..add(SabrYouTubeDownloader.pbBytes(1, Uint8List.fromList([8, 1])))
      ..add(SabrYouTubeDownloader.pbBytes(19, sc.toBytes()));
    expect(SabrYouTubeDownloader.extractSabrPoTokenLength(req.toBytes()), 88);
  });

  test('downloadSabrStreams assembles multi-round MP4 + M4A in sequence order', () async {
    final pot = Uint8List.fromList(List.generate(64, (i) => i + 1));
    final sc = BytesBuilder(copy: false)
      ..add(SabrYouTubeDownloader.pbBytes(1, Uint8List.fromList([10, 2, 101, 110])))
      ..add(SabrYouTubeDownloader.pbBytes(2, pot));
    final f1 = BytesBuilder(copy: false)
      ..add(SabrYouTubeDownloader.pbVarint(23, 100000))
      ..add(SabrYouTubeDownloader.pbVarint(28, 0))
      ..add(SabrYouTubeDownloader.pbVarint(34, 0));
    final templateReq = BytesBuilder(copy: false)
      ..add(SabrYouTubeDownloader.pbBytes(1, f1.toBytes()))
      ..add(SabrYouTubeDownloader.pbBytes(5, Uint8List.fromList([1, 2, 3, 4])))
      ..add(SabrYouTubeDownloader.pbBytes(19, sc.toBytes()));

    int round = 0;
    final mockClient = MockClient((request) async {
      round++;
      final frame = BytesBuilder(copy: false);
      if (round == 1) {
        // Init + seq 1 for video 135 & audio 140 + FormatInitializationMetadata (totalSegs=2)
        final init135 = Uint8List.fromList([0, 0, 0, 8, 0x66, 0x74, 0x79, 0x70]);
        final seg1_135 = Uint8List.fromList([1, 1, 1, 1]);
        final init140 = Uint8List.fromList([0, 0, 0, 8, 0x66, 0x74, 0x79, 0x70]);
        final seg1_140 = Uint8List.fromList([2, 2, 2]);

        frame.add(_umpPart(20, _mediaHeader(headerId: 0, videoId: 'vid1', itag: 135, lmt: 10, isInit: true, seq: 0, startMs: 0, durationMs: 0)));
        frame.add(_umpPart(21, Uint8List.fromList([0, ...init135])));
        frame.add(_umpPart(22, Uint8List.fromList([0])));

        frame.add(_umpPart(20, _mediaHeader(headerId: 1, videoId: 'vid1', itag: 135, lmt: 10, isInit: false, seq: 1, startMs: 0, durationMs: 5000)));
        frame.add(_umpPart(21, Uint8List.fromList([1, ...seg1_135])));
        frame.add(_umpPart(22, Uint8List.fromList([1])));

        frame.add(_umpPart(20, _mediaHeader(headerId: 2, videoId: 'vid1', itag: 140, lmt: 20, isInit: true, seq: 0, startMs: 0, durationMs: 0)));
        frame.add(_umpPart(21, Uint8List.fromList([2, ...init140])));
        frame.add(_umpPart(22, Uint8List.fromList([2])));

        frame.add(_umpPart(20, _mediaHeader(headerId: 3, videoId: 'vid1', itag: 140, lmt: 20, isInit: false, seq: 1, startMs: 0, durationMs: 5000)));
        frame.add(_umpPart(21, Uint8List.fromList([3, ...seg1_140])));
        frame.add(_umpPart(22, Uint8List.fromList([3])));
      } else {
        // Seq 2 completes both tracks (endMs = 10000 >= durationSec*1000 - 800)
        frame.add(_umpPart(20, _mediaHeader(headerId: 0, videoId: 'vid1', itag: 135, lmt: 10, isInit: false, seq: 2, startMs: 5000, durationMs: 5000)));
        frame.add(_umpPart(21, Uint8List.fromList([0, 9, 9])));
        frame.add(_umpPart(22, Uint8List.fromList([0])));

        frame.add(_umpPart(20, _mediaHeader(headerId: 1, videoId: 'vid1', itag: 140, lmt: 20, isInit: false, seq: 2, startMs: 5000, durationMs: 5000)));
        frame.add(_umpPart(21, Uint8List.fromList([1, 8, 8])));
        frame.add(_umpPart(22, Uint8List.fromList([1])));
      }
      return http.Response.bytes(frame.toBytes(), 200);
    });

    final tmp = await Directory.systemTemp.createTemp('sabr_unit_');
    try {
      final vFile = File('${tmp.path}${Platform.pathSeparator}v.mp4');
      final aFile = File('${tmp.path}${Platform.pathSeparator}a.m4a');
      final res = await SabrYouTubeDownloader.downloadSabrStreams(
        client: mockClient,
        sabrUrl: 'https://rr1.googlevideo.com/videoplayback?sabr=1',
        sabrPostBase64: base64Encode(templateReq.toBytes()),
        videoId: 'vid1',
        durationSec: 10,
        videoItag: 135,
        videoLmt: 10,
        audioItag: 140,
        audioLmt: 20,
        expectedVideoBytes: 14,
        expectedAudioBytes: 13,
        userAgent: 'TestUA',
        outputVideoFile: vFile,
        outputAudioFile: aFile,
      );
      expect(round, 2);
      expect(res.videoBytes, 14);
      expect(res.audioBytes, 13);
      expect(await vFile.readAsBytes(), [0, 0, 0, 8, 0x66, 0x74, 0x79, 0x70, 1, 1, 1, 1, 9, 9]);
      expect(await aFile.readAsBytes(), [0, 0, 0, 8, 0x66, 0x74, 0x79, 0x70, 2, 2, 2, 8, 8]);
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
