import 'dart:async';
import 'dart:convert';

import 'package:diapason/services/tag_editor/replaygain.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _serviceName = "diapason-tagger";

/// Where the tag writer of a Subsonic source's Diapason Sidecar answers, if one is set up.
class TaggerSettings {
  const TaggerSettings({this.url = "", this.token = ""});

  final String url;
  final String token;

  bool get isConfigured => url.trim().isNotEmpty && token.trim().isNotEmpty;

  static String _key(String sourceId, String what) => "tagger_${what}_$sourceId";

  static Future<TaggerSettings> load(String sourceId) async {
    final prefs = await SharedPreferences.getInstance();
    return TaggerSettings(
      url: prefs.getString(_key(sourceId, "url")) ?? "",
      token: prefs.getString(_key(sourceId, "token")) ?? "",
    );
  }

  Future<void> save(String sourceId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(sourceId, "url"), url.trim());
    await prefs.setString(_key(sourceId, "token"), token.trim());
  }
}

class TaggerException implements Exception {
  const TaggerException(this.message);

  final String message;

  @override
  String toString() => message;
}

class TaggerClient {
  TaggerClient(this.settings, {http.Client? client}) : _http = client ?? http.Client();

  final TaggerSettings settings;
  final http.Client _http;

  Uri _url(String endpoint) {
    var base = settings.url.trim();
    if (!base.contains("://")) base = "http://$base";
    final uri = Uri.parse(base);
    return uri.replace(pathSegments: [...uri.pathSegments.where((s) => s.isNotEmpty), "api", "v1", "tagger", endpoint]);
  }

  Future<Map<String, dynamic>> _call(
    String endpoint, [
    Map<String, dynamic>? body,
    // Searching a large library for a file can take a while.
    Duration timeout = const Duration(seconds: 90),
  ]) async {
    final headers = {"Authorization": "Bearer ${settings.token.trim()}"};
    final http.Response response;
    try {
      response = body == null
          ? await _http.get(_url(endpoint), headers: headers).timeout(const Duration(seconds: 10))
          : await _http
                .post(_url(endpoint), headers: {...headers, "Content-Type": "application/json"}, body: jsonEncode(body))
                .timeout(timeout);
    } on Exception catch (e) {
      throw TaggerException("The tagger can't be reached: $e");
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, dynamic>) {
      throw TaggerException("That address doesn't answer like a Diapason Sidecar tagger (HTTP ${response.statusCode})");
    }
    if (response.statusCode != 200) throw TaggerException("${decoded["error"] ?? "HTTP ${response.statusCode}"}");
    return decoded;
  }

  /// Checks the address and token; returns whether the tagger is read-only.
  Future<bool> check() async {
    final health = await _call("health");
    if (health["service"] != _serviceName) throw const TaggerException("That is not a Diapason Sidecar tagger");
    return health["readOnly"] == true;
  }

  Future<Map<String, dynamic>> read(Map<String, dynamic> song) => _call("read", {"song": song});

  Future<Map<String, dynamic>> write({
    required String ref,
    required String version,
    required Map<String, List<String>> tags,
    Map<String, dynamic>? cover,
  }) => _call("write", {"ref": ref, "version": version, "fields": tags.keys.toList(), "tags": tags, "cover": ?cover});

  /// Loudness of files, which the sidecar measures without changing them.
  Future<ReplayGainResult> replayGain(List<String> refs, {required bool album}) async {
    // Decoding a whole album takes a while.
    final answer = await _call("replaygain", {"refs": refs, "album": album}, const Duration(minutes: 5));
    Loudness? read(Object? json) => json is Map<String, dynamic> ? Loudness.fromJson(json) : null;
    return ReplayGainResult([for (final track in answer["tracks"] as List) read(track)], read(answer["album"]));
  }

  Future<Map<String, dynamic>> restore(String backup) => _call("restore", {"backup": backup});
}
