import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Control info returned by `/aircon/get_control_info`.
class ControlInfo {
  final String power;
  final String mode;
  final String setTemp;

  const ControlInfo({
    required this.power,
    required this.mode,
    required this.setTemp,
  });
}

/// Sensor info returned by `/aircon/get_sensor_info`.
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

/// Client for the Daikin local REST API.
class DaikinApi {
  // TODO: make the IP address configurable.
  static const String defaultHost = '192.168.1.15';
  static const Duration timeout = Duration(seconds: 5);
  static const int maxAttempts = 2;
  static const Duration retryDelay = Duration(milliseconds: 500);

  final String host;
  final HttpClient _client = HttpClient()..connectionTimeout = timeout;

  DaikinApi({this.host = defaultHost});

  Future<ControlInfo> getControlInfo() async {
    final values = await _get('/aircon/get_control_info');
    return ControlInfo(
      power: values['pow'] ?? '',
      mode: values['mode'] ?? '',
      setTemp: values['stemp'] ?? '',
    );
  }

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

  /// Changes the aircon settings via `/aircon/set_control_info`.
  ///
  /// Only the given settings are changed; the others are read from
  /// `/aircon/get_control_info` and sent back unchanged.
  ///
  /// - [setTemp]: target temperature, rounded to the nearest 0.5 degree.
  /// - [setTempDelta]: change applied to the aircon's current target
  ///   temperature (e.g. `0.5` or `-0.5`). Ignored if [setTemp] is given.
  /// - [power]: `'1'` on, `'0'` off.
  /// - [mode]: operating mode (e.g. `'3'` cool).
  /// - [fanDir]: fan direction (`f_dir`).
  Future<void> setControl({
    double? setTemp,
    double? setTempDelta,
    String? power,
    String? mode,
    String? fanDir,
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
    } else {
      newTemp = null;
    }

    // Send the new settings.
    // The API rejects the request unless stemp, pow, mode and shum are all
    // set, so they are always sent. f_dir is optional: only sent if given.
    await _get('/aircon/set_control_info', {
      'stemp': newTemp != null
          // The aircon only accepts 0.5 degree steps, formatted like "23.5".
          ? ((newTemp * 2).round() / 2).toStringAsFixed(1)
          : current['stemp'] ?? '',
      'pow': power ?? current['pow'] ?? '',
      'mode': mode ?? current['mode'] ?? '',
      'shum': current['shum'] ?? '',
      'f_dir': ?fanDir,
    });
  }

  /// Performs a GET request and parses the `key=value,key=value` response.
  ///
  /// The aircon's Wi-Fi adapter sometimes drops a connection before sending
  /// any response (typically the first request after being idle), so
  /// transient network errors are retried a few times.
  Future<Map<String, String>> _get(
    String path, [
    Map<String, String>? query,
  ]) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _getOnce(path, query);
      } on Exception catch (e) {
        final transient =
            e is SocketException ||
            e is TimeoutException ||
            (e is HttpException && e is! _ApiException);
        if (!transient || attempt >= maxAttempts) rethrow;
        await Future<void>.delayed(retryDelay);
      }
    }
  }

  Future<Map<String, String>> _getOnce(
    String path,
    Map<String, String>? query,
  ) async {
    final request = await _client.getUrl(Uri.http(host, path, query));
    // The adapter doesn't support keep-alive reliably; reusing a socket it
    // has already closed causes "Connection closed before full header".
    request.persistentConnection = false;
    // The aircon answers 403 when the header is sent as lowercase "host",
    // which is dart:io's default.
    request.headers.set('Host', host, preserveHeaderCase: true);
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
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

  void close() => _client.close(force: true);
}

/// Error reported by the aircon itself (not retried).
class _ApiException extends HttpException {
  const _ApiException(super.message);
}
