import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const String apiBaseUrl = 'https://uvmapp.ursrvr.uk';

void main() {
  runApp(const ConexionLinceApp());
}

class ConexionLinceApp extends StatelessWidget {
  const ConexionLinceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Conexión Lince UVM',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB71C1C),
          primary: const Color(0xFFB71C1C),
        ),
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}

Future<void> abrirEnlaceExterno(String url) async {
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

// ============================================================================
// LOGIN
// ============================================================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _correoCtrl = TextEditingController();
  bool _cargando = false;
  String? _error;

  Future<void> _iniciarSesion() async {
    final correo = _correoCtrl.text.trim();
    if (correo.isEmpty) {
      setState(() => _error = 'Ingresa tu correo institucional.');
      return;
    }

    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final uri = Uri.parse('$apiBaseUrl/api/perfil?correo=${Uri.encodeComponent(correo)}');
      final res = await http.get(uri).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final Map<String, dynamic> usuario = jsonDecode(res.body);
        if (!mounted) return;

        Widget destino;
        switch (usuario['rol']) {
          case 'admin':
            destino = AdminHomeScreen(usuario: usuario);
            break;
          case 'profesor':
            destino = ProfesorHomeScreen(usuario: usuario);
            break;
          default:
            destino = AlumnoHomeScreen(usuario: usuario);
        }

        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => destino));
      } else {
        final body = jsonDecode(res.body);
        setState(() => _error = body['error'] ?? 'Usuario no encontrado.');
      }
    } catch (e) {
      setState(() => _error = 'Error de conexión con el servidor: $e');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.school, size: 64, color: Color(0xFFB71C1C)),
                  const SizedBox(height: 12),
                  const Text('Conexión Lince UVM', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Acceso unificado por correo institucional', style: TextStyle(color: Colors.grey[600])),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _correoCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Correo institucional',
                      hintText: 'usuario@ursrvr.uk',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _iniciarSesion(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _cargando ? null : _iniciarSesion,
                      icon: _cargando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.login),
                      label: const Text('Iniciar sesión'),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Divider(),
                  const Text('Accesos rápidos de prueba:', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: [
                      ActionChip(label: const Text('Admin'), onPressed: () => _correoCtrl.text = 'Admin@ursrvr.uk'),
                      ActionChip(label: const Text('Profesor'), onPressed: () => _correoCtrl.text = 'Romero.Luis@ursrvr.uk'),
                      ActionChip(label: const Text('Jorge'), onPressed: () => _correoCtrl.text = 'Jorge.Vargas@ursrvr.uk'),
                      ActionChip(label: const Text('Ana'), onPressed: () => _correoCtrl.text = 'Ana.Lopez@ursrvr.uk'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// VISTA ALUMNO (MATERIAS, PROMEDIO AUTOMÁTICO, TEAMS/BLACKBOARD Y CAE)
// ============================================================================
class AlumnoHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const AlumnoHomeScreen({super.key, required this.usuario});

  @override
  State<AlumnoHomeScreen> createState() => _AlumnoHomeScreenState();
}

class _AlumnoHomeScreenState extends State<AlumnoHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _boleta = [];
  List<dynamic> _tickets = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  Future<void> _cargarDatos() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    try {
      final resBoleta = await http.get(Uri.parse('$apiBaseUrl/api/alumnos/boleta?correo=$correo'));
      final resTickets = await http.get(Uri.parse('$apiBaseUrl/api/tickets?correo=$correo'));
      if (resBoleta.statusCode == 200) _boleta = jsonDecode(resBoleta.body);
      if (resTickets.statusCode == 200) _tickets = jsonDecode(resTickets.body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _subirPdf(int tareaId) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (files.isEmpty) return;

    final file = files.first;
    final bytes = await file.readAsBytes();
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$apiBaseUrl/api/tareas/$tareaId/pdf'),
    );
    request.files.add(
      http.MultipartFile.fromBytes('archivo', bytes, filename: file.name),
    );

    final response = await request.send();
    if (!mounted) return;

    if (response.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF subido y tarea marcada como entregada')),
      );
      _cargarDatos();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error al subir el PDF')),
      );
    }
  }

  void _mostrarDialogoTicket() {
    final descCtrl = TextEditingController();
    String categoria = 'Plataforma / Blackboard';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Nuevo Ticket CAE'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: categoria,
                items: const [
                  DropdownMenuItem(value: 'Plataforma / Blackboard', child: Text('Plataforma / Blackboard')),
                  DropdownMenuItem(value: 'Servicios Escolares', child: Text('Servicios Escolares')),
                  DropdownMenuItem(value: 'Soporte TI / Correo', child: Text('Soporte TI / Correo')),
                ],
                onChanged: (v) => setDialogState(() => categoria = v!),
                decoration: const InputDecoration(labelText: 'Categoría'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Descripción del problema',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (descCtrl.text.trim().isEmpty) return;
                await http.post(
                  Uri.parse('$apiBaseUrl/api/tickets'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'correo': widget.usuario['correo'],
                    'categoria': categoria,
                    'descripcion': descCtrl.text.trim(),
                  }),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                _cargarDatos();
              },
              child: const Text('Enviar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.usuario;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conexión Lince'),
        backgroundColor: const Color(0xFFB71C1C),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarDatos),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _tabIndex == 0
              ? RefreshIndicator(
                  onRefresh: _cargarDatos,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: const Color(0xFFB71C1C),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('CREDENCIAL DIGITAL UVM',
                                  style: TextStyle(color: Colors.white70, fontSize: 12, letterSpacing: 1.2)),
                              const SizedBox(height: 8),
                              Text(u['nombre'] ?? '',
                                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text('Matrícula: ${u['matricula'] ?? '-'}', style: const TextStyle(color: Colors.white)),
                              Text('${u['carrera'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                              Text('${u['campus'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlataformaSimuladaScreen(
                                      usuario: widget.usuario,
                                      plataforma: 'Teams',
                                    ),
                                  ),
                                ).then((_) => _cargarDatos());
                              },
                              icon: const Icon(Icons.video_call, color: Color(0xFF464EB8)),
                              label: const Text('Teams'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlataformaSimuladaScreen(
                                      usuario: widget.usuario,
                                      plataforma: 'Blackboard',
                                    ),
                                  ),
                                ).then((_) => _cargarDatos());
                              },
                              icon: const Icon(Icons.menu_book, color: Color(0xFF262626)),
                              label: const Text('Blackboard'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text('Mis Materias y Promedios', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      if (_boleta.isEmpty)
                        const Text('Aún no estás inscrito en ninguna materia.')
                      else
                        ..._boleta.map((m) {
                          final List<dynamic> tareas = m['tareas'] ?? [];
                          final esPractica = m['tipo'] == 'practica';
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ExpansionTile(
                              initiallyExpanded: true,
                              title: Text(m['nombre'], style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Docente: ${m['profesor_nombre']} • ${esPractica ? "Práctica" : "Teórica"}'),
                                  const SizedBox(height: 4),
                                  Text(
                                    'BB (${m['peso_blackboard']}%): ${m['promedio_blackboard']}  |  '
                                    'Teams (${m['peso_teams']}%): ${m['promedio_teams']}  |  '
                                    'Exam (${m['peso_examen']}%): ${m['promedio_examen']}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                                  ),
                                ],
                              ),
                              trailing: CircleAvatar(
                                backgroundColor: const Color(0xFFB71C1C),
                                foregroundColor: Colors.white,
                                radius: 22,
                                child: Text(
                                  '${m['promedio_final']}',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                ),
                              ),
                              children: [
                                if (tareas.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Text('Sin tareas asignadas en esta materia.'),
                                  )
                                else
                                  ...tareas.map((t) {
                                    final tienePdf = (t['archivo_pdf'] ?? '').toString().isNotEmpty;
                                    return ListTile(
                                      leading: Icon(
                                        t['entregada'] == 1 ? Icons.check_circle : Icons.pending_actions,
                                        color: t['entregada'] == 1 ? Colors.green : Colors.orange,
                                      ),
                                      title: Text('[${t['rubro']}] ${t['titulo']}'),
                                      subtitle: Text(
                                        'Entrega: ${t['fecha_limite']} • Calif: ${t['calificacion']}'
                                        '${tienePdf ? "\nArchivo PDF adjunto" : ""}',
                                      ),
                                      isThreeLine: tienePdf,
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (tienePdf)
                                            IconButton(
                                              tooltip: 'Ver PDF',
                                              icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
                                              onPressed: () => abrirEnlaceExterno('$apiBaseUrl/api/uploads/${t['archivo_pdf']}'),
                                            ),
                                          IconButton(
                                            tooltip: 'Subir PDF',
                                            icon: const Icon(Icons.upload_file, color: Colors.blue),
                                            onPressed: () => _subirPdf(t['id']),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _cargarDatos,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_tickets.isEmpty)
                        const Center(child: Text('No tienes tickets abiertos en el CAE.'))
                      else
                        ..._tickets.map((tk) => Card(
                              child: ListTile(
                                title: Text(tk['categoria'] ?? ''),
                                subtitle: Text('${tk['descripcion']}\nEstado: ${tk['estado']} (${tk['fecha_creacion']})'),
                                isThreeLine: true,
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: () async {
                                    await http.delete(Uri.parse('$apiBaseUrl/api/tickets/${tk['id']}'));
                                    _cargarDatos();
                                  },
                                ),
                              ),
                            )),
                    ],
                  ),
                ),
      floatingActionButton: _tabIndex == 1
          ? FloatingActionButton.extended(
              onPressed: _mostrarDialogoTicket,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo Ticket'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.school), label: 'Materias y Notas'),
          NavigationDestination(icon: Icon(Icons.support_agent), label: 'Soporte CAE'),
        ],
      ),
    );
  }
}

// ============================================================================
// VISTA PROFESOR (MATERIAS ASIGNADAS, RUBROS, CALENDARIO Y CALIFICAR / 10)
// ============================================================================
class ProfesorHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const ProfesorHomeScreen({super.key, required this.usuario});

  @override
  State<ProfesorHomeScreen> createState() => _ProfesorHomeScreenState();
}

class _ProfesorHomeScreenState extends State<ProfesorHomeScreen> {
  List<dynamic> _tareas = [];
  List<dynamic> _misMaterias = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    try {
      final resT = await http.get(Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'));
      final resM = await http.get(Uri.parse('$apiBaseUrl/api/materias?profesor_correo=$correo'));
      if (resT.statusCode == 200) _tareas = jsonDecode(resT.body);
      if (resM.statusCode == 200) _misMaterias = jsonDecode(resM.body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _dialogoNuevaTarea() {
    if (_misMaterias.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tienes materias asignadas. Pide al Admin que te asigne una.')),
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
                  onChanged: (v) => setDialogState(() => materiaIdSeleccionada = v!),
                  decoration: const InputDecoration(labelText: 'Materia asignada'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: rubroSeleccionado,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'Blackboard', child: Text('Blackboard (50%)')),
                    DropdownMenuItem(value: 'Teams', child: Text('Teams (20% - 30%)')),
                    DropdownMenuItem(value: 'Examen', child: Text('Examen (20% - 30%)')),
                  ],
                  onChanged: (v) => setDialogState(() => rubroSeleccionado = v!),
                  decoration: const InputDecoration(labelText: 'Rubro de evaluación'),
                ),
                const SizedBox(height: 12),
                TextField(controller: tituloCtrl, decoration: const InputDecoration(labelText: 'Título de la tarea')),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month, color: Color(0xFFB71C1C)),
                  title: const Text('Fecha límite'),
                  subtitle: Text(formatearFecha(fechaSeleccionada)),
                  trailing: const Text('Cambiar', style: TextStyle(color: Color(0xFFB71C1C))),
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
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (tituloCtrl.text.trim().isEmpty) return;
                final res = await http.post(
                  Uri.parse('$apiBaseUrl/api/tareas'),
                  headers: {'Content-Type': 'application/json'},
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
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err['error'] ?? 'Error')));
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

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Calificar a ${tarea['alumno_nombre']}'),
        content: Column(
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
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Calificación obtenida',
                hintText: 'Ej. 8.5',
                suffixText: '/ 10',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              final texto = califCtrl.text.trim();
              if (texto.isEmpty) return;

              final califFormateada = texto.contains('/') ? texto : '$texto / 10';

              await http.put(
                Uri.parse('$apiBaseUrl/api/tareas/${tarea['id']}'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({'calificacion': califFormateada}),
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
            onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _tareas.length,
              itemBuilder: (_, i) {
                final t = _tareas[i];
                final entregada = t['entregada'] == 1;
                final tienePdf = (t['archivo_pdf'] ?? '').toString().isNotEmpty;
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
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (tienePdf)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.picture_as_pdf, color: Colors.red, size: 18),
                                label: const Text('Ver PDF'),
                                onPressed: () => abrirEnlaceExterno('$apiBaseUrl/api/uploads/${t['archivo_pdf']}'),
                              ),
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.grade, size: 18),
                              label: const Text('Calificar'),
                              onPressed: () => _dialogoCalificar(t),
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                              label: const Text('Eliminar', style: TextStyle(color: Colors.red)),
                              onPressed: () async {
                                await http.delete(Uri.parse('$apiBaseUrl/api/tareas/${t['id']}'));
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _dialogoNuevaTarea,
        icon: const Icon(Icons.add),
        label: const Text('Nueva Tarea'),
      ),
    );
  }
}

// ============================================================================
// VISTA ADMIN (USUARIOS, MATERIAS + ASIGNACIÓN Y TICKETS CAE)
// ============================================================================
class AdminHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const AdminHomeScreen({super.key, required this.usuario});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _usuarios = [];
  List<dynamic> _materias = [];
  List<dynamic> _tickets = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final resU = await http.get(Uri.parse('$apiBaseUrl/api/usuarios'));
      final resM = await http.get(Uri.parse('$apiBaseUrl/api/materias'));
      final resT = await http.get(Uri.parse('$apiBaseUrl/api/tickets'));
      if (resU.statusCode == 200) _usuarios = jsonDecode(resU.body);
      if (resM.statusCode == 200) _materias = jsonDecode(resM.body);
      if (resT.statusCode == 200) _tickets = jsonDecode(resT.body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _dialogoUsuario({Map<String, dynamic>? existente}) {
    final nombreCtrl = TextEditingController(text: existente?['nombre'] ?? '');
    final correoCtrl = TextEditingController(text: existente?['correo'] ?? '');
    final matriculaCtrl = TextEditingController(text: existente?['matricula'] ?? '');
    final carreraCtrl = TextEditingController(text: existente?['carrera'] ?? '');
    String rol = existente?['rol'] ?? 'alumno';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existente == null ? 'Alta de Usuario' : 'Editar Usuario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nombreCtrl, decoration: const InputDecoration(labelText: 'Nombre completo')),
                TextField(controller: correoCtrl, decoration: const InputDecoration(labelText: 'Correo institucional')),
                DropdownButtonFormField<String>(
                  initialValue: rol,
                  items: const [
                    DropdownMenuItem(value: 'alumno', child: Text('Alumno')),
                    DropdownMenuItem(value: 'profesor', child: Text('Profesor')),
                    DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setDialogState(() => rol = v!),
                  decoration: const InputDecoration(labelText: 'Rol'),
                ),
                if (existente != null)
                  TextField(controller: matriculaCtrl, decoration: const InputDecoration(labelText: 'Matrícula / ID')),
                TextField(controller: carreraCtrl, decoration: const InputDecoration(labelText: 'Carrera / Área')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                final payload = {
                  'nombre': nombreCtrl.text.trim(),
                  'correo': correoCtrl.text.trim(),
                  'rol': rol,
                  'carrera': carreraCtrl.text.trim(),
                  if (existente != null) 'matricula': matriculaCtrl.text.trim(),
                };
                if (existente == null) {
                  await http.post(
                    Uri.parse('$apiBaseUrl/api/usuarios'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode(payload),
                  );
                } else {
                  await http.put(
                    Uri.parse('$apiBaseUrl/api/usuarios/${existente['id']}'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode(payload),
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _cargarTodo();
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  void _dialogoMateria({Map<String, dynamic>? existente}) {
    final profesores = _usuarios.where((u) => u['rol'] == 'profesor').toList();
    final nombreCtrl = TextEditingController(text: existente?['nombre'] ?? '');
    String tipo = existente?['tipo'] ?? 'practica';
    int? profesorId = existente?['profesor_id'] ?? (profesores.isNotEmpty ? profesores.first['id'] : null);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existente == null ? 'Nueva Materia' : 'Editar Materia'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nombreCtrl, decoration: const InputDecoration(labelText: 'Nombre de la materia')),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: tipo,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'practica', child: Text('Práctica (BB 50% / Teams 30% / Exam 20%)')),
                    DropdownMenuItem(value: 'teorica', child: Text('Teórica (BB 50% / Teams 20% / Exam 30%)')),
                  ],
                  onChanged: (v) => setDialogState(() => tipo = v!),
                  decoration: const InputDecoration(labelText: 'Tipo de materia'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: profesorId,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Sin profesor asignado')),
                    ...profesores.map((p) => DropdownMenuItem<int?>(value: p['id'], child: Text(p['nombre']))),
                  ],
                  onChanged: (v) => setDialogState(() => profesorId = v),
                  decoration: const InputDecoration(labelText: 'Profesor asignado'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (nombreCtrl.text.trim().isEmpty) return;
                final payload = {
                  'nombre': nombreCtrl.text.trim(),
                  'tipo': tipo,
                  'profesor_id': profesorId,
                };
                if (existente == null) {
                  await http.post(
                    Uri.parse('$apiBaseUrl/api/materias'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode(payload),
                  );
                } else {
                  await http.put(
                    Uri.parse('$apiBaseUrl/api/materias/${existente['id']}'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode(payload),
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _cargarTodo();
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  void _dialogoInscribirAlumnos(Map<String, dynamic> materia) {
    final alumnos = _usuarios.where((u) => u['rol'] == 'alumno').toList();
    final Set<int> seleccionados = Set<int>.from(materia['alumno_ids'] ?? []);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Alumnos en ${materia['nombre']}'),
          content: SizedBox(
            width: double.maxFinite,
            child: alumnos.isEmpty
                ? const Text('No hay alumnos registrados.')
                : ListView(
                    shrinkWrap: true,
                    children: alumnos.map((a) {
                      final int id = a['id'];
                      return CheckboxListTile(
                        value: seleccionados.contains(id),
                        title: Text(a['nombre']),
                        subtitle: Text(a['matricula'] ?? ''),
                        onChanged: (checked) {
                          setDialogState(() {
                            if (checked == true) {
                              seleccionados.add(id);
                            } else {
                              seleccionados.remove(id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                await http.post(
                  Uri.parse('$apiBaseUrl/api/materias/${materia['id']}/inscripciones'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({'alumno_ids': seleccionados.toList()}),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                _cargarTodo();
              },
              child: const Text('Guardar lista'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel Administrador'),
        backgroundColor: const Color(0xFFB71C1C),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarTodo),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _tabIndex == 0
              ? ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _usuarios.length,
                  itemBuilder: (_, i) {
                    final u = _usuarios[i];
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(child: Text((u['rol'] as String)[0].toUpperCase())),
                        title: Text(u['nombre'] ?? ''),
                        subtitle: Text('${u['correo']}\nRol: ${u['rol']} • Matrícula: ${u['matricula'] ?? '-'}'),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: () => _dialogoUsuario(existente: u),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () async {
                                await http.delete(Uri.parse('$apiBaseUrl/api/usuarios/${u['id']}'));
                                _cargarTodo();
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                )
              : _tabIndex == 1
                  ? ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _materias.length,
                      itemBuilder: (_, i) {
                        final m = _materias[i];
                        final numAlumnos = (m['alumno_ids'] as List?)?.length ?? 0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m['nombre'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                const SizedBox(height: 4),
                                Text(
                                  'Tipo: ${m['tipo'] == 'practica' ? 'Práctica' : 'Teórica'} '
                                  '(BB ${m['peso_blackboard']}% • Teams ${m['peso_teams']}% • Exam ${m['peso_examen']}%)',
                                ),
                                Text('Profesor: ${m['profesor_nombre'] ?? 'Sin asignar'} • Inscritos: $numAlumnos'),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    FilledButton.tonalIcon(
                                      icon: const Icon(Icons.group_add, size: 18),
                                      label: const Text('Alumnos'),
                                      onPressed: () => _dialogoInscribirAlumnos(m),
                                    ),
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.edit, size: 18),
                                      label: const Text('Editar'),
                                      onPressed: () => _dialogoMateria(existente: m),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                                      label: const Text('Eliminar', style: TextStyle(color: Colors.red)),
                                      onPressed: () async {
                                        await http.delete(Uri.parse('$apiBaseUrl/api/materias/${m['id']}'));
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
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _tickets.length,
                      itemBuilder: (_, i) {
                        final tk = _tickets[i];
                        return Card(
                          child: ListTile(
                            title: Text('${tk['categoria']} (${tk['alumno_nombre']})'),
                            subtitle: Text('${tk['descripcion']}\nEstado actual: ${tk['estado']}'),
                            isThreeLine: true,
                            trailing: PopupMenuButton<String>(
                              onSelected: (nuevoEstado) async {
                                await http.put(
                                  Uri.parse('$apiBaseUrl/api/tickets/${tk['id']}'),
                                  headers: {'Content-Type': 'application/json'},
                                  body: jsonEncode({'estado': nuevoEstado}),
                                );
                                _cargarTodo();
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'Abierto', child: Text('Marcar Abierto')),
                                PopupMenuItem(value: 'En revisión', child: Text('Marcar En revisión')),
                                PopupMenuItem(value: 'Cerrado', child: Text('Marcar Cerrado')),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () => _dialogoUsuario(),
              icon: const Icon(Icons.person_add),
              label: const Text('Nuevo Usuario'),
            )
          : _tabIndex == 1
              ? FloatingActionButton.extended(
                  onPressed: () => _dialogoMateria(),
                  icon: const Icon(Icons.add),
                  label: const Text('Nueva Materia'),
                )
              : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.people), label: 'Usuarios'),
          NavigationDestination(icon: Icon(Icons.book), label: 'Materias'),
          NavigationDestination(icon: Icon(Icons.support_agent), label: 'Tickets CAE'),
        ],
      ),
    );
  }
}

// ============================================================================
// PANTALLA SIMULADA DE BLACKBOARD / TEAMS (SESIÓN PRECARGADA)
// ============================================================================
class PlataformaSimuladaScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  final String plataforma; // 'Blackboard' o 'Teams'

  const PlataformaSimuladaScreen({
    super.key,
    required this.usuario,
    required this.plataforma,
  });

  @override
  State<PlataformaSimuladaScreen> createState() => _PlataformaSimuladaScreenState();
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
      final res = await http.get(Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'));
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
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (files.isEmpty) return;

    final file = files.first;
    final bytes = await file.readAsBytes();
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$apiBaseUrl/api/tareas/$tareaId/pdf'),
    );
    request.files.add(
      http.MultipartFile.fromBytes('archivo', bytes, filename: file.name),
    );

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
    final colorTema = _esTeams ? const Color(0xFF464EB8) : const Color(0xFF262626);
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
              _esTeams ? 'https://teams.microsoft.com' : 'https://uvmonline.blackboard.com',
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
                        u['nombre'] ?? '',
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
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
                      final tienePdf = (t['archivo_pdf'] ?? '').toString().isNotEmpty;
                      final entregada = t['entregada'] == 1;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: Icon(
                            entregada ? Icons.check_circle : Icons.assignment_outlined,
                            color: entregada ? Colors.green : colorTema,
                          ),
                          title: Text('${t['materia']} - ${t['titulo']}'),
                          subtitle: Text(
                            'Fecha límite: ${t['fecha_limite']} • Calif: ${t['calificacion']}'
                            '${tienePdf ? "\nPDF entregado" : ""}',
                          ),
                          isThreeLine: tienePdf,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tienePdf)
                                IconButton(
                                  tooltip: 'Ver PDF',
                                  icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
                                  onPressed: () => abrirEnlaceExterno(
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