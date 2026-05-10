import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:usb_serial/usb_serial.dart';
import 'package:usb_serial/transaction.dart';

void main() => runApp(const ArduinoControlApp());

class ArduinoControlApp extends StatelessWidget {
  const ArduinoControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arduino Serial Control',
      theme: ThemeData(primarySwatch: Colors.indigo, useMaterial3: true),
      home: const SerialControlScreen(),
    );
  }
}

class SerialControlScreen extends StatefulWidget {
  const SerialControlScreen({super.key});

  @override
  State<SerialControlScreen> createState() => _SerialControlScreenState();
}

class _SerialControlScreenState extends State<SerialControlScreen> {
  UsbPort? _port;
  Transaction<String>? _transaction;
  StreamSubscription<String>? _subscription;

  String _log = '';
  bool _isConnected = false;

  // ✅ NEW: LED state tracking
  bool _isLedOn = false;

  Future<void> _toggleConnection() async {
    if (_isConnected) {
      await _disconnect();
      return;
    }

    try {
      List<UsbDevice> devices = await UsbSerial.listDevices();

      if (devices.isEmpty) {
        setState(() => _log += 'No USB devices found\n');
        return;
      }

      UsbDevice device = devices.first;

      _port = await device.create();

      if (_port == null) {
        setState(() => _log += 'Failed to create USB port\n');
        return;
      }

      bool opened = await _port!.open();

      if (!opened) {
        setState(() => _log += 'Failed to open port\n');
        return;
      }

      await _port!.setDTR(true);
      await _port!.setRTS(true);

      await _port!.setPortParameters(
        9600,
        UsbPort.DATABITS_8,
        UsbPort.STOPBITS_1,
        UsbPort.PARITY_NONE,
      );

      if (_port!.inputStream != null) {
        _transaction = Transaction.stringTerminated(
          _port!.inputStream!,
          Uint8List.fromList([10]),
        );

        _subscription = _transaction!.stream.listen((String line) {
          final cleaned = line.trim();

          if (cleaned.isNotEmpty) {
            setState(() {
              _log += 'RX: $cleaned\n';

              // ✅ Sync LED state from Arduino response
              if (cleaned == "LED ON") {
                _isLedOn = true;
              } else if (cleaned == "LED OFF") {
                _isLedOn = false;
              }
            });
          }
        });
      }

      setState(() {
        _isConnected = true;
        _log += 'Connected to ${device.deviceName}\n';
      });

    } catch (e) {
      setState(() => _log += 'Error: $e\n');
    }
  }

  Future<void> _disconnect() async {
    await _subscription?.cancel();
    _subscription = null;

    _transaction?.dispose();
    _transaction = null;

    await _port?.close();
    _port = null;

    setState(() {
      _isConnected = false;
      _log += 'Disconnected\n';
    });
  }

  Future<void> _sendCommand(String cmd) async {
    if (!_isConnected || _port == null) {
      setState(() => _log += 'Not connected\n');
      return;
    }

    // ✅ Prevent duplicate commands
    if (cmd == "ON" && _isLedOn) return;
    if (cmd == "OFF" && !_isLedOn) return;

    await _port!.write(
      Uint8List.fromList('$cmd\n'.codeUnits),
    );

    setState(() {
      _log += 'TX: $cmd\n';

      // Optimistic UI update
      if (cmd == "ON") {
        _isLedOn = true;
      } else if (cmd == "OFF") {
        _isLedOn = false;
      }
    });
  }

  void _clearLog() {
    setState(() => _log = '');
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _transaction?.dispose();
    _port?.close();
    super.dispose();
  }

  Widget _cmdButton(String label, Color color) {
    bool isActive =
        (label == "ON" && _isLedOn) ||
            (label == "OFF" && !_isLedOn);

    return ElevatedButton(
      onPressed: _isConnected ? () => _sendCommand(label) : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: isActive ? Colors.orange : color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        minimumSize: const Size(80, 48),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Arduino Serial Control'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status Row
            Row(
              children: [
                Icon(
                  _isConnected ? Icons.link : Icons.link_off,
                  color: _isConnected ? Colors.green : Colors.red,
                ),
                const SizedBox(width: 8),
                Text(
                  _isConnected ? 'Connected' : 'Disconnected',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _isConnected ? Colors.green : Colors.red,
                  ),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: _toggleConnection,
                  icon: Icon(_isConnected ? Icons.close : Icons.usb),
                  label: Text(_isConnected ? 'Disconnect' : 'Connect'),
                ),
              ],
            ),

            const Divider(height: 32),

            // Command Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _cmdButton('ON', Colors.green),
                _cmdButton('OFF', Colors.red),
                _cmdButton('PING', Colors.blue),
              ],
            ),

            const SizedBox(height: 16),

            // Output Terminal
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.grey[900],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Output',
                            style: TextStyle(color: Colors.white70),
                          ),
                          TextButton(
                            onPressed: _clearLog,
                            child: const Text(
                              'Clear',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          _log.isEmpty
                              ? 'Waiting for connection...'
                              : _log,
                          style: const TextStyle(
                            color: Colors.lightGreenAccent,
                            fontFamily: 'monospace',
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}