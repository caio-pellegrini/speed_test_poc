import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:dart_ping/dart_ping.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_speed_test_plus/flutter_speed_test_plus.dart';

class NetworkTestService {
  // Singleton
  static final NetworkTestService _instance = NetworkTestService._internal();
  factory NetworkTestService() => _instance;
  NetworkTestService._internal();

  final Connectivity _connectivity = Connectivity();
  FlutterInternetSpeedTest? _speedTest;

  // Controle de cancelamento
  bool _isCancelled = false;
  bool _isTestRunning = false;

  // Cria uma nova instância do speed test antes de cada teste
  // Isso evita problemas com estado corrompido de testes anteriores
  FlutterInternetSpeedTest _getSpeedTestInstance() {
    // Cancela e descarta instância anterior se existir
    if (_speedTest != null && _isTestRunning) {
      try {
        _speedTest!.cancelTest();
      } catch (e) {
        if (kDebugMode) print("⚠️  Erro ao cancelar teste anterior: $e");
      }
    }
    
    // Cria nova instância
    _speedTest = FlutterInternetSpeedTest()..enableLog();
    return _speedTest!;
  }

  void cancelTests() {
    _isCancelled = true;
    _isTestRunning = false;
    if (_speedTest != null) {
      try {
        _speedTest!.cancelTest();
      } catch (e) {
        if (kDebugMode) print("⚠️  Erro ao cancelar: $e");
      }
    }
  }

  // --- Diagnóstico: Verificar conectividade básica ---
  Future<bool> checkBasicConnectivity() async {
    try {
      final result = await _connectivity.checkConnectivity();
      final hasConnection = result.contains(ConnectivityResult.wifi) ||
          result.contains(ConnectivityResult.mobile) ||
          result.contains(ConnectivityResult.ethernet);

      if (kDebugMode) {
        print(
            "📡 Conectividade: ${result.toString()} (Tem conexão: $hasConnection)");
      }

      return hasConnection;
    } catch (e) {
      if (kDebugMode) print("❌ Erro ao verificar conectividade: $e");
      return false;
    }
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

  // --- 2. SPEED TEST COMPLETO (Download + Upload usando Fast.com API) ---
  Future<void> startSpeedTest({
    required Function(double downloadMbps, double uploadMbps, double progress,
            bool isDownload)
        onProgress,
    required Function(double finalDownloadMbps, double finalUploadMbps)
        onCompleted,
    required Function() onServerSelectionInProgress,
    required Function(String? ip) onServerSelectionDone,
    required Function(String) onError,
  }) async {
    // Se já há um teste rodando, não permite iniciar outro
    if (_isTestRunning) {
      if (kDebugMode) print("⚠️  Já existe um teste em execução");
      onError("❌ Já existe um teste em execução. Aguarde ou cancele o teste atual.");
      return;
    }

    _isCancelled = false;
    _isTestRunning = true;

    try {
      // Primeiro, verificar conectividade básica
      final hasConnection = await checkBasicConnectivity();
      if (!hasConnection) {
        _isTestRunning = false;
        onError("❌ Sem conexão de internet disponível");
        return;
      }

      // Pequeno delay para garantir que recursos de rede estejam disponíveis
      // Isso ajuda a evitar conflitos com testes anteriores ou outras operações
      await Future.delayed(const Duration(milliseconds: 500));

      if (kDebugMode) print("🚀 Iniciando Speed Test com Fast.com API...");

      // Cria nova instância antes de cada teste para evitar estado corrompido
      final speedTest = _getSpeedTestInstance();

      await speedTest.startTesting(
        useFastApi: true,
        onProgress: (percent, data) {
          if (_isCancelled) return;

          bool isDownload = data.type == TestType.download;
          double currentRate;

          if (isDownload) {
            // Multiplica por 2 para download (como no exemplo)
            currentRate = data.transferRate * 2.0;
            if (kDebugMode) {
              print(
                  "⬇️  Download: ${currentRate.toStringAsFixed(2)} Mbps (${percent.toStringAsFixed(0)}%)");
            }
          } else {
            currentRate = data.transferRate;
            if (kDebugMode) {
              print(
                  "⬆️  Upload: ${currentRate.toStringAsFixed(2)} Mbps (${percent.toStringAsFixed(0)}%)");
            }
          }

          double progressValue = percent / 100.0;

          if (isDownload) {
            onProgress(currentRate, 0, progressValue, true);
          } else {
            onProgress(0, currentRate, progressValue, false);
          }
        },
        onCompleted: (download, upload) {
          if (_isCancelled) {
            _isTestRunning = false;
            return;
          }

          _isTestRunning = false;

          double finalDownloadMbps = download.transferRate * 2.0;
          double finalUploadMbps = upload.transferRate;

          if (kDebugMode) {
            print(
                "✅ Teste Completo - Download: ${finalDownloadMbps.toStringAsFixed(2)} Mbps, Upload: ${finalUploadMbps.toStringAsFixed(2)} Mbps");
          }

          onCompleted(finalDownloadMbps, finalUploadMbps);
        },
        onDefaultServerSelectionInProgress: () {
          if (kDebugMode) print("🔍 Selecionando servidor Fast.com...");
          onServerSelectionInProgress();
        },
        onDefaultServerSelectionDone: (client) {
          if (kDebugMode) {
            print("✅ Servidor selecionado");
            print("   📍 IP: ${client?.ip ?? 'desconhecido'}");
          }
          onServerSelectionDone(client?.ip);
        },
        onError: (errorMessage, speedTestError) {
          _isTestRunning = false;
          
          if (!_isCancelled) {
            if (kDebugMode) {
              print("❌ Erro Speed Test: $errorMessage");
              print("   📋 Tipo de erro: $speedTestError");
              
              // Tratamento específico para INVALID_HTTP_RESPONSE
              if (errorMessage.contains("INVALID_HTTP_RESPONSE") || 
                  errorMessage.contains("invalid_http_response")) {
                print("   🔍 Erro INVALID_HTTP_RESPONSE detectado");
                print("   💡 Possíveis causas:");
                print("      - Servidor Fast.com retornou resposta inválida");
                print("      - Problema de rede/conectividade");
                print("      - Timeout na conexão");
                print("      - Estado corrompido do teste anterior");
                print("   💡 Solução: Tentar novamente após alguns segundos");
              }
              
              print(
                  "   💡 Dica: Verifique sua conexão de internet e tente novamente");
            }
            
            String errorMsg = "❌ $errorMessage";
            if (errorMessage.contains("INVALID_HTTP_RESPONSE") || 
                errorMessage.contains("invalid_http_response")) {
              errorMsg += "\n💡 Erro de resposta HTTP. Tente novamente em alguns segundos.";
            } else {
              errorMsg += "\n💡 Verifique sua conexão e tente novamente";
            }
            
            onError(errorMsg);
          }
        },
        onCancel: () {
          _isTestRunning = false;
          if (kDebugMode) print("⚠️  Speed Test cancelado pelo usuário");
        },
      );
    } catch (e, stackTrace) {
      _isTestRunning = false;
      
      if (!_isCancelled) {
        if (kDebugMode) {
          print("❌ Exceção no Speed Test: $e");
          print("   📋 Stack: $stackTrace");
        }
        onError("Erro: $e\nVerifique sua conexão de internet");
      }
    }
  }
}
