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

  // --- 3. UPLOAD ENGINE (DURAÇÃO FIXA, CONEXÕES DINÂMICAS) ---
  Future<void> startCustomUploadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    const int testDurationSeconds = 12; // duração total do teste
    const int warmupMs = 800; // descarta o início para estabilizar
    const int initialConnections = 2;
    const int maxConnections = 4; // pode abrir mais conexões na metade

    final int totalDurationMs = testDurationSeconds * 1000;
    final stopwatch = Stopwatch()..start();

    // Estado por conexão
    List<int> bytesSentPerWorker = List.filled(maxConnections, 0);
    List<int> chunkSizePerWorker =
        List.filled(maxConnections, 64 * 1024); // começa com 64KB
    List<Completer<void>> workers =
        List.generate(maxConnections, (_) => Completer());

    bool warmupDone = false;
    int bytesAtWarmup = 0;
    int timeAtWarmup = 0;
    int startedWorkers = 0;

    void adjustChunkSize(double currentMbps, int workerId) {
      // Ajusta chunk size de forma simples baseada na taxa
      int newSize;
      if (currentMbps < 20) {
        newSize = 32 * 1024;
      } else if (currentMbps < 80) {
        newSize = 64 * 1024;
      } else if (currentMbps < 200) {
        newSize = 128 * 1024;
      } else {
        newSize = 192 * 1024;
      }
      // Limita para não ficar grande demais
      if (newSize > 256 * 1024) newSize = 256 * 1024;
      chunkSizePerWorker[workerId] = newSize;
    }

    void startWorker(int workerId) async {
      try {
        final url =
            Uri.parse('https://speed.cloudflare.com/__up?worker=$workerId');
        final request = http.StreamedRequest('POST', url);

        // Envia em paralelo: inicia o envio antes de finalizar o corpo
        final responseFuture = client.send(request);

        while (
            !_isCancelled && stopwatch.elapsedMilliseconds < totalDurationMs) {
          final chunkSize = chunkSizePerWorker[workerId];
          final chunk = List<int>.filled(chunkSize, 101);
          request.sink.add(chunk);
          bytesSentPerWorker[workerId] += chunk.length;

          final totalBytes =
              bytesSentPerWorker.take(startedWorkers).reduce((a, b) => a + b);

          // Marca warmup uma única vez
          if (!warmupDone && stopwatch.elapsedMilliseconds >= warmupMs) {
            warmupDone = true;
            bytesAtWarmup = totalBytes;
            timeAtWarmup = stopwatch.elapsedMilliseconds;
          }

          // Atualiza métricas após warmup
          if (warmupDone) {
            final elapsedAfterWarmupMs =
                stopwatch.elapsedMilliseconds - timeAtWarmup;
            if (elapsedAfterWarmupMs > 0) {
              final bytesAfterWarmup = totalBytes - bytesAtWarmup;
              final durationSeconds = elapsedAfterWarmupMs / 1000.0;
              final currentMbps =
                  (bytesAfterWarmup * 8 / durationSeconds) / 1000000.0;

              // Ajusta chunk size deste worker baseado na taxa atual
              adjustChunkSize(currentMbps, workerId);

              double progress = stopwatch.elapsedMilliseconds / totalDurationMs;
              if (progress > 1.0) progress = 1.0;
              Future.microtask(() => onProgress(currentMbps, progress));
            }
          }

          // Pequeno yield para não travar o event loop
          await Future.delayed(const Duration(microseconds: 200));
        }

        // Fecha envio e aguarda resposta
        await request.sink.close();
        final response = await responseFuture;
        await response.stream.drain();

        if (!workers[workerId].isCompleted) workers[workerId].complete();
      } catch (e) {
        if (kDebugMode) print("Erro worker $workerId: $e");
        if (!workers[workerId].isCompleted) workers[workerId].completeError(e);
      }
    }

    try {
      if (kDebugMode)
        print("Iniciando Upload (duração fixa, conexões dinâmicas)...");

      // Inicia conexões iniciais
      for (int i = 0; i < initialConnections; i++) {
        startedWorkers++;
        startWorker(i);
      }

      // Em metade do tempo, abre conexões extras (até o máximo)
      while (stopwatch.elapsedMilliseconds < totalDurationMs && !_isCancelled) {
        final elapsed = stopwatch.elapsedMilliseconds;

        if (elapsed >= totalDurationMs / 2 && startedWorkers < maxConnections) {
          startedWorkers++;
          startWorker(startedWorkers - 1);
          if (kDebugMode)
            print("Upload: adicionando conexão ${startedWorkers}");
        }

        // Intervalo curto para reavaliar
        await Future.delayed(const Duration(milliseconds: 200));
      }

      // Espera todos finalizarem (ou serem cancelados)
      await Future.wait(workers.take(startedWorkers).map((c) => c.future));
      stopwatch.stop();

      if (!warmupDone) {
        onError("Warmup incompleto");
        return;
      }

      final totalBytesFinal =
          bytesSentPerWorker.take(startedWorkers).reduce((a, b) => a + b);
      final bytesAfterWarmup = totalBytesFinal - bytesAtWarmup;
      final timeAfterWarmupSeconds =
          (stopwatch.elapsedMilliseconds - timeAtWarmup) / 1000.0;

      if (timeAfterWarmupSeconds <= 0 || bytesAfterWarmup <= 0) {
        onError("Nenhuma medição válida");
        return;
      }

      final finalMbps =
          (bytesAfterWarmup * 8 / timeAfterWarmupSeconds) / 1000000.0;
      onDone(finalMbps);
    } catch (e) {
      if (!_isCancelled) onError("Erro Upload: $e");
    } finally {
      client.close();
    }
  }
}
