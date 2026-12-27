import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/app_config.dart';

class PlataformaSimuladaScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  final String plataforma; // 'Blackboard' o 'Teams'

  const PlataformaSimuladaScreen({
    super.key,
    required this.usuario,
    required this.plataforma,
  });

  @override
  State<PlataformaSimuladaScreen> createState() =>
      _PlataformaSimuladaScreenState();
}

class _PlataformaSimuladaScreenState extends State<PlataformaSimuladaScreen> {
  List<dynamic> _tareasFiltradas = [];
  bool _cargando = true;

  bool get _esTeams => widget.plataforma == 'Teams';

  @override
  void initState() {
    super.initState();
    _cargarTareas();
  }

  Future<void> _cargarTareas() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    try {
      final res = await http.get(
        Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'),
        headers: await authHeaders(),
      );
      if (res.statusCode == 200) {
        final List<dynamic> todas = jsonDecode(res.body);
        _tareasFiltradas = todas
            .where((t) => (t['rubro'] ?? 'Blackboard') == widget.plataforma)
            .toList();
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _subirPdf(int tareaId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$apiBaseUrl/api/tareas/$tareaId/pdf'),
    );
    request.headers.addAll(await authHeaders());
    if (file.bytes != null) {
      request.files.add(
        http.MultipartFile.fromBytes('archivo', file.bytes!,
            filename: file.name),
      );
    } else if (file.path != null) {
      request.files
          .add(await http.MultipartFile.fromPath('archivo', file.path!));
    }

    final response = await request.send();
    if (!mounted) return;

    if (response.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF entregado en ${widget.plataforma}')),
      );
      _cargarTareas();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error al subir el PDF')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorTema =
        _esTeams ? const Color(0xFF464EB8) : const Color(0xFF262626);
    final u = widget.usuario;

    return Scaffold(
      appBar: AppBar(
        title: Text(_esTeams ? 'Microsoft Teams' : 'Blackboard Learn'),
        backgroundColor: colorTema,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Abrir portal web oficial',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => abrirEnlaceExterno(
              _esTeams
                  ? 'https://teams.microsoft.com'
                  : 'https://uvmonline.blackboard.com',
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarTareas),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _cargarTareas,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: colorTema.withValues(alpha: 0.08),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: colorTema.withValues(alpha: 0.3)),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: colorTema,
                        foregroundColor: Colors.white,
                        child: Icon(_esTeams ? Icons.groups : Icons.school),
                      ),
                      title: Text(
                        (u['nombre'] ?? '').toString(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${u['correo']}\n${_esTeams ? "Estado: Disponible • Equipos UVM" : "Sesión SSO activa • Cursos UVM"}',
                      ),
                      isThreeLine: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Actividades de ${widget.plataforma} (${_tareasFiltradas.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (_tareasFiltradas.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No tienes tareas pendientes en ${widget.plataforma}.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                    ..._tareasFiltradas.map((t) {
                      final tienePdf =
                          (t['archivo_pdf'] ?? '').toString().isNotEmpty;
                      final entregada = t['entregada'] == 1;
                      final retro =
                          (t['retroalimentacion'] ?? '').toString().trim();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: Icon(
                            entregada
                                ? Icons.check_circle
                                : Icons.assignment_outlined,
                            color: entregada ? Colors.green : colorTema,
                          ),
                          title: Text('${t['materia']} - ${t['titulo']}'),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  'Fecha límite: ${t['fecha_limite']} • Calif: ${t['calificacion']}'),
                              if (retro.isNotEmpty)
                                Text(
                                  'Retro: $retro',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.blueGrey[700],
                                      fontStyle: FontStyle.italic),
                                ),
                              if (tienePdf)
                                const Text('PDF entregado',
                                    style: TextStyle(
                                        fontSize: 12, color: Colors.green)),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tienePdf)
                                IconButton(
                                  tooltip: 'Ver PDF',
                                  icon: const Icon(Icons.picture_as_pdf,
                                      color: Colors.red),
                                  onPressed: () => abrirEnlaceConToken(
                                    '$apiBaseUrl/api/uploads/${t['archivo_pdf']}',
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Subir PDF',
                                icon: Icon(Icons.upload_file, color: colorTema),
                                onPressed: () => _subirPdf(t['id']),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
