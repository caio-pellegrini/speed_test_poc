import 'dart:async';
import 'package:flutter/material.dart';
import 'package:speed_test_poc/services/network_test_service.dart';

void main() {
  runApp(const MaterialApp(home: SpeedTestPage()));
}

class SpeedTestPage extends StatefulWidget {
  const SpeedTestPage({super.key});

  @override
  State<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends State<SpeedTestPage> {
  final _service = NetworkTestService();

  // Estado da Tela
  double _downloadRate = 0;
  double _uploadRate = 0;
  int _latency = 0;
  String _status = "Pronto para iniciar";
  double _progress = 0; // 0.0 a 100.0
  bool _isTesting = false;
  String? _serverIp; // IP do servidor Fast.com selecionado
  bool _isServerSelectionInProgress = false;

  // Estado da Conexão
  String _connectionName = "Verificando...";
  IconData _connectionIcon = Icons.help_outline;
  Color _connectionColor = Colors.grey;
  bool _hasConnection = true; // Indica se há conexão disponível
  Timer? _connectionCheckTimer; // Timer para verificar conexão automaticamente

  @override
  void initState() {
    super.initState();
    _checkConnectionType(); // Verifica ao abrir a tela
  }

  @override
  void dispose() {
    _connectionCheckTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkConnectionType() async {
    final result = await _service.getConnectionType();
    setState(() {
      _connectionName = result['type'];

      // Mapeia o código interno para ícones do Flutter
      switch (result['icon']) {
        case 0: // Ethernet
          _connectionIcon = Icons.settings_ethernet;
          _connectionColor = Colors.blue[800]!;
          _hasConnection = true;
          break;
        case 1: // Wifi
          _connectionIcon = Icons.wifi;
          _connectionColor = Colors.blueAccent;
          _hasConnection = true;
          break;
        case 2: // Mobile
          _connectionIcon = Icons.signal_cellular_alt;
          _connectionColor = Colors.orange;
          _hasConnection = true;
          break;
        case 3: // None
          _connectionIcon = Icons.signal_wifi_off;
          _connectionColor = Colors.red;
          _hasConnection = false;
          break;
        case 4: // Bluetooth
          _connectionIcon = Icons.bluetooth;
          _connectionColor = Colors.indigo;
          _hasConnection = true;
          break;
        default:
          _connectionIcon = Icons.help_outline;
          _connectionColor = Colors.grey;
          _hasConnection = false;
      }

      // Atualiza o status baseado na conexão
      if (!_isTesting) {
        _status =
            _hasConnection ? "Pronto para iniciar" : "Aguardando conexão...";
      }

      // Gerencia o Timer de verificação automática
      if (!_hasConnection) {
        // Sem conexão: inicia Timer para verificar a cada 5 segundos
        _connectionCheckTimer?.cancel();
        _connectionCheckTimer =
            Timer.periodic(const Duration(seconds: 5), (timer) {
          _checkConnectionType();
        });
      } else {
        // Com conexão: cancela o Timer
        _connectionCheckTimer?.cancel();
      }
    });
  }

  Future<void> _runTest() async {
    // Revalida a conexão antes de começar para ter certeza
    await _checkConnectionType();

    setState(() {
      _isTesting = true;
      _status = "Verificando Latência...";
      _downloadRate = 0;
      _uploadRate = 0;
      _latency = 0;
      _progress = 0;
      _serverIp = null;
    });

    // 1. Executa Ping
    try {
      final latencyResult = await _service.testLatency();
      setState(() {
        _latency = latencyResult;
        _status = "Selecionando servidor Fast.com...";
      });
    } catch (e) {
      setState(() => _status = "Erro Latência: $e");
    }

    // Pequeno delay entre ping e speed test para evitar conflitos de rede
    await Future.delayed(const Duration(milliseconds: 300));

    // 2. Executa Speed Test completo (Download + Upload)
    await _service.startSpeedTest(
      onProgress: (downloadMbps, uploadMbps, percent, isDownload) {
        setState(() {
          if (isDownload) {
            _downloadRate = downloadMbps;
            _status = "Baixando: ${(percent * 100).toStringAsFixed(0)}%";
          } else {
            _uploadRate = uploadMbps;
            _status = "Enviando: ${(percent * 100).toStringAsFixed(0)}%";
          }
          _progress = percent * 100;
        });
      },
      onCompleted: (finalDownloadMbps, finalUploadMbps) {
        setState(() {
          _downloadRate = finalDownloadMbps;
          _uploadRate = finalUploadMbps;
          _status = "Diagnóstico Completo";
          _isTesting = false;
          _progress = 100;
        });
      },
      onServerSelectionInProgress: () {
        setState(() {
          _isServerSelectionInProgress = true;
          _status = "Selecionando servidor Fast.com...";
        });
      },
      onServerSelectionDone: (ip) {
        setState(() {
          _isServerSelectionInProgress = false;
          _serverIp = ip;
          _status = "Iniciando Download (Fast.com)...";
        });
      },
      onError: (msg) {
        setState(() {
          _status = "Erro: $msg";
          _isTesting = false;
          _isServerSelectionInProgress = false;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text("Diagnóstico de Rede - Totem"),
        backgroundColor: Colors.blueAccent,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // Card Principal
            Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    // Ícone e Status em Row
                    Row(
                      children: [
                        if (_isTesting)
                          const Icon(Icons.speed,
                              size: 40, color: Colors.blueAccent)
                        else
                          Icon(Icons.check_circle_outline,
                              size: 40, color: Colors.grey[400]),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(_status,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Barra de Progresso
                    LinearProgressIndicator(
                      value: _isTesting ? (_progress / 100) : 0,
                      backgroundColor: Colors.grey[200],
                      color: _status.contains("Enviando")
                          ? Colors.orange
                          : Colors.green,
                      minHeight: 10,
                    ),
                    const SizedBox(height: 5),
                    Text("${_progress.toStringAsFixed(1)}%",
                        style: TextStyle(color: Colors.grey[600])),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            _buildConnectionCard(),
            const SizedBox(height: 15),

            _buildServerIpCard(),
            const SizedBox(height: 20),

            // Grid de Resultados
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 15,
                mainAxisSpacing: 15,
                childAspectRatio: 1.1,
                children: [
                  _buildMetricCard(
                      "Download", _downloadRate, Icons.download, Colors.green),
                  _buildMetricCard(
                      "Upload", _uploadRate, Icons.upload, Colors.orange),
                  _buildMetricInfo("Latência", "$_latency ms",
                      Icons.network_check, Colors.purple),
                  _buildMetricInfo(
                      "VPN",
                      _latency > 0 && _latency < 100 ? "Estável" : "Verificar",
                      Icons.vpn_lock,
                      Colors.blueGrey),
                ],
              ),
            ),

            // Botão
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: (_isTesting || !_hasConnection) ? null : _runTest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  disabledBackgroundColor: Colors.grey[400],
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(_hasConnection ? "INICIAR TESTE" : "SEM CONEXÃO",
                    style: const TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionCard() {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _connectionColor.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(_connectionIcon, color: _connectionColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Conexão atual",
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _connectionName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: _connectionColor,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _isTesting ? null : _checkConnectionType,
              icon: Icon(Icons.refresh, color: Colors.grey[600]),
              tooltip: "Atualizar conexão",
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerIpCard() {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.blue.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.language, color: Colors.blue, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Endereço IP",
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isServerSelectionInProgress
                        ? "Selecionando servidor..."
                        : (_serverIp ?? "--"),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard(
      String title, double value, IconData icon, Color color) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 35, color: color),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(color: Colors.grey[600], fontSize: 14)),
          const SizedBox(height: 4),
          Text("${value.toStringAsFixed(1)} Mbps",
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildMetricInfo(
      String title, String value, IconData icon, Color color) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 35, color: color),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(color: Colors.grey[600], fontSize: 14)),
          const SizedBox(height: 4),
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
