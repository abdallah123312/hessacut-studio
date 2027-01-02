import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';

class NativeBridge {
  static const MethodChannel _channel = MethodChannel('hessacut/engine');
  static const EventChannel _events = EventChannel('hessacut/events');

  static Stream<Map<String, dynamic>>? _eventStream;

  static Stream<Map<String, dynamic>> get events {
    _eventStream ??= _events
        .receiveBroadcastStream()
        .map((e) => Map<String, dynamic>.from(e as Map));
    return _eventStream!;
  }

  static Future<Map<String, dynamic>?> pickVideo() async {
    final res = await _channel.invokeMethod<Map>('pickVideo');
    if (res == null) return null;
    return Map<String, dynamic>.from(res);
  }

  static Future<Map<String, dynamic>?> pickImage() async {
    final res = await _channel.invokeMethod<Map>('pickImage');
    if (res == null) return null;
    return Map<String, dynamic>.from(res);
  }

  static Future<Map<String, dynamic>?> pickAudio() async {
    final res = await _channel.invokeMethod<Map>('pickAudio');
    if (res == null) return null;
    return Map<String, dynamic>.from(res);
  }

  static Future<Map<String, dynamic>?> pickSrt() async {
    final res = await _channel.invokeMethod<Map>('pickSrt');
    if (res == null) return null;
    return Map<String, dynamic>.from(res);
  }

  static Future<Map<String, dynamic>> getStorageInfo() async {
    final res = await _channel.invokeMethod<Map>('getStorageInfo');
    return Map<String, dynamic>.from(res ?? {});
  }

  static Future<String?> saveSrtText(String title, String content) async {
    return _channel.invokeMethod<String>('saveSrtText', {
      'title': title,
      'content': content,
    });
  }

  static Future<Map<String, dynamic>> inspectVideo(String uri) async {
    final res = await _channel.invokeMethod<Map>('inspectVideo', {'uri': uri});
    return Map<String, dynamic>.from(res ?? {});
  }

  static Future<Map<String, dynamic>> analyzeAudio({
    required String uri,
    int frameMs = 100,
    int waveformBuckets = 360,
  }) async {
    final res = await _channel.invokeMethod<Map>('analyzeAudio', {
      'uri': uri,
      'frameMs': frameMs,
      'waveformBuckets': waveformBuckets,
    });
    return Map<String, dynamic>.from(res ?? {});
  }

  static Future<void> cancelAudioAnalysis() async {
    await _channel.invokeMethod('cancelAudioAnalysis');
  }

  static Future<String?> previewTitleCard({
    required Map<String, dynamic> branding,
    required String kind, // intro | outro
  }) async {
    return _channel.invokeMethod<String>('previewTitleCard', {
      'branding': branding,
      'kind': kind,
    });
  }

  static Future<void> startExport(Map<String, dynamic> payload) async {
    await _channel.invokeMethod('startExport', {
      'payloadJson': jsonEncode(payload),
    });
  }

  static Future<void> cancelExport() async {
    await _channel.invokeMethod('cancelExport');
  }

  static Future<bool> isExportRunning() async {
    return await _channel.invokeMethod<bool>('isExportRunning') ?? false;
  }

  static Future<String?> readStore(String key) async {
    return _channel.invokeMethod<String>('readStore', {'key': key});
  }

  static Future<void> writeStore(String key, String content) async {
    await _channel.invokeMethod('writeStore', {'key': key, 'content': content});
  }

  static Future<void> shareVideo(String uri, String title) async {
    await _channel.invokeMethod('shareVideo', {'uri': uri, 'title': title});
  }

  static Future<void> openVideo(String uri) async {
    await _channel.invokeMethod('openVideo', {'uri': uri});
  }

  static Future<bool> deleteExport(String uri) async {
    return await _channel.invokeMethod<bool>('deleteExport', {'uri': uri}) ??
        false;
  }

  static Future<String?> saveChaptersText(String title, String content) async {
    return _channel.invokeMethod<String>('saveChaptersText', {
      'title': title,
      'content': content,
    });
  }
}
