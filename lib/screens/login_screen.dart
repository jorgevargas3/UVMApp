import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/app_config.dart';
import 'admin_screen.dart';
import 'alumno_screen.dart';
import 'profesor_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _cargando = false;
  String? _correoGuardado;
  String? _error;
  int _intentosFallidos = 0;

  @override
  void initState() {
    super.initState();
    _verificarSesionGuardada();
  }

  Future<void> _verificarSesionGuardada() async {
    final correo = await secureStorage.read(key: 'correo_institucional');
    if (!mounted) return;
    if (correo != null && correo.isNotEmpty) {
      setState(() => _correoGuardado = correo);
      if (!kIsWeb) {
        _desbloquearConBiometria();
      }
    }
  }

  Future<void> _desbloquearConBiometria() async {
    if (_correoGuardado == null) return;
    if (kIsWeb) {
      await _entrarConCorreo(_correoGuardado!);
      return;
    }

    setState(() => _error = null);
    try {
      final bool autenticado = await localAuth.authenticate(
        localizedReason:
            'Valida tu identidad con huella, rostro o PIN para entrar a Conexión Lince',
      );

      if (autenticado) {
        _intentosFallidos = 0;
        await _entrarConCorreo(_correoGuardado!);
      } else {
        await _registrarFalloBiometrico('Autenticación cancelada o fallida.');
      }
    } catch (e) {
      await _registrarFalloBiometrico('No se pudo validar la biometría: $e');
    }
  }

  Future<void> _registrarFalloBiometrico(String mensaje) async {
    _intentosFallidos++;
    if (_intentosFallidos >= 3) {
      await secureStorage.deleteAll();
      await entraOAuth.logout();
      if (!mounted) return;
      setState(() {
        _correoGuardado = null;
        _intentosFallidos = 0;
        _error =
            'Demasiados intentos fallidos. Inicia sesión nuevamente con Microsoft 365.';
      });
    } else {
      if (!mounted) return;
      setState(() {
        _error = '$mensaje (Intento $_intentosFallidos de 3)';
      });
    }
  }

  String? _extraerCorreoDeJwt(String jwt) {
    try {
      final partes = jwt.split('.');
      if (partes.length != 3) return null;
      final payload =
          utf8.decode(base64Url.decode(base64Url.normalize(partes[1])));
      final Map<String, dynamic> claims = jsonDecode(payload);
      return (claims['preferred_username'] ?? claims['email'] ?? claims['upn'])
          ?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _iniciarConMicrosoft365() async {
    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final resultado = await entraOAuth.login();
      resultado.fold(
        (fallo) {
          setState(
              () => _error = 'Error de Microsoft 365: ${fallo.toString()}');
        },
        (token) async {
          String? correo;
          final idToken = await entraOAuth.getIdToken();
          if (idToken != null) correo = _extraerCorreoDeJwt(idToken);

          final accessToken = await entraOAuth.getAccessToken();
          if (correo == null && accessToken != null) {
            final resGraph = await http.get(
              Uri.parse('https://graph.microsoft.com/v1.0/me'),
              headers: {'Authorization': 'Bearer $accessToken'},
            );
            if (resGraph.statusCode == 200) {
              final me = jsonDecode(resGraph.body);
              correo = (me['mail'] ?? me['userPrincipalName'])?.toString();
            }
          }

          if (correo == null || correo.isEmpty) {
            setState(() => _error =
                'No se pudo obtener el correo de la cuenta Microsoft 365.');
            return;
          }

          await secureStorage.write(key: 'correo_institucional', value: correo);
          if (accessToken != null) {
            await secureStorage.write(key: 'access_token', value: accessToken);
          }
          await _entrarConCorreo(correo);
        },
      );
    } catch (e) {
      setState(() => _error = 'Error al conectar con Entra ID: $e');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Widget _destinoPorRol(Map<String, dynamic> usuario) {
    switch (usuario['rol']) {
      case 'admin':
        return AdminHomeScreen(usuario: usuario);
      case 'profesor':
        return ProfesorHomeScreen(usuario: usuario);
      default:
        return AlumnoHomeScreen(usuario: usuario);
    }
  }

  Future<void> _entrarConCorreo(String correo) async {
    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final uri = Uri.parse(
          '$apiBaseUrl/api/perfil?correo=${Uri.encodeComponent(correo.trim())}');
      final res = await http
          .get(uri, headers: await authHeaders())
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final Map<String, dynamic> usuario = jsonDecode(res.body);
        await secureStorage.write(
            key: 'correo_institucional', value: usuario['correo']);
        await secureStorage.write(
            key: 'cache_usuario', value: jsonEncode(usuario));
        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => _destinoPorRol(usuario)),
        );
      } else if (res.statusCode == 401) {
        setState(() => _error =
            'Tu sesión de Microsoft 365 expiró. Inicia sesión nuevamente.');
      } else {
        final body = jsonDecode(res.body);
        setState(() =>
            _error = body['error'] ?? 'El correo $correo no está registrado.');
      }
    } catch (e) {
      final cache = await secureStorage.read(key: 'cache_usuario');
      if (cache != null && mounted) {
        final Map<String, dynamic> usuario = jsonDecode(cache);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Sin conexión: cargando datos guardados')),
        );
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => _destinoPorRol(usuario)),
        );
      } else {
        setState(() => _error = 'Error de conexión con el servidor: $e');
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _cambiarCuenta() async {
    await secureStorage.deleteAll();
    await entraOAuth.logout();
    setState(() {
      _correoGuardado = null;
      _intentosFallidos = 0;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 4,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.school, size: 64, color: Color(0xFFB71C1C)),
                  const SizedBox(height: 12),
                  const Text('Conexión Lince UVM',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    _correoGuardado != null
                        ? 'Sesión guardada: $_correoGuardado'
                        : 'Acceso institucional con Microsoft 365',
                    style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (_correoGuardado != null) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        onPressed: _cargando ? null : _desbloquearConBiometria,
                        icon: Icon(kIsWeb ? Icons.login : Icons.fingerprint,
                            size: 26),
                        label: Text(kIsWeb
                            ? 'Continuar con sesión guardada'
                            : 'Desbloquear con Huella / PIN'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _cargando ? null : _cambiarCuenta,
                      icon: const Icon(Icons.switch_account),
                      label: const Text('Usar otra cuenta Microsoft 365'),
                    ),
                  ] else ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0078D4)),
                        onPressed: _cargando ? null : _iniciarConMicrosoft365,
                        icon: _cargando
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.window),
                        label: const Text('Iniciar sesión con Microsoft 365'),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(_error!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
