import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class UmpPart {
  final int type;
  final Uint8List data;
  const UmpPart({required this.type, required this.data});
}

class ProtoField {
  final int fn;
  final int wt;
  final int val;
  final Uint8List? bytes;
  const ProtoField({
    required this.fn,
    required this.wt,
    this.val = 0,
    this.bytes,
  });
}

class SabrMediaHeader {
  final int headerId;
  final String videoId;
  final int itag;
  final int lmt;
  final bool isInitSeg;
  final int seq;
  final int startMs;
  final int durationMs;

  const SabrMediaHeader({
    required this.headerId,
    required this.videoId,
    required this.itag,
    required this.lmt,
    required this.isInitSeg,
    required this.seq,
    required this.startMs,
    required this.durationMs,
  });
}

class _SabrSegment {
  final SabrMediaHeader header;
  final Uint8List data;
  const _SabrSegment({required this.header, required this.data});
}

class _SabrTrackState {
  int lmt;
  bool hasInit = false;
  int? minSeq;
  int? minStartMs;
  int maxSeq = 0;
  int maxEndMs = 0;
  int totalSegs = 0;
  bool done = false;
  final bool isAudio;

  _SabrTrackState({required this.lmt, required this.isAudio});
}

class SabrDownloadResult {
  final File? videoFile;
  final File? audioFile;
  final int videoBytes;
  final int audioBytes;
  final int videoItag;
  final int audioItag;

  const SabrDownloadResult({
    required this.videoFile,
    required this.audioFile,
    required this.videoBytes,
    required this.audioBytes,
    required this.videoItag,
    required this.audioItag,
  });
}

/// Pure-Dart YouTube SABR (Server Adaptive Bitrate) UMP downloader.
/// Replays a WebView-captured BotGuard PO-Token + ClientAbrState protobuf
/// against `googlevideo.com/videoplayback?sabr=1` so full-length HD video
/// and AAC audio download completely without hitting the anonymous HTTP 403 wall.
class SabrYouTubeDownloader {
  SabrYouTubeDownloader._();

  static const Set<int> audioItags = {139, 140, 141, 249, 250, 251};

  /// Decodes Google's UMP prefix-coded varint at [pos], returning `(value, nextPos)`.
  static (int?, int) readUmpVarint(Uint8List buf, int pos) {
    if (pos >= buf.length) return (null, pos);
    final b0 = buf[pos];
    if ((b0 & 0x80) == 0) return (b0, pos + 1);
    if ((b0 & 0xc0) == 0x80) {
      if (pos + 2 > buf.length) return (null, pos);
      return ((b0 & 0x3f) + (buf[pos + 1] << 6), pos + 2);
    }
    if ((b0 & 0xe0) == 0xc0) {
      if (pos + 3 > buf.length) return (null, pos);
      return (
        (b0 & 0x1f) + (buf[pos + 1] << 5) + (buf[pos + 2] << 13),
        pos + 3,
      );
    }
    if ((b0 & 0xf0) == 0xe0) {
      if (pos + 4 > buf.length) return (null, pos);
      return (
        (b0 & 0x0f) +
            (buf[pos + 1] << 4) +
            (buf[pos + 2] << 12) +
            (buf[pos + 3] << 20),
        pos + 4,
      );
    }
    if (pos + 5 > buf.length) return (null, pos);
    final v = buf[pos + 1] |
        (buf[pos + 2] << 8) |
        (buf[pos + 3] << 16) |
        (buf[pos + 4] << 24);
    return (v, pos + 5);
  }

  /// Parses a UMP binary response frame into ordered [UmpPart] entries.
  static List<UmpPart> parseUmpParts(Uint8List buf) {
    final parts = <UmpPart>[];
    int pos = 0;
    while (pos < buf.length) {
      final (type, p1) = readUmpVarint(buf, pos);
      if (type == null) break;
      final (size, p2) = readUmpVarint(buf, p1);
      if (size == null || size < 0 || p2 + size > buf.length) break;
      parts.add(UmpPart(
        type: type,
        data: Uint8List.sublistView(buf, p2, p2 + size),
      ));
      pos = p2 + size;
    }
    return parts;
  }

  /// Reads top-level wire fields from a protobuf message.
  static List<ProtoField> readProtoFields(Uint8List buf) {
    final out = <ProtoField>[];
    int i = 0;

    int readVarint() {
      int v = 0;
      int s = 0;
      while (i < buf.length) {
        final b = buf[i++];
        v |= (b & 0x7f) << s;
        if ((b & 0x80) == 0) return v;
        s += 7;
      }
      return 0;
    }

    while (i < buf.length) {
      final tag = readVarint();
      final fn = tag >> 3;
      final wt = tag & 7;
      if (fn <= 0) break;
      if (wt == 0) {
        out.add(ProtoField(fn: fn, wt: wt, val: readVarint()));
      } else if (wt == 1) {
        if (i + 8 > buf.length) break;
        out.add(ProtoField(
          fn: fn,
          wt: wt,
          bytes: Uint8List.sublistView(buf, i, i + 8),
        ));
        i += 8;
      } else if (wt == 5) {
        if (i + 4 > buf.length) break;
        out.add(ProtoField(
          fn: fn,
          wt: wt,
          bytes: Uint8List.sublistView(buf, i, i + 4),
        ));
        i += 4;
      } else if (wt == 2) {
        final len = readVarint();
        if (len < 0 || i + len > buf.length) break;
        out.add(ProtoField(
          fn: fn,
          wt: wt,
          bytes: Uint8List.sublistView(buf, i, i + len),
        ));
        i += len;
      } else {
        break;
      }
    }
    return out;
  }

  static Uint8List encodeVarint(int value) {
    var v = value;
    final out = BytesBuilder(copy: false);
    // Use unsigned right shift (`>>>`) so large 64-bit timestamps/lmts work cleanly.
    while (v.toUnsigned(64) >= 0x80) {
      out.addByte((v & 0x7f) | 0x80);
      v = v >>> 7;
    }
    out.addByte(v & 0x7f);
    return out.toBytes();
  }

  static Uint8List pbVarint(int fn, int val) {
    final bb = BytesBuilder(copy: false);
    bb.add(encodeVarint((fn << 3) | 0));
    bb.add(encodeVarint(val));
    return bb.toBytes();
  }

  static Uint8List pbBytes(int fn, Uint8List data) {
    final bb = BytesBuilder(copy: false);
    bb.add(encodeVarint((fn << 3) | 2));
    bb.add(encodeVarint(data.length));
    bb.add(data);
    return bb.toBytes();
  }

  static Uint8List encodeFormatId(int itag, int lmt) {
    final bb = BytesBuilder(copy: false);
    bb.add(pbVarint(1, itag));
    if (lmt > 0) bb.add(pbVarint(2, lmt));
    bb.add(pbBytes(3, Uint8List(0)));
    return bb.toBytes();
  }

  static Uint8List encodeBufferedRange(
    int itag,
    int lmt,
    int startMs,
    int durationMs,
    int startSeg,
    int endSeg,
  ) {
    final sMs = startMs < 0 ? 0 : startMs;
    final dMs = durationMs < 0 ? 0 : durationMs;
    final timeRange = BytesBuilder(copy: false)
      ..add(pbVarint(1, sMs))
      ..add(pbVarint(2, dMs))
      ..add(pbVarint(3, 1000));

    final bb = BytesBuilder(copy: false)
      ..add(pbBytes(1, encodeFormatId(itag, lmt)))
      ..add(pbVarint(2, sMs))
      ..add(pbVarint(3, dMs))
      ..add(pbVarint(4, startSeg))
      ..add(pbVarint(5, endSeg))
      ..add(pbBytes(6, timeRange.toBytes()));
    return bb.toBytes();
  }

  static SabrMediaHeader decodeMediaHeader(Uint8List buf) {
    final fields = readProtoFields(buf);
    int? getV(int n) {
      for (final f in fields) {
        if (f.fn == n && f.wt == 0) return f.val;
      }
      return null;
    }

    Uint8List? getB(int n) {
      for (final f in fields) {
        if (f.fn == n && f.wt == 2) return f.bytes;
      }
      return null;
    }

    int ts = 1000;
    int? trStart;
    int? trDur;
    final tr = getB(15);
    if (tr != null) {
      final trf = readProtoFields(tr);
      for (final f in trf) {
        if (f.fn == 1 && f.wt == 0) trStart = f.val;
        if (f.fn == 2 && f.wt == 0) trDur = f.val;
        if (f.fn == 3 && f.wt == 0 && f.val > 0) ts = f.val;
      }
    }

    final vidBytes = getB(2);
    return SabrMediaHeader(
      headerId: getV(1) ?? 0,
      videoId: vidBytes != null ? utf8.decode(vidBytes, allowMalformed: true) : '',
      itag: getV(3) ?? 0,
      lmt: getV(4) ?? 0,
      isInitSeg: (getV(8) ?? 0) == 1,
      seq: getV(9) ?? 0,
      startMs: trStart != null ? ((trStart * 1000) / ts).round() : (getV(11) ?? 0),
      durationMs: trDur != null ? ((trDur * 1000) / ts).round() : (getV(12) ?? 0),
    );
  }

  /// Returns the byte length of `StreamerContext.poToken` (`f19.f2`) inside a SABR request body.
  static int extractSabrPoTokenLength(Uint8List reqBytes) {
    final top = readProtoFields(reqBytes);
    for (final f in top) {
      if (f.fn == 19 && f.bytes != null) {
        final sc = readProtoFields(f.bytes!);
        for (final sf in sc) {
          if (sf.fn == 2 && sf.bytes != null) return sf.bytes!.length;
        }
      }
    }
    return 0;
  }

  /// Downloads complete video + audio streams using a captured SABR request & URL.
  static Future<SabrDownloadResult> downloadSabrStreams({
    required http.Client client,
    required String sabrUrl,
    required String sabrPostBase64,
    required String videoId,
    required int durationSec,
    required int videoItag,
    required int videoLmt,
    required int audioItag,
    required int audioLmt,
    required int expectedVideoBytes,
    required int expectedAudioBytes,
    required String userAgent,
    String cookie = '',
    File? outputVideoFile,
    File? outputAudioFile,
    Uint8List? fallbackVideoInitBytes,
    Uint8List? fallbackAudioInitBytes,
    void Function(int downloaded, int total)? onProgress,
  }) async {
    final templateBuf = base64Decode(sabrPostBase64);
    final top = readProtoFields(templateBuf);
    final f1Raw = top.firstWhere((x) => x.fn == 1 && x.bytes != null).bytes!;
    final f1Fields = readProtoFields(f1Raw);
    final ustreamerBuf =
        top.firstWhere((x) => x.fn == 5 && x.bytes != null).bytes!;
    final f19Raw = top.firstWhere((x) => x.fn == 19 && x.bytes != null).bytes!;
    final f19Fields = readProtoFields(f19Raw);
    final clientInfoBuf =
        f19Fields.firstWhere((x) => x.fn == 1 && x.bytes != null).bytes!;
    final poTokenRawBuf =
        f19Fields.firstWhere((x) => x.fn == 2 && x.bytes != null).bytes!;

    Uint8List? playbackCookieBuf;
    final sabrContexts = <int, Uint8List>{};
    for (final x in f19Fields) {
      if (x.fn == 5 && x.bytes != null) {
        final sf = readProtoFields(x.bytes!);
        for (final y in sf) {
          if (y.fn == 1 && y.wt == 0) {
            sabrContexts[y.val] = x.bytes!;
            break;
          }
        }
      }
    }
    final extraF19 = f19Fields
        .where((x) => x.fn != 1 && x.fn != 2 && x.fn != 3 && x.fn != 5)
        .toList();

    final wantVideo = outputVideoFile != null && videoItag > 0;
    final wantAudio = outputAudioFile != null && audioItag > 0;
    final totalExpected =
        (wantVideo ? expectedVideoBytes : 0) + (wantAudio ? expectedAudioBytes : 0);

    final segMaps = <int, Map<String, _SabrSegment>>{};
    final trackState = <int, _SabrTrackState>{};
    var activeUrl = sabrUrl;
    int nextSrn = 1;
    int downloadedSum = 0;

    for (int round = 0; round < 90; round++) {
      final hasTracks = trackState.isNotEmpty;
      final vDone = !wantVideo || (trackState[videoItag]?.done ?? false);
      final aDone = !wantAudio || (trackState[audioItag]?.done ?? false);
      if (hasTracks && vDone && aDone) break;

      int playerTimeMs = 0;
      final undoneTimes = trackState.values
          .where((s) => !s.done)
          .map((s) => s.maxEndMs)
          .toList();
      if (undoneTimes.isNotEmpty) {
        playerTimeMs = undoneTimes.reduce((a, b) => a < b ? a : b);
      }

      final abrBb = BytesBuilder(copy: false);
      bool has23 = false;
      bool has28 = false;
      for (final fld in f1Fields) {
        if (fld.fn == 23) {
          abrBb.add(pbVarint(23, 25000000));
          has23 = true;
        } else if (fld.fn == 28) {
          abrBb.add(pbVarint(28, playerTimeMs));
          has28 = true;
        } else if (fld.fn == 34) {
          // enabledTrackTypesBitfield: 0 = audio+video, 1 = audio-only
          abrBb.add(pbVarint(34, wantVideo ? 0 : 1));
        } else if (fld.wt == 0) {
          abrBb.add(pbVarint(fld.fn, fld.val));
        } else if (fld.wt == 2 && fld.bytes != null) {
          abrBb.add(pbBytes(fld.fn, fld.bytes!));
        }
      }
      if (!has23) abrBb.add(pbVarint(23, 25000000));
      if (!has28) abrBb.add(pbVarint(28, playerTimeMs));

      final reqBb = BytesBuilder(copy: false);
      reqBb.add(pbBytes(1, abrBb.toBytes()));

      final activeItags = trackState.isNotEmpty
          ? trackState.keys.toList()
          : [
              if (wantVideo) videoItag,
              if (wantAudio) audioItag,
            ];
      for (final it in activeItags) {
        final st = trackState[it];
        final isAud = audioItags.contains(it);
        final fallbackLmt = isAud ? audioLmt : videoLmt;
        final lmt = (st != null && st.lmt > 0) ? st.lmt : fallbackLmt;
        if (st == null || !st.done) {
          reqBb.add(pbBytes(2, encodeFormatId(it, lmt)));
        }
        if (st != null && st.maxSeq > 0) {
          final startSeq = st.hasInit ? 0 : (st.minSeq ?? 1);
          reqBb.add(pbBytes(
            3,
            encodeBufferedRange(
              it,
              lmt,
              st.minStartMs ?? 0,
              st.maxEndMs - (st.minStartMs ?? 0),
              startSeq,
              st.maxSeq,
            ),
          ));
        }
      }

      if (wantAudio && !(trackState[audioItag]?.done ?? false)) {
        reqBb.add(pbBytes(4, encodeFormatId(audioItag, audioLmt)));
      }
      reqBb.add(pbBytes(5, ustreamerBuf));
      if (wantVideo && !(trackState[videoItag]?.done ?? false)) {
        reqBb.add(pbBytes(6, encodeFormatId(videoItag, videoLmt)));
      }

      final scBb = BytesBuilder(copy: false)
        ..add(pbBytes(1, clientInfoBuf))
        ..add(pbBytes(2, poTokenRawBuf));
      if (playbackCookieBuf != null) {
        scBb.add(pbBytes(3, playbackCookieBuf));
      }
      for (final ctx in sabrContexts.values) {
        scBb.add(pbBytes(5, ctx));
      }
      for (final ex in extraF19) {
        if (ex.wt == 0) {
          scBb.add(pbVarint(ex.fn, ex.val));
        } else if (ex.wt == 2 && ex.bytes != null) {
          scBb.add(pbBytes(ex.fn, ex.bytes!));
        }
      }
      reqBb.add(pbBytes(19, scBb.toBytes()));

      final uri = Uri.parse(activeUrl);
      final params = Map<String, String>.from(uri.queryParameters);
      params['rn'] = '${nextSrn++}';
      final reqUri = uri.replace(queryParameters: params);

      final req = http.Request('POST', reqUri);
      req.headers['User-Agent'] = userAgent;
      req.headers['Origin'] = 'https://m.youtube.com';
      req.headers['Referer'] = 'https://m.youtube.com/';
      req.headers['Content-Type'] = 'application/x-protobuf';
      if (cookie.isNotEmpty) req.headers['Cookie'] = cookie;
      req.bodyBytes = reqBb.toBytes();

      final streamed = await client.send(req).timeout(const Duration(seconds: 35));
      final respBytes = await streamed.stream.toBytes();
      if (streamed.statusCode != 200) {
        throw Exception('SABR HTTP ${streamed.statusCode}');
      }

      final parts = parseUmpParts(respBytes);
      final headersById = <int, SabrMediaHeader>{};
      final mediaChunks = <int, BytesBuilder>{};
      int newSegs = 0;

      for (final p in parts) {
        if (p.type == 20) {
          final hdr = decodeMediaHeader(p.data);
          headersById[hdr.headerId] = hdr;
          mediaChunks[hdr.headerId] = BytesBuilder(copy: false);
        } else if (p.type == 21) {
          final (hdrId, off) = readUmpVarint(p.data, 0);
          if (hdrId != null) {
            mediaChunks
                .putIfAbsent(hdrId, () => BytesBuilder(copy: false))
                .add(Uint8List.sublistView(p.data, off));
          }
        } else if (p.type == 22) {
          final (hdrId, _) = readUmpVarint(p.data, 0);
          final hdr = hdrId != null ? headersById[hdrId] : null;
          final data = hdrId != null ? mediaChunks[hdrId]?.toBytes() : null;
          if (hdr != null &&
              data != null &&
              data.isNotEmpty &&
              (hdr.videoId.isEmpty || hdr.videoId == videoId)) {
            final sm = segMaps.putIfAbsent(hdr.itag, () => <String, _SabrSegment>{});
            final st = trackState.putIfAbsent(
              hdr.itag,
              () => _SabrTrackState(
                lmt: hdr.lmt,
                isAudio: audioItags.contains(hdr.itag),
              ),
            );
            final key = hdr.isInitSeg ? '0:init' : '${hdr.seq}:seg';
            if (!sm.containsKey(key)) {
              sm[key] = _SabrSegment(header: hdr, data: data);
              newSegs++;
              downloadedSum += data.length;
              onProgress?.call(
                downloadedSum,
                totalExpected > downloadedSum ? totalExpected : downloadedSum,
              );
              if (hdr.isInitSeg) {
                st.hasInit = true;
              } else {
                if (st.minSeq == null || hdr.seq < st.minSeq!) {
                  st.minSeq = hdr.seq;
                }
                if (st.minStartMs == null || hdr.startMs < st.minStartMs!) {
                  st.minStartMs = hdr.startMs;
                }
                if (hdr.seq > st.maxSeq) st.maxSeq = hdr.seq;
                final endMs = hdr.startMs + hdr.durationMs;
                if (endMs > st.maxEndMs) st.maxEndMs = endMs;
                if (durationSec > 0 && endMs >= (durationSec * 1000) - 800) {
                  st.done = true;
                }
              }
            }
          }
        } else if (p.type == 35) {
          for (final f in readProtoFields(p.data)) {
            if (f.fn == 7 && f.bytes != null) {
              playbackCookieBuf = f.bytes;
            }
          }
        } else if (p.type == 42) {
          int fidItag = 0;
          int totalSegs = 0;
          for (final f in readProtoFields(p.data)) {
            if (f.fn == 2 && f.bytes != null) {
              for (final y in readProtoFields(f.bytes!)) {
                if (y.fn == 1 && y.wt == 0) fidItag = y.val;
              }
            } else if (f.fn == 6 && f.wt == 0) {
              totalSegs = f.val;
            }
          }
          if (fidItag > 0 && totalSegs > 0) {
            final st = trackState.putIfAbsent(
              fidItag,
              () => _SabrTrackState(
                lmt: 0,
                isAudio: audioItags.contains(fidItag),
              ),
            );
            st.totalSegs = totalSegs;
          }
        } else if (p.type == 43) {
          for (final f in readProtoFields(p.data)) {
            if (f.fn == 1 && f.bytes != null) {
              final nextUrl = utf8.decode(f.bytes!, allowMalformed: true).trim();
              if (nextUrl.startsWith('http')) activeUrl = nextUrl;
            }
          }
        } else if (p.type == 57) {
          int? t;
          Uint8List? val;
          for (final f in readProtoFields(p.data)) {
            if (f.fn == 1 && f.wt == 0) t = f.val;
            if (f.fn == 3 && f.bytes != null) val = f.bytes;
          }
          if (t != null && val != null) {
            final bb = BytesBuilder(copy: false)
              ..add(pbVarint(1, t))
              ..add(pbBytes(2, val));
            sabrContexts[t] = bb.toBytes();
          }
        }
      }

      for (final st in trackState.values) {
        if (st.totalSegs > 0 && st.maxSeq >= st.totalSegs) st.done = true;
      }

      if (newSegs == 0 && round > 3) {
        debugPrint('[SABR] Stopping early at round $round (no new segments).');
        break;
      }
    }

    int writtenVideoBytes = 0;
    int writtenAudioBytes = 0;
    int chosenVideoItag = 0;
    int chosenAudioItag = 0;

    Future<int> writeTrackFile(
      int preferredItag,
      bool isAudio,
      File outFile,
      Uint8List? fallbackInit,
    ) async {
      Map<String, _SabrSegment>? sm = segMaps[preferredItag];
      int actualItag = preferredItag;
      if (sm == null || sm.isEmpty) {
        for (final entry in segMaps.entries) {
          if (audioItags.contains(entry.key) == isAudio && entry.value.isNotEmpty) {
            sm = entry.value;
            actualItag = entry.key;
            break;
          }
        }
      }
      if (sm == null || sm.isEmpty) return 0;

      if (isAudio) {
        chosenAudioItag = actualItag;
      } else {
        chosenVideoItag = actualItag;
      }

      final entries = sm.entries.toList()
        ..sort((a, b) {
          if (a.key == '0:init') return -1;
          if (b.key == '0:init') return 1;
          return a.value.header.seq.compareTo(b.value.header.seq);
        });

      final raf = await outFile.open(mode: FileMode.write);
      int total = 0;
      try {
        if (!sm.containsKey('0:init') && fallbackInit != null && fallbackInit.isNotEmpty) {
          raf.writeFromSync(fallbackInit);
          total += fallbackInit.length;
        }
        for (final e in entries) {
          raf.writeFromSync(e.value.data);
          total += e.value.data.length;
        }
        raf.flushSync();
      } finally {
        await raf.close();
      }
      return total;
    }

    if (wantVideo) {
      writtenVideoBytes = await writeTrackFile(
        videoItag,
        false,
        outputVideoFile,
        fallbackVideoInitBytes,
      );
    }
    if (wantAudio) {
      writtenAudioBytes = await writeTrackFile(
        audioItag,
        true,
        outputAudioFile,
        fallbackAudioInitBytes,
      );
    }

    return SabrDownloadResult(
      videoFile: writtenVideoBytes > 0 ? outputVideoFile : null,
      audioFile: writtenAudioBytes > 0 ? outputAudioFile : null,
      videoBytes: writtenVideoBytes,
      audioBytes: writtenAudioBytes,
      videoItag: chosenVideoItag,
      audioItag: chosenAudioItag,
    );
  }
}
