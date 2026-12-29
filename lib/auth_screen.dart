import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'guardia_screen.dart';

class AuthScreen extends StatefulWidget {
  final String apiUrl;

  const AuthScreen({super.key, required this.apiUrl});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _esRegistro = false;
  bool _cargando = false;
  bool _tieneSesionGuardada = false;
  String? _nombreGuardado;
  String? _sanitarioIdGuardado;
  String? _colegiadoGuardado;

  final _formKey = GlobalKey<FormState>();
  final _nombreCtrl = TextEditingController();
  final _colegiadoCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _colegiadoCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _autenticarConBiometria() async {
    await _entrarConSesionGuardada();
  }

  Future<void> _entrarConSesionGuardada() async {
    final sanitarioId = _sanitarioIdGuardado;
    final nombre = _nombreGuardado;
    final colegiado = _colegiadoGuardado;

    if (sanitarioId != null && nombre != null && colegiado != null && mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => GuardiaScreen(
            apiUrl: widget.apiUrl,
            sanitarioId: sanitarioId,
            nombreSanitario: nombre,
            numeroColegiado: colegiado,
          ),
        ),
      );
    }
  }

  Future<void> _guardarSesion(Map<String, dynamic> data) async {
    setState(() {
      _sanitarioIdGuardado = data['sanitario_id']?.toString();
      _nombreGuardado = data['nombre']?.toString();
      _colegiadoGuardado = data['numero_colegiado']?.toString();
      _tieneSesionGuardada = _sanitarioIdGuardado != null &&
          _nombreGuardado != null &&
          _colegiadoGuardado != null;
    });
  }

  Future<void> _enviarFormulario() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _cargando = true);

    try {
      if (_esRegistro) {
        final res = await http.post(
          Uri.parse('${widget.apiUrl}/api/v1/sanitarios/registro'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'nombre': _nombreCtrl.text.trim(),
            'numero_colegiado': _colegiadoCtrl.text.trim(),
            'email': _emailCtrl.text.trim(),
            'password': _passCtrl.text,
          }),
        );

        if (res.statusCode == 200) {
          _mostrarMensaje('Registro completado. Ya puedes iniciar sesión.');
          setState(() => _esRegistro = false);
        } else {
          final err = jsonDecode(utf8.decode(res.bodyBytes));
          _mostrarMensaje(err['detail'] ?? 'Error en el registro');
        }
      } else {
        final res = await http.post(
          Uri.parse('${widget.apiUrl}/api/v1/sanitarios/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': _emailCtrl.text.trim(),
            'password': _passCtrl.text,
          }),
        );

        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          await _guardarSesion(data);

          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => GuardiaScreen(
                apiUrl: widget.apiUrl,
                sanitarioId: data['sanitario_id'],
                nombreSanitario: data['nombre'],
                numeroColegiado: data['numero_colegiado'],
              ),
            ),
          );
        } else {
          _mostrarMensaje('Email o contraseña incorrectos');
        }
      }
    } catch (e) {
      _mostrarMensaje('Error de conexión con el servidor: $e');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _mostrarMensaje(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_esRegistro ? 'Alta de Personal Sanitario' : 'Acceso Sanitario 112'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.local_hospital, size: 72, color: Colors.teal),
              const SizedBox(height: 20),

              // BOTÓN DE ACCESO RÁPIDO CON FACE ID SI HAY SESIÓN GUARDADA
              if (_tieneSesionGuardada && !_esRegistro) ...[
                Card(
                  color: Colors.teal.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          'Hola, $_nombreGuardado',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _autenticarConBiometria,
                            icon: const Icon(Icons.face),
                            label: const Text('Entrar con Face ID / Huella'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal.shade700,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 36),
              ],

              if (_esRegistro) ...[
                TextFormField(
                  controller: _nombreCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre y Apellidos',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  validator: (v) => v!.isEmpty ? 'Campo obligatorio' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _colegiadoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Número de Colegiado',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.badge),
                  ),
                  validator: (v) => v!.isEmpty ? 'Campo obligatorio' : null,
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico profesional',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.email),
                ),
                validator: (v) => v!.isEmpty ? 'Introduce tu email' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Contraseña',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.lock),
                ),
                validator: (v) => v!.length < 4 ? 'Mínimo 4 caracteres' : null,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _cargando ? null : _enviarFormulario,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
padding: const EdgeInsets.symmetric(vertical: 16),
),
child: _cargando
? const CircularProgressIndicator(color: Colors.white)
: Text(_esRegistro ? 'Registrarse' : 'Iniciar Sesión'),
),
TextButton(
onPressed: () => setState(() => _esRegistro = !_esRegistro),
child: Text(
_esRegistro
? '¿Ya tienes cuenta? Inicia sesión'
: '¿No estás registrado? Date de alta aquí',
),
),
],
),
),
),
);
}
}