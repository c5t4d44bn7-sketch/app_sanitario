import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'auth_screen.dart';

class GuardiaScreen extends StatefulWidget {
  final String apiUrl;
  final String sanitarioId;
  final String nombreSanitario;
  final String numeroColegiado;

  const GuardiaScreen({
    super.key,
    required this.apiUrl,
    required this.sanitarioId,
    required this.nombreSanitario,
    required this.numeroColegiado,
  });

  @override
  State<GuardiaScreen> createState() => _GuardiaScreenState();
}

class _GuardiaScreenState extends State<GuardiaScreen> {
  bool _enGuardia = false;
  WebSocketChannel? _channel;
  StreamSubscription<Position>? _gpsSub;
  Map<String, dynamic>? _alertaActiva;
  String? _informeIa;

  final FlutterLocalNotificationsPlugin _notificaciones =
      FlutterLocalNotificationsPlugin();

  @override
  void initState() {
    super.initState();
    _inicializarNotificaciones();
  }

  @override
  void dispose() {
    _desactivarGuardia(actualizarServidor: true);
    super.dispose();
  }

  Future<void> _inicializarNotificaciones() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _notificaciones.initialize(
      settings: const InitializationSettings(android: androidInit, iOS: iosInit),
    );

    // Pedir permisos explícitos en iOS y Android 13+
    await _notificaciones
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);

    await _notificaciones
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> _dispararAlarmaExterna(Map<String, dynamic> data) async {
    // Vibración inmediata si la app está abierta
    HapticFeedback.heavyImpact();

    const androidDetails = AndroidNotificationDetails(
      'canal_emergencias_112',
      'Alertas de Emergencia Médica',
      channelDescription: 'Notificaciones críticas de emergencias asignadas',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      fullScreenIntent: true,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    await _notificaciones.show(
      id: data['alerta_id'] ?? 1,
      title: '🚨 EMERGENCIA MÉDICA (${data['distancia_km']} km)',
      body: '${data['paciente']} — ${data['sintomas']}',
      notificationDetails: const NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      ),
    );
  }

  Future<void> _alternarGuardia(bool activar) async {
    if (activar) {
      LocationPermission permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
        if (permiso == LocationPermission.denied) {
          _mostrarMensaje('Se requiere permiso de ubicación para entrar de guardia.');
          return;
        }
      }

      // En iOS pedimos permiso "Siempre" para mantener el WebSocket vivo en segundo plano
      if (Platform.isIOS && permiso == LocationPermission.whileInUse) {
        await Geolocator.requestPermission();
      }

      Position pos = await Geolocator.getCurrentPosition();

      final res = await http.put(
        Uri.parse('${widget.apiUrl}/api/v1/sanitarios/${widget.sanitarioId}/estado'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'disponible': true,
          'latitud': pos.latitude,
          'longitud': pos.longitude,
        }),
      );

      if (res.statusCode == 200) {
        final wsUrl = widget.apiUrl.replaceFirst('http', 'ws');
        _channel = WebSocketChannel.connect(
          Uri.parse('$wsUrl/ws/sanitario/${widget.sanitarioId}'),
        );

        _channel!.stream.listen((mensaje) {
          final data = jsonDecode(mensaje);
          if (data['tipo'] == 'NUEVA_EMERGENCIA') {
            setState(() {
              _alertaActiva = data;
              _informeIa = 'Generando triaje IA...';
            });
            _dispararAlarmaExterna(data);
          } else if (data['tipo'] == 'INFORME_IA') {
            if (_alertaActiva != null &&
                _alertaActiva!['alerta_id'] == data['alerta_id']) {
              setState(() => _informeIa = data['resumen_ia']);
            }
          }
        });

        // Configuración específica para que iOS/Android NO duerman la app en segundo plano
        final LocationSettings locationSettings = Platform.isIOS
            ? AppleSettings(
                accuracy: LocationAccuracy.high,
                activityType: ActivityType.otherNavigation,
                distanceFilter: 15,
                pauseLocationUpdatesAutomatically: false,
                showBackgroundLocationIndicator: true,
                allowBackgroundLocationUpdates: true,
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 15,
              );

        _gpsSub = Geolocator.getPositionStream(locationSettings: locationSettings)
            .listen((Position p) {
          _channel?.sink.add(jsonEncode({
            'tipo': 'ACTUALIZAR_GPS',
            'latitud': p.latitude,
            'longitud': p.longitude,
          }));
        });

        setState(() => _enGuardia = true);
        _mostrarMensaje('Modo Alerta ACTIVADO (activo incluso con pantalla bloqueada).');
      }
    } else {
      await _desactivarGuardia(actualizarServidor: true);
    }
  }

  Future<void> _desactivarGuardia({bool actualizarServidor = false}) async {
    await _gpsSub?.cancel();
    await _channel?.sink.close();
    _gpsSub = null;
    _channel = null;

    if (actualizarServidor) {
      await http.put(
        Uri.parse('${widget.apiUrl}/api/v1/sanitarios/${widget.sanitarioId}/estado'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'disponible': false}),
      );
    }

    if (mounted) {
      setState(() {
        _enGuardia = false;
        _alertaActiva = null;
        _informeIa = null;
      });
    }
  }

  Future<void> _abrirPdf(int informeId, String nombreArchivo) async {
    _mostrarMensaje('Descargando $nombreArchivo...');
    final res = await http.get(
      Uri.parse('${widget.apiUrl}/api/v1/informes/$informeId/descargar'),
    );
    if (res.statusCode == 200) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nombreArchivo');
      await file.writeAsBytes(res.bodyBytes);
      await OpenFilex.open(file.path);
    }
  }

  Future<void> _iniciarNavegacionGps(double lat, double lon) async {
    final Uri uri = Platform.isIOS
        ? Uri.parse('http://apple.com')
        : Uri.parse(
            'https://google.com',
          );

    try {
      final lanzado = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!lanzado) {
        _mostrarMensaje('No se pudo abrir la aplicación de mapas');
      }
    } catch (e) {
      _mostrarMensaje('Error al iniciar navegación GPS: $e');
    }
  }

  void _mostrarMensaje(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final List<dynamic> informesPdf = _alertaActiva?['informes_pdf'] ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel de Guardia Sanitaria'),
        backgroundColor: _enGuardia ? Colors.teal : Colors.blueGrey,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await _desactivarGuardia(actualizarServidor: true);
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              if (!mounted) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => AuthScreen(apiUrl: widget.apiUrl)),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: SwitchListTile(
                title: Text(
                  _enGuardia ? 'EN GUARDIA (Disponible)' : 'FUERA DE SERVICIO',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _enGuardia ? Colors.teal : Colors.grey,
                  ),
                ),
                subtitle: Text('${widget.nombreSanitario} • Col. ${widget.numeroColegiado}'),
                value: _enGuardia,
                activeColor: Colors.teal,
                onChanged: _alternarGuardia,
              ),
            ),
            const SizedBox(height: 16),
            if (!_enGuardia)
              const Expanded(
child: Center(
child: Text(
'Activa el interruptor superior para entrar en modo alerta y recibir emergencias cercanas.',
textAlign: TextAlign.center,
style: TextStyle(color: Colors.grey, fontSize: 16),
),
),
)
else if (_alertaActiva == null)
const Expanded(
child: Center(
child: Column(
mainAxisSize: MainAxisSize.min,
children: [
CircularProgressIndicator(color: Colors.teal),
SizedBox(height: 16),
Text('Conectado a la central. Esperando emergencias...'),
],
),
),
)
else
Expanded(
child: SingleChildScrollView(
child: Card(
color: Colors.red.shade50,
shape: RoundedRectangleBorder(
side: const BorderSide(color: Colors.red, width: 2),
borderRadius: BorderRadius.circular(12),
),
child: Padding(
padding: const EdgeInsets.all(16),
child: Column(
crossAxisAlignment: CrossAxisAlignment.start,
children: [
Row(
mainAxisAlignment: MainAxisAlignment.spaceBetween,
children: [
const Text(
'🚨 EMERGENCIA ASIGNADA',
style: TextStyle(
color: Colors.red,
fontWeight: FontWeight.bold,
fontSize: 18,
),
),
Chip(label: Text('${_alertaActiva!['distancia_km']} km')),
],
),
const Divider(),
Text(
'Paciente: ${_alertaActiva!['paciente']}',
style: const TextStyle(fontWeight: FontWeight.bold),
),
const SizedBox(height: 8),
Text('Síntomas: ${_alertaActiva!['sintomas']}'),
const SizedBox(height: 8),
Text('Antecedentes: ${_alertaActiva!['antecedentes']}'),
const SizedBox(height: 8),
Text(
'Coordenadas: ${_alertaActiva!['latitud']}, ${_alertaActiva!['longitud']}',
style: const TextStyle(fontFamily: 'monospace'),
),
const SizedBox(height: 12),
SizedBox(
width: double.infinity,
child: ElevatedButton.icon(
onPressed: () {
final lat = double.tryParse(
_alertaActiva!['latitud'].toString(),
);
final lon = double.tryParse(
_alertaActiva!['longitud'].toString(),
);
if (lat == null || lon == null) {
_mostrarMensaje(
'Las coordenadas de la emergencia no son válidas',
);
return;
}
_iniciarNavegacionGps(lat, lon);
},
icon: const Icon(Icons.navigation),
label: const Text(
'CÓMO LLEGAR (GPS)',
style: TextStyle(fontWeight: FontWeight.bold),
),
style: ElevatedButton.styleFrom(
backgroundColor: Colors.blue.shade700,
foregroundColor: Colors.white,
padding: const EdgeInsets.symmetric(vertical: 12),
),
),
),
if (informesPdf.isNotEmpty) ...[
const Divider(),
const Text(
'Informes Médicos (PDF):',
style: TextStyle(fontWeight: FontWeight.bold),
),
const SizedBox(height: 8),
Wrap(
spacing: 8,
children: informesPdf.map((inf) {
return ActionChip(
avatar: const Icon(Icons.picture_as_pdf, color: Colors.red),
label: Text(inf['nombre_archivo']),
onPressed: () =>
_abrirPdf(inf['id'], inf['nombre_archivo']),
);
}).toList(),
),
],
const Divider(),
const Text(
'Triaje Asistido por IA:',
style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
),
const SizedBox(height: 4),
Text(_informeIa ?? 'Esperando análisis...'),
const SizedBox(height: 20),
SizedBox(
width: double.infinity,
child: ElevatedButton.icon(
onPressed: () => setState(() {
_alertaActiva = null;
_informeIa = null;
}),
icon: const Icon(Icons.check_circle),
label: const Text('Finalizar Asistencia'),
style: ElevatedButton.styleFrom(
backgroundColor: Colors.teal,
foregroundColor: Colors.white,
),
),
),
],
),
),
),
),
),
],
),
),
);
}
}