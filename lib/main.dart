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

  // Estado da Conexão
  String _connectionName = "Verificando...";
  IconData _connectionIcon = Icons.help_outline;
  Color _connectionColor = Colors.grey;

  @override
  void initState() {
    super.initState();
    _checkConnectionType(); // Verifica ao abrir a tela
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
          break;
        case 1: // Wifi
          _connectionIcon = Icons.wifi;
          _connectionColor = Colors.blueAccent;
          break;
        case 2: // Mobile
          _connectionIcon = Icons.signal_cellular_alt;
          _connectionColor = Colors.orange;
          break;
        case 3: // None
          _connectionIcon = Icons.signal_wifi_off;
          _connectionColor = Colors.red;
          break;
        default:
          _connectionIcon = Icons.help_outline;
          _connectionColor = Colors.grey;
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
    });

    // 1. Executa Ping
    try {
      final latencyResult = await _service.testLatency();
      setState(() {
        _latency = latencyResult;
        _status = "Iniciando Download (Cloudflare)...";
      });
    } catch (e) {
      setState(() => _status = "Erro Latência: $e");
    }

    // 2. Executa Download
    await _service.startCustomDownloadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _downloadRate = mbps;
          _progress = percent * 100;
          _status = "Baixando: ${(_progress).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) async {
        setState(() {
          _downloadRate = finalMbps;
          _status = "Preparando Upload...";
          _progress = 0;
        });
        await Future.delayed(const Duration(milliseconds: 500));
        _runUploadPhase();
      },
      onError: (msg) {
        setState(() {
          _status = "Erro Download: $msg";
          _isTesting = false;
        });
      },
    );
  }

  void _runUploadPhase() {
    setState(() {
      _status = "Iniciando Upload...";
    });

    // 3. Executa Upload
    _service.startCustomUploadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _uploadRate = mbps;
          _progress = percent * 100;
          _status = "Enviando: ${(_progress).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) {
        setState(() {
          _uploadRate = finalMbps;
          _status = "Diagnóstico Completo";
          _isTesting = false;
          _progress = 100;
        });
      },
      onError: (msg) {
        setState(() {
          _status = "Erro Upload: $msg";
          _isTesting = false;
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
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(25),
                child: Column(
                  children: [
                    if (_isTesting)
                      const Icon(Icons.speed,
                          size: 60, color: Colors.blueAccent)
                    else
                      Icon(Icons.check_circle_outline,
                          size: 60, color: Colors.grey[400]),

                    const SizedBox(height: 15),

                    Text(_status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),

                    const SizedBox(height: 15),

                    const SizedBox(height: 12),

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
                onPressed: _isTesting ? null : _runTest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text("INICIAR TESTE OFICIAL",
                    style: TextStyle(color: Colors.white, fontSize: 16)),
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
