import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/app_config.dart';
import '../widgets/horario_grid.dart';
import 'teams_screen.dart';

class ProfesorHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const ProfesorHomeScreen({super.key, required this.usuario});

  @override
  State<ProfesorHomeScreen> createState() => _ProfesorHomeScreenState();
}

class _ProfesorHomeScreenState extends State<ProfesorHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _tareas = [];
  List<dynamic> _misMaterias = [];
  bool _cargando = true;
  bool _modoOffline = false;

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    try {
      final headers = await authHeaders();
      final res = await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'),
            headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/materias?profesor_correo=$correo'),
            headers: headers),
      ]).timeout(const Duration(seconds: 8));

      if (!mounted) return;
      if (res[0].statusCode == 200) {
        _tareas = jsonDecode(res[0].body);
        await secureStorage.write(
            key: 'cache_prof_tareas', value: res[0].body);
      }
      if (res[1].statusCode == 200) {
        _misMaterias = jsonDecode(res[1].body);
        await secureStorage.write(
            key: 'cache_prof_materias', value: res[1].body);
      }
      setState(() => _modoOffline = false);
    } catch (_) {
      final t = await secureStorage.read(key: 'cache_prof_tareas');
      final m = await secureStorage.read(key: 'cache_prof_materias');
      if (!mounted) return;
      setState(() {
        _modoOffline = true;
        if (t != null) _tareas = jsonDecode(t);
        if (m != null) _misMaterias = jsonDecode(m);
      });
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _dialogoNuevaTarea() {
    if (_misMaterias.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'No tienes materias asignadas. Pide al Admin que te asigne una.')),
      );
      return;
    }

    int materiaIdSeleccionada = _misMaterias.first['id'];
    String rubroSeleccionado = 'Blackboard';
    final tituloCtrl = TextEditingController();
    DateTime fechaSeleccionada = DateTime.now().add(const Duration(days: 3));

    String formatearFecha(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Nueva tarea para alumnos inscritos'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: materiaIdSeleccionada,
                  isExpanded: true,
                  items: _misMaterias
                      .map((m) => DropdownMenuItem<int>(
                            value: m['id'],
                            child: Text('${m['nombre']} (${m['tipo']})'),
                          ))
                      .toList(),
                  onChanged: (v) =>
                      setDialogState(() => materiaIdSeleccionada = v!),
                  decoration:
                      const InputDecoration(labelText: 'Materia asignada'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: rubroSeleccionado,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                        value: 'Blackboard', child: Text('Blackboard (50%)')),
                    DropdownMenuItem(
                        value: 'Teams', child: Text('Teams (20% - 30%)')),
                    DropdownMenuItem(
                        value: 'Examen', child: Text('Examen (20% - 30%)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => rubroSeleccionado = v!),
                  decoration:
                      const InputDecoration(labelText: 'Rubro de evaluación'),
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: tituloCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Título de la tarea')),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month,
                      color: Color(0xFFB71C1C)),
                  title: const Text('Fecha límite'),
                  subtitle: Text(formatearFecha(fechaSeleccionada)),
                  trailing: const Text('Cambiar',
                      style: TextStyle(color: Color(0xFFB71C1C))),
                  onTap: () async {
                    final elegida = await showDatePicker(
                      context: ctx,
                      initialDate: fechaSeleccionada,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (elegida != null) {
                      setDialogState(() => fechaSeleccionada = elegida);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (tituloCtrl.text.trim().isEmpty) return;
                final res = await http.post(
                  Uri.parse('$apiBaseUrl/api/tareas'),
                  headers: await authHeaders(esJson: true),
                  body: jsonEncode({
                    'materia_id': materiaIdSeleccionada,
                    'rubro': rubroSeleccionado,
                    'titulo': tituloCtrl.text.trim(),
                    'fecha_limite': formatearFecha(fechaSeleccionada),
                    'profesor_correo': widget.usuario['correo'],
                  }),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && res.statusCode != 201) {
                  final err = jsonDecode(res.body);
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(err['error'] ?? 'Error')));
                }
                _cargarTodo();
              },
              child: const Text('Asignar'),
            ),
          ],
        ),
      ),
    );
  }

  void _dialogoCalificar(Map<String, dynamic> tarea) {
    final califActual = (tarea['calificacion'] ?? '').toString();
    final valorInicial = califActual == 'Pendiente'
        ? ''
        : califActual.split('/').first.trim();
    final califCtrl = TextEditingController(text: valorInicial);
    final retroCtrl =
        TextEditingController(text: tarea['retroalimentacion'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Calificar a ${tarea['alumno_nombre']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${tarea['materia']} [${tarea['rubro']}] - ${tarea['titulo']}',
                style: TextStyle(color: Colors.grey[700], fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: califCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Calificación obtenida',
                  hintText: 'Ej. 8.5',
                  suffixText: '/ 10',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: retroCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Retroalimentación / Comentarios',
                  hintText: 'Escribe observaciones para el alumno...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              final texto = califCtrl.text.trim();
              if (texto.isEmpty) return;

              final califFormateada =
                  texto.contains('/') ? texto : '$texto / 10';

              await http.put(
                Uri.parse('$apiBaseUrl/api/tareas/${tarea['id']}'),
                headers: await authHeaders(esJson: true),
                body: jsonEncode({
                  'calificacion': califFormateada,
                  'retroalimentacion': retroCtrl.text.trim(),
                }),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _cargarTodo();
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Widget _construirHorarioDocente() {
    final proximaClase = _misMaterias.isNotEmpty
        ? Map<String, dynamic>.from(_misMaterias.first)
        : null;

    return RefreshIndicator(
      onRefresh: _cargarTodo,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_modoOffline)
            const Card(
              color: Colors.amberAccent,
              child: ListTile(
                leading: Icon(Icons.wifi_off),
                title: Text('Modo sin conexión (datos en caché)'),
              ),
            ),
          if (proximaClase != null) ...[
            const Text('Próxima Clase a Impartir',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.schedule, color: Color(0xFFB71C1C)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            proximaClase['nombre'],
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        Chip(
                          label: Text(proximaClase['modalidad'] ?? 'En línea',
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('Horario: ${proximaClase['horario'] ?? 'Por definir'}'),
                    Text('Salón: ${proximaClase['salon'] ?? 'Virtual'}'),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF464EB8)),
                        icon: const Icon(Icons.video_call),
                        label: const Text('Iniciar sesión en Teams'),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TeamsReunionSimuladaScreen(
                                usuario: widget.usuario,
                                materia: proximaClase,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          const Text('Mi Horario Docente',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          HorarioGridWidget(
            usuario: widget.usuario,
            materias: _misMaterias,
            mensajeVacio: 'No tienes materias asignadas todavía.',
          ),
        ],
      ),
    );
  }

  Widget _construirTareasDocente() {
    if (_tareas.isEmpty) {
      return const Center(child: Text('No hay tareas asignadas aún.'));
    }

    return RefreshIndicator(
      onRefresh: _cargarTodo,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _tareas.length,
        itemBuilder: (_, i) {
          final t = _tareas[i];
          final entregada = t['entregada'] == 1;
          final tienePdf = (t['archivo_pdf'] ?? '').toString().isNotEmpty;
          final retro = (t['retroalimentacion'] ?? '').toString().trim();
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        entregada ? Icons.check_circle : Icons.pending_actions,
                        color: entregada ? Colors.green : Colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${t['materia']} [${t['rubro']}] - ${t['titulo']}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('Alumno: ${t['alumno_nombre']}'),
                  Text(
                    'Estado: ${entregada ? "Entregada" : "Pendiente"} • Calif: ${t['calificacion']}',
                    style: TextStyle(color: Colors.grey[700]),
                  ),
                  if (retro.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Retro: $retro',
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.blueGrey[700],
                            fontStyle: FontStyle.italic),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (tienePdf)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.picture_as_pdf,
                              color: Colors.red, size: 18),
                          label: const Text('Ver PDF'),
                          onPressed: () => abrirEnlaceConToken(
                              '$apiBaseUrl/api/uploads/${t['archivo_pdf']}'),
                        ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.grade, size: 18),
                        label: const Text('Calificar'),
                        onPressed: () => _dialogoCalificar(t),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.red, size: 18),
                        label: const Text('Eliminar',
                            style: TextStyle(color: Colors.red)),
                        onPressed: () async {
                          await http.delete(
                            Uri.parse('$apiBaseUrl/api/tareas/${t['id']}'),
                            headers: await authHeaders(),
                          );
                          _cargarTodo();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Docente: ${widget.usuario['nombre']}'),
        backgroundColor: const Color(0xFFB71C1C),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarTodo),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => cerrarSesionGlobal(context),
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : (_tabIndex == 0
              ? _construirHorarioDocente()
              : _construirTareasDocente()),
      floatingActionButton: _tabIndex == 1
          ? FloatingActionButton.extended(
              onPressed: _dialogoNuevaTarea,
              icon: const Icon(Icons.add),
              label: const Text('Nueva Tarea'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Mi Horario'),
          NavigationDestination(
              icon: Icon(Icons.assignment), label: 'Tareas y Notas'),
        ],
      ),
    );
  }
}
