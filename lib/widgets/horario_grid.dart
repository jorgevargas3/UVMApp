import 'package:flutter/material.dart';

import '../screens/teams_screen.dart';

class HorarioGridWidget extends StatelessWidget {
  final Map<String, dynamic> usuario;
  final List<dynamic> materias;
  final String mensajeVacio;

  const HorarioGridWidget({
    super.key,
    required this.usuario,
    required this.materias,
    this.mensajeVacio = 'Sin clases registradas en tu horario.',
  });

  void _abrirTeams(BuildContext context, Map<String, dynamic> materia) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeamsReunionSimuladaScreen(
          usuario: usuario,
          materia: materia,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (materias.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(mensajeVacio, textAlign: TextAlign.center),
        ),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: materias.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.85,
      ),
      itemBuilder: (_, i) {
        final m = Map<String, dynamic>.from(materias[i]);
        final modalidad = (m['modalidad'] ?? 'En línea').toString();
        final esPresencial = modalidad == 'Presencial';
        final colorAcento =
            esPresencial ? const Color(0xFFB71C1C) : const Color(0xFF464EB8);

        return Card(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: colorAcento.withValues(alpha: 0.25)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      esPresencial ? Icons.apartment : Icons.laptop_mac,
                      size: 16,
                      color: colorAcento,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        modalidad,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: colorAcento,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (m['nombre'] ?? '').toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  (m['horario'] ?? 'Por definir').toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                ),
                const SizedBox(height: 2),
                Text(
                  'Salón: ${m['salon'] ?? 'Virtual'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 30,
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.video_call, size: 15),
                    label:
                        const Text('Unirse', style: TextStyle(fontSize: 12)),
                    onPressed: () => _abrirTeams(context, m),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
