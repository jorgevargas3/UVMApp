import 'package:flutter/material.dart';

import '../services/app_config.dart';

class TeamsReunionSimuladaScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  final Map<String, dynamic> materia;

  const TeamsReunionSimuladaScreen({
    super.key,
    required this.usuario,
    required this.materia,
  });

  @override
  State<TeamsReunionSimuladaScreen> createState() =>
      _TeamsReunionSimuladaScreenState();
}

class _TeamsReunionSimuladaScreenState
    extends State<TeamsReunionSimuladaScreen> {
  bool _microfonoActivo = false;
  bool _camaraActiva = false;
  bool _enLlamada = false;

  String _iniciales(String nombre) {
    final partes = nombre.trim().split(RegExp(r'\s+'));
    if (partes.isEmpty || partes.first.isEmpty) return 'U';
    if (partes.length == 1) return partes.first[0].toUpperCase();
    return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.materia;
    final u = widget.usuario;
    final esProfesor = u['rol'] == 'profesor';
    final nombreSesion =
        '${m['nombre'] ?? 'Clase'} - ${m['horario'] ?? 'Sesión en vivo'}';

    return Scaffold(
      backgroundColor: const Color(0xFF1F1F1F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF292929),
        foregroundColor: Colors.white,
        title: const Text('Microsoft Teams'),
        actions: [
          IconButton(
            tooltip: 'Abrir en Teams real',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => abrirEnlaceExterno(
              (m['teams_url'] ?? 'https://teams.microsoft.com').toString(),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF292929),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.video_call, color: Color(0xFF7B83EB)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          nombreSesion,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Docente: ${m['profesor_nombre'] ?? u['nombre'] ?? 'Por asignar'} • ${m['modalidad'] ?? 'En línea'}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFF141414),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _enLlamada
                        ? const Color(0xFF5B5FC7)
                        : Colors.white12,
                    width: _enLlamada ? 2 : 1,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: _camaraActiva
                          ? Colors.teal
                          : const Color(0xFF5B5FC7),
                      child: _camaraActiva
                          ? const Icon(Icons.videocam,
                              size: 42, color: Colors.white)
                          : Text(
                              _iniciales((u['nombre'] ?? 'U').toString()),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      (u['nombre'] ?? '').toString(),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _enLlamada
                          ? (esProfesor
                              ? 'Sesión iniciada como Organizador • Esperando alumnos'
                              : 'Conectado a la sesión • En espera del organizador')
                          : (_camaraActiva
                              ? 'Cámara activada'
                              : 'Cámara desactivada'),
                      style: TextStyle(
                        color: _enLlamada ? Colors.greenAccent : Colors.white60,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (_enLlamada) ...[
                      const SizedBox(height: 12),
                      const Chip(
                        backgroundColor: Color(0xFF292929),
                        avatar: Icon(Icons.people,
                            color: Colors.white70, size: 18),
                        label: Text('1 participante en sala',
                            style: TextStyle(color: Colors.white70)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _camaraActiva
                        ? const Color(0xFF5B5FC7)
                        : const Color(0xFF333333),
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(
                      _camaraActiva ? Icons.videocam : Icons.videocam_off,
                      color: Colors.white),
                  onPressed: () =>
                      setState(() => _camaraActiva = !_camaraActiva),
                ),
                const SizedBox(width: 16),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _microfonoActivo
                        ? const Color(0xFF5B5FC7)
                        : const Color(0xFF333333),
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(_microfonoActivo ? Icons.mic : Icons.mic_off,
                      color: Colors.white),
                  onPressed: () =>
                      setState(() => _microfonoActivo = !_microfonoActivo),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _enLlamada
                      ? Colors.red[700]
                      : const Color(0xFF5B5FC7),
                ),
                icon: Icon(_enLlamada ? Icons.call_end : Icons.login),
                label: Text(_enLlamada
                    ? 'Salir de la reunión'
                    : (esProfesor ? 'Iniciar sesión' : 'Unirse ahora')),
                onPressed: () {
                  if (_enLlamada) {
                    Navigator.pop(context);
                  } else {
                    setState(() => _enLlamada = true);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
