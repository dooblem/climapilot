import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Control info returned by `/aircon/get_control_info`.
class ControlInfo {
  final String power;
  final String mode;
  final String setTemp;

  /// Fan direction, `f_dir`.
  final String fanDir;

  /// Fan rate, `f_rate`.
  final String fanRate;

  const ControlInfo({
    required this.power,
    required this.mode,
    required this.setTemp,
    required this.fanDir,
    required this.fanRate,
  });
}

/*
/// Sensor info returned by `/aircon/get_sensor_info`.
/// Not used for now
class SensorInfo {
  /// Inside (unit) temperature, `htemp`.
  final String insideTemp;

  /// Inside humidity, `hhum`.
  final String insideHumidity;

  /// Outside temperature, `otemp`.
  final String outsideTemp;

  /// Error code, `err`.
  final String error;

  /// Compressor frequency, `cmpfreq`.
  final String compressorFreq;

  const SensorInfo({
    required this.insideTemp,
    required this.insideHumidity,
    required this.outsideTemp,
    required this.error,
    required this.compressorFreq,
  });
}
*/

/// Monitor data returned by `/aircon/get_monitordata`.
///
/// The aircon sends each value as hex-encoded ASCII (e.g. `2b323230` is
/// "+220"), which is 10 times the real value. A value is null when it is
/// missing or can't be decoded (e.g. "**" when unavailable).
class MonitorData {
  /// Fan speed, `fan`.
  final double? fan;

  /// Fan angle, `fangl`.
  final double? fanAngle;

  /// Raw room temperature, `rawrtmp`.
  final double? rawRoomTemp;

  /// Target temperature, `trtmp`.
  final double? targetTemp;

  /// Heat exchanger temperature, `hetmp`.
  final double? heatExchangerTemp;

  /// Outside temperature, `otmp`.
  final double? outsideTemp;

  /// Compressor frequency, `cmpfrq`. Not divided by 10, unlike other
  /// measurements.
  final double? compressorFreq;

  /// Power, `pow`. Not scaled: it is a code, not a measurement.
  final int? power;

  /// Operating mode, `mode`. Not scaled: it is a code, not a measurement.
  final int? mode;

  const MonitorData({
    required this.fan,
    required this.fanAngle,
    required this.rawRoomTemp,
    required this.targetTemp,
    required this.heatExchangerTemp,
    required this.outsideTemp,
    required this.compressorFreq,
    required this.power,
    required this.mode,
  });
}

/// Client for the Daikin local REST API.
class DaikinApi {
  static const Duration timeout = Duration(seconds: 5);
  static const int maxAttempts = 2;
  static const Duration retryDelay = Duration(milliseconds: 500);

  final String host;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = timeout
    ..maxConnectionsPerHost = 1
    ..idleTimeout = Duration.zero
    ..autoUncompress = false
    ..userAgent = null;

  DaikinApi({required this.host});

  Future<ControlInfo> getControlInfo() async {
    final values = await _get('/aircon/get_control_info');
    return ControlInfo(
      power: values['pow'] ?? '',
      mode: values['mode'] ?? '',
      setTemp: values['stemp'] ?? '',
      fanDir: values['f_dir'] ?? '',
      fanRate: values['f_rate'] ?? '',
    );
  }

  /*
  Future<SensorInfo> getSensorInfo() async {
    final values = await _get('/aircon/get_sensor_info');
    return SensorInfo(
      insideTemp: values['htemp'] ?? '',
      insideHumidity: values['hhum'] ?? '',
      outsideTemp: values['otemp'] ?? '',
      error: values['err'] ?? '',
      compressorFreq: values['cmpfreq'] ?? '',
    );
  }
  */

  Future<MonitorData> getMonitorData() async {
    final Map<String, String> values;
    try {
      values = await _get('/aircon/get_monitordata');
    } catch (error) {
      debugPrint(
        '[daikin $host] monitor data unavailable: ${describeError(error)}',
      );
      return const MonitorData(
        fan: null,
        fanAngle: null,
        rawRoomTemp: null,
        targetTemp: null,
        heatExchangerTemp: null,
        outsideTemp: null,
        compressorFreq: null,
        power: null,
        mode: null,
      );
    }

    return MonitorData(
      fan: decodeMonitorInt(values['fan'])?.toDouble(),
      fanAngle: decodeMonitorValue(values['fangl']),
      rawRoomTemp: decodeMonitorValue(values['rawrtmp']),
      targetTemp: decodeMonitorValue(values['trtmp']),
      heatExchangerTemp: decodeMonitorValue(values['hetmp']),
      outsideTemp: decodeMonitorValue(values['otmp']),
      // Special case: the compressor frequency is not divided by 10.
      compressorFreq: decodeMonitorInt(values['cmpfrq'])?.toDouble(),
      power: decodeMonitorInt(values['pow']),
      mode: decodeMonitorInt(values['mode']),
    );
  }

  /// Changes the aircon settings via `/aircon/set_control_info`.
  ///
  /// Only the given settings are changed; the others are read from
  /// `/aircon/get_control_info` and sent back unchanged.
  ///
  /// - [setTemp]: target temperature, rounded to the nearest [tempStep].
  /// - [setTempDelta]: change applied to the aircon's current target
  ///   temperature (e.g. `0.5` or `-0.5`). Ignored if [setTemp] is given.
  /// - [tempStep]: `0.5` or `1`; the target temperature is rounded to it.
  /// - [power]: `'1'` on, `'0'` off.
  /// - [mode]: operating mode (e.g. `'3'` cool). When the mode changes and
  ///   neither [setTemp] nor [setTempDelta] is given, the target temperature
  ///   becomes the one last used in that new mode (`dtN`), if the aircon
  ///   returns it.
  /// - [fanDir]: fan direction (`f_dir`).
  /// - [fanRate]: fan rate (`f_rate`).
  Future<void> setControl({
    double? setTemp,
    double? setTempDelta,
    double tempStep = 0.5,
    String? power,
    String? mode,
    String? fanDir,
    String? fanRate,
  }) async {
    // Read the current settings, used for every value not given.
    final current = await _get('/aircon/get_control_info');

    // Work out the new target temperature, if it changes.
    final double? newTemp;
    if (setTemp != null) {
      newTemp = setTemp;
    } else if (setTempDelta != null) {
      final currentTemp = double.tryParse(current['stemp'] ?? '');
      if (currentTemp == null) {
        throw const _ApiException('No numeric target temperature to change');
      }
      newTemp = currentTemp + setTempDelta;
    } else if (mode != null && mode != current['mode']) {
      // Mode change: use the temperature last used in the new mode, if any.
      newTemp = double.tryParse(current['dt$mode'] ?? '');
    } else {
      newTemp = null;
    }

    // The API rejects the request unless stemp, pow, mode and shum are all
    // set. A missing or empty value would be sent as an empty parameter and
    // could power the aircon off or reset a setting, so fail instead.
    for (final key in const ['pow', 'mode', 'stemp', 'shum']) {
      if ((current[key] ?? '').isEmpty) {
        throw _ApiException('Missing "$key" in get_control_info response');
      }
    }

    // Send back the mandatory settings read, except the ones being changed.
    // f_dir and f_rate are optional: only sent if given.
    final settings = {
      'stemp': newTemp != null
          // Formatted like "23.5". Whole degrees are sent as "23.0".
          ? ((newTemp / tempStep).round() * tempStep).toStringAsFixed(1)
          : current['stemp']!,
      'pow': power ?? current['pow']!,
      'mode': mode ?? current['mode']!,
      'shum': current['shum']!,
      'f_dir': ?fanDir,
      'f_rate': ?fanRate,
    };
    await _get('/aircon/set_control_info', settings);
  }

  /// Performs a GET request, retrying once if the connection fails.
  ///
  /// The OS/Flutter TCP stack sometimes closes the connection early
  /// ("Connection closed before full header was received"). A second
  /// attempt usually succeeds. All requests are idempotent, so retrying is safe.
  Future<Map<String, String>> _get(
    String path, [
    Map<String, String>? query,
  ]) async {
    try {
      return await _getOnce(path, query);
    } on _ApiException {
      // The aircon answered with an error: retrying won't help.
      rethrow;
    } on HttpException catch (e) {
      debugPrint('[daikin $host] retrying after: $e');
      return await _getOnce(path, query);
    }
  }

  /// Performs a single GET request and parses the `key=value,key=value`
  /// response.
  Future<Map<String, String>> _getOnce(
    String path, [
    Map<String, String>? query,
  ]) async {
    final uri = Uri.http(host, path, query);
    debugPrint('[daikin $host] -> GET $uri');

    final request = await _client.getUrl(uri);
    // The adapter doesn't support keep-alive reliably; reusing a socket it
    // has already closed causes "Connection closed before full header".
    request.persistentConnection = false;
    request.headers.removeAll(HttpHeaders.acceptEncodingHeader);
    // The aircon answers 403 when the header is sent as lowercase "host",
    // which is dart:io's default.
    request.headers.set('Host', host, preserveHeaderCase: true);
    request.headers.set('Connection', 'close', preserveHeaderCase: true);

    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    debugPrint('[daikin $host] <- ${response.statusCode} $body');
    
    if (response.statusCode != HttpStatus.ok) {
      throw _ApiException('HTTP ${response.statusCode} for $path');
    }
    final values = parseResponse(body);
    if (values['ret'] != 'OK') {
      throw _ApiException('API error for $path: ret=${values['ret']}');
    }
    return values;
  }

  static Map<String, String> parseResponse(String body) {
    final result = <String, String>{};
    for (final pair in body.trim().split(',')) {
      final idx = pair.indexOf('=');
      if (idx > 0) {
        result[pair.substring(0, idx)] = pair.substring(idx + 1);
      }
    }
    return result;
  }

  /// Decodes a monitor data measurement: hex -> ASCII -> number, divided by 10.
  ///
  /// For example `2b323230` -> "+220" -> 22.0. Returns null if [hex] is
  /// missing or invalid.
  static double? decodeMonitorValue(String? hex) {
    final number = decodeMonitorInt(hex);
    return number == null ? null : number / 10;
  }

  /// Decodes a monitor data value: hex -> ASCII -> integer, without scaling.
  ///
  /// For example `34` -> "4" -> 4. Returns null if [hex] is missing or
  /// invalid.
  static int? decodeMonitorInt(String? hex) {
    if (hex == null || hex.isEmpty || hex.length.isOdd) return null;

    // Convert each pair of hex digits to a character.
    final chars = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      final code = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (code == null) return null;
      chars.add(code);
    }

    return int.tryParse(String.fromCharCodes(chars));
  }

  void close() => _client.close(force: true);
}

// English texts for common errno values (Linux/Android); the OS message is localized.
const _errnoMessages = {
  101: 'Network is unreachable',
  104: 'Connection reset by peer',
  110: 'Connection timed out',
  111: 'Connection refused',
  112: 'Host is down',
  113: 'No route to host',
};

/// One-line description of [error], without the duplicated OS message.
String describeError(Object error) {
  if (error is SocketException) {
    final os = error.osError;
    // Fall back to the OS (possibly localized) text for unknown codes
    final reason = _errnoMessages[os?.errorCode] ?? os?.message ?? error.message;
    final host = error.address?.host;
    return host == null ? reason : '$reason ($host)';
  }
  return error.toString();
}

/// Error reported by the aircon itself (not retried).
class _ApiException extends HttpException {
  const _ApiException(super.message);
}
