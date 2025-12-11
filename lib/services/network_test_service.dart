import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:dart_ping/dart_ping.dart';
import 'package:connectivity_plus/connectivity_plus.dart'; // <--- Importe aqui

class NetworkTestService {
  // Singleton
  static final NetworkTestService _instance = NetworkTestService._internal();
  factory NetworkTestService() => _instance;
  NetworkTestService._internal();

  final Connectivity _connectivity = Connectivity(); // Instância da lib

  // Controle de cancelamento
  bool _isCancelled = false;

  void cancelTests() {
    _isCancelled = true;
  }

  // --- 0. NOVO: VERIFICAR TIPO DE CONEXÃO ---
  Future<Map<String, dynamic>> getConnectionType() async {
    try {
      final List<ConnectivityResult> results =
          await _connectivity.checkConnectivity();

      // Lógica de prioridade do Android: Ethernet > Wifi > Mobile > Bluetooth
      if (results.contains(ConnectivityResult.ethernet)) {
        return {'type': 'Cabo (Ethernet)', 'icon': 0}; // 0 = Icone Cabo
      } else if (results.contains(ConnectivityResult.wifi)) {
        return {'type': 'Wi-Fi', 'icon': 1}; // 1 = Icone Wifi
      } else if (results.contains(ConnectivityResult.mobile)) {
        return {'type': 'Dados Móveis (4G/5G)', 'icon': 2}; // 2 = Icone Celular
      } else if (results.contains(ConnectivityResult.bluetooth)) {
        return {'type': 'Bluetooth', 'icon': 4}; // 4 = Icone Bluetooth
      } else if (results.contains(ConnectivityResult.none)) {
        return {'type': 'Sem Conexão', 'icon': 3};
      } else {
        return {'type': 'Outro', 'icon': 5};
      }
    } catch (e) {
      return {'type': 'Desconhecido', 'icon': 5};
    }
  }

  // --- 1. LATÊNCIA (PING) ---
  Future<int> testLatency({String host = '8.8.8.8'}) async {
    _isCancelled = false;
    final ping = Ping(host, count: 5);
    int totalTime = 0;
    int successCount = 0;

    try {
      await for (final PingData data in ping.stream) {
        if (_isCancelled) return 0;
        if (data.response != null && data.response!.time != null) {
          totalTime += data.response!.time!.inMilliseconds;
          successCount++;
        }
      }
    } catch (e) {
      if (kDebugMode) print("Erro no ping: $e");
      return -1;
    }

    if (successCount == 0) return -1;
    return (totalTime / successCount).round();
  }

  // --- 2. DOWNLOAD ENGINE (MULTI-THREAD) ---
  Future<void> startCustomDownloadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    const int concurrentConnections = 3;
    const int bytesPerConnection = 10000000;
    const int totalBytesTarget = bytesPerConnection * concurrentConnections;

    List<int> bytesReceivedPerWorker = List.filled(concurrentConnections, 0);
    final stopwatch = Stopwatch()..start();

    final List<Completer<void>> workers =
        List.generate(concurrentConnections, (_) => Completer());

    void startWorker(int workerId) async {
      try {
        final url = Uri.parse(
            'https://speed.cloudflare.com/__down?bytes=$bytesPerConnection&worker=$workerId');
        final request = http.Request('GET', url);
        final response = await client.send(request);

        if (response.statusCode != 200) {
          throw Exception("HTTP ${response.statusCode}");
        }

        response.stream.listen(
          (chunk) {
            if (_isCancelled) return;
            bytesReceivedPerWorker[workerId] =
                bytesReceivedPerWorker[workerId] + chunk.length;

            int totalBytesNow = bytesReceivedPerWorker.reduce((a, b) => a + b);

            final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
            if (durationSeconds > 0) {
              double currentMbps =
                  (totalBytesNow * 8 / durationSeconds) / 1000000.0;
              double progress = totalBytesNow / totalBytesTarget;
              if (progress > 1.0) progress = 1.0;
              Future.microtask(() => onProgress(currentMbps, progress));
            }
          },
          onDone: () {
            if (!workers[workerId].isCompleted) workers[workerId].complete();
          },
          onError: (e) {
            if (!workers[workerId].isCompleted) {
              workers[workerId].completeError(e);
            }
          },
          cancelOnError: true,
        );
      } catch (e) {
        if (!workers[workerId].isCompleted) workers[workerId].completeError(e);
      }
    }

    try {
      if (kDebugMode) print("Iniciando Download Turbo...");
      for (int i = 0; i < concurrentConnections; i++) {
        startWorker(i);
      }
      await Future.wait(workers.map((c) => c.future));
      stopwatch.stop();
      client.close();

      if (!_isCancelled) {
        int totalBytesFinal = bytesReceivedPerWorker.reduce((a, b) => a + b);
        final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
        double finalMbps = (totalBytesFinal * 8 / durationSeconds) / 1000000.0;
        if (kDebugMode) {
          print("Download Finalizado: ${finalMbps.toStringAsFixed(2)} Mbps");
        }
        onDone(finalMbps);
      }
    } catch (e) {
      if (!_isCancelled) onError("Erro Conexão: $e");
    } finally {
      client.close();
    }
  }

  // --- 3. UPLOAD ENGINE (MULTI-THREAD) ---
  Future<void> startCustomUploadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    const int concurrentConnections = 2;
    const int bytesPerConn = 5 * 1024 * 1024;
    const int totalBytesTarget = bytesPerConn * concurrentConnections;
    const int chunkSize = 64 * 1024;

    List<int> bytesSentPerWorker = List.filled(concurrentConnections, 0);
    final stopwatch = Stopwatch()..start();
    final List<Completer<void>> workers =
        List.generate(concurrentConnections, (_) => Completer());

    void startWorker(int workerId) async {
      try {
        final url =
            Uri.parse('https://speed.cloudflare.com/__up?worker=$workerId');
        List<List<int>> chunks = List.generate(
            bytesPerConn ~/ chunkSize, (_) => List<int>.filled(chunkSize, 101));
        final stream = Stream.fromIterable(chunks);

        final request = http.StreamedRequest('POST', url);
        request.contentLength = bytesPerConn;

        stream.transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleData: (data, sink) {
              if (_isCancelled) {
                sink.close();
                return;
              }
              bytesSentPerWorker[workerId] += data.length;
              sink.add(data);
              int totalBytesNow = bytesSentPerWorker.reduce((a, b) => a + b);
              final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
              if (durationSeconds > 0) {
                double currentMbps =
                    (totalBytesNow * 8 / durationSeconds) / 1000000.0;
                double progress = totalBytesNow / totalBytesTarget;
                if (progress > 1.0) progress = 1.0;
                Future.microtask(() => onProgress(currentMbps, progress));
              }
            },
          ),
        ).listen(
          (chunk) => request.sink.add(chunk),
          onDone: () => request.sink.close(),
          onError: (e) => request.sink.addError(e),
          cancelOnError: true,
        );

        await client.send(request);
        if (!workers[workerId].isCompleted) workers[workerId].complete();
      } catch (e) {
        if (kDebugMode) print("Erro worker $workerId: $e");
        if (!workers[workerId].isCompleted) workers[workerId].completeError(e);
      }
    }

    try {
      if (kDebugMode) print("Iniciando Upload Turbo...");
      for (int i = 0; i < concurrentConnections; i++) {
        startWorker(i);
      }
      await Future.wait(workers.map((c) => c.future));
      stopwatch.stop();

      int totalBytesFinal = bytesSentPerWorker.reduce((a, b) => a + b);
      final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
      double finalMbps = (totalBytesFinal * 8 / durationSeconds) / 1000000.0;
      if (kDebugMode) {
        print("Upload Finalizado: ${finalMbps.toStringAsFixed(2)} Mbps");
      }
      onDone(finalMbps);
    } catch (e) {
      if (!_isCancelled) onError("Erro Upload: $e");
    } finally {
      client.close();
    }
  }
}
