import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:dart_ping/dart_ping.dart';

class NetworkTestService {
  // Singleton
  static final NetworkTestService _instance = NetworkTestService._internal();
  factory NetworkTestService() => _instance;
  NetworkTestService._internal();

  // Controle de cancelamento
  bool _isCancelled = false;

  void cancelTests() {
    _isCancelled = true;
  }

  // --- 1. LATÊNCIA (MANTIDO) ---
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
      print("Erro no ping: $e");
      return -1;
    }

    if (successCount == 0) return -1;
    return (totalTime / successCount).round();
  }

  // --- 2. DOWNLOAD ENGINE (NOVO E ROBUSTO) ---
// --- 2. DOWNLOAD ENGINE (CORRIGIDO - SEM TRAVAMENTO NO FINAL) ---
  Future<void> startCustomDownloadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    // Cloudflare 10MB
    final url = Uri.parse('https://speed.cloudflare.com/__down?bytes=10000000');

    try {
      print("Iniciando Download...");

      final request = http.Request('GET', url);
      final response = await client.send(request);

      if (response.statusCode != 200) {
        onError("Erro HTTP ${response.statusCode}");
        return;
      }

      int totalBytes = response.contentLength ?? 10000000;
      int receivedBytes = 0;
      final stopwatch = Stopwatch()..start();

      // Precisamos da assinatura (subscription) para poder cancelar ela mesma
      StreamSubscription<List<int>>? subscription;

      // Completer para saber quando terminamos manualmente (já que não vamos esperar o onDone do servidor)
      final Completer<void> completer = Completer<void>();

      subscription = response.stream.listen(
        (List<int> chunk) {
          if (_isCancelled) {
            subscription?.cancel();
            client.close();
            return;
          }

          receivedBytes += chunk.length;

          // 1. Atualiza UI
          final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
          if (durationSeconds > 0) {
            double currentMbps =
                (receivedBytes * 8 / durationSeconds) / 1000000.0;
            double progress = receivedBytes / totalBytes;
            onProgress(currentMbps, progress);
          }

          // 2. A CORREÇÃO: Verifica se já acabou e aborta manualmente
          if (receivedBytes >= totalBytes) {
            subscription?.cancel(); // Para de escutar
            client.close(); // Mata a conexão
            stopwatch.stop();

            // Finaliza o teste
            double finalMbps =
                (receivedBytes * 8 / durationSeconds) / 1000000.0;
            print(
                "Download Finalizado (Manual Break): ${finalMbps.toStringAsFixed(2)} Mbps");

            if (!completer.isCompleted) {
              onDone(finalMbps);
              completer.complete();
            }
          }
        },
        onError: (e) {
          onError("Interrupção no download: $e");
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      // Aguarda o nosso completer, não mais o stream do servidor
      await completer.future;
    } catch (e) {
      print("Erro Catch Download: $e");
      onError("Erro de Conexão: $e");
    } finally {
      client.close();
    }
  }

  // --- 3. UPLOAD ENGINE (REAL - CLOUDFLARE) ---
  Future<void> startCustomUploadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    // Configuração do Teste
    // 5MB é suficiente para testar upload de fotos (que costumam ter 1~3MB)
    const int totalSize = 5 * 1024 * 1024;
    const int chunkSize = 64 * 1024; // Envia blocos de 64KB

    // URL de Upload do Cloudflare
    final url = Uri.parse('https://speed.cloudflare.com/__up');

    try {
      print("Iniciando Upload Real para Cloudflare...");

      // Cria um Stream que gera dados sob demanda (não lota a memória)
      final stream = Stream<List<int>>.periodic(Duration.zero, (_) {
        // Gera um pacote de bytes aleatórios (ou zeros/padrão)
        // Usar um padrão evita compressão excessiva da rede que falsearia o teste
        return List<int>.filled(chunkSize, 101);
      }).take(totalSize ~/ chunkSize);

      final request = http.StreamedRequest('POST', url);

      // Define o tamanho para que o servidor saiba quanto esperar
      request.contentLength = totalSize;

      // Monitoramento de Progresso
      int uploadedBytes = 0;
      final stopwatch = Stopwatch()..start();

      // Injeta o stream no request, mas intercepta para medir velocidade
      Stream<List<int>> uploadStream = stream.transform(
        StreamTransformer.fromHandlers(
          handleData: (data, sink) {
            if (_isCancelled) {
              sink.close();
              return;
            }
            uploadedBytes += data.length;
            sink.add(data);

            // Notifica UI
            final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
            if (durationSeconds > 0) {
              double currentMbps =
                  (uploadedBytes * 8 / durationSeconds) / 1000000.0;
              double progress = uploadedBytes / totalSize;
              onProgress(currentMbps, progress);
            }
          },
        ),
      );

      // Conecta o stream ao request
      uploadStream.listen(
        (chunk) => request.sink.add(chunk),
        onDone: () => request.sink.close(),
        onError: (e) => request.sink.addError(e),
        cancelOnError: true,
      );

      // Aguarda o envio e a resposta do servidor
      final response = await client.send(request);
      stopwatch.stop();

      if (response.statusCode == 200) {
        final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
        double finalMbps = (totalSize * 8 / durationSeconds) / 1000000.0;

        print("Upload Real Finalizado: ${finalMbps.toStringAsFixed(2)} Mbps");
        onDone(finalMbps);
      } else {
        onError("Erro HTTP Upload: ${response.statusCode}");
      }
    } catch (e) {
      onError("Erro Conexão Upload: $e");
    } finally {
      client.close();
    }
  }
}
