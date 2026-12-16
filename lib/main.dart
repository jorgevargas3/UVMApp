import 'dart:convert';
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
          seedColor: const Color(0xFFB71C1C), // Rojo institucional UVM
          primary: const Color(0xFFB71C1C),
        ),
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}

// ============================================================================
// PANTALLA DE LOGIN (SIMULA ENLACE CON ENTRA ID POR CORREO INSTITUCIONAL)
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

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => destino),
        );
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
                  const Text(
                    'Conexión Lince UVM',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Acceso unificado por correo institucional',
                    style: TextStyle(color: Colors.grey[600]),
                  ),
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
                      ActionChip(
                        label: const Text('Admin'),
                        onPressed: () => _correoCtrl.text = 'Admin@ursrvr.uk',
                      ),
                      ActionChip(
                        label: const Text('Profesor'),
                        onPressed: () => _correoCtrl.text = 'Romero.Luis@ursrvr.uk',
                      ),
                      ActionChip(
                        label: const Text('Jorge'),
                        onPressed: () => _correoCtrl.text = 'Jorge.Vargas@ursrvr.uk',
                      ),
                      ActionChip(
                        label: const Text('Ana'),
                        onPressed: () => _correoCtrl.text = 'Ana.Lopez@ursrvr.uk',
                      ),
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
// VISTA ALUMNO (CREDENCIAL, ACCESOS RÁPIDOS, TAREAS Y TICKETS CAE)
// ============================================================================
class AlumnoHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const AlumnoHomeScreen({super.key, required this.usuario});

  @override
  State<AlumnoHomeScreen> createState() => _AlumnoHomeScreenState();
}

class _AlumnoHomeScreenState extends State<AlumnoHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _tareas = [];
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
      final resTareas = await http.get(Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'));
      final resTickets = await http.get(Uri.parse('$apiBaseUrl/api/tickets?correo=$correo'));
      if (resTareas.statusCode == 200) _tareas = jsonDecode(resTareas.body);
      if (resTickets.statusCode == 200) _tickets = jsonDecode(resTickets.body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _toggleEntrega(Map<String, dynamic> tarea) async {
    final nuevoEstado = (tarea['entregada'] == 1) ? 0 : 1;
    await http.put(
      Uri.parse('$apiBaseUrl/api/tareas/${tarea['id']}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'entregada': nuevoEstado}),
    );
    _cargarDatos();
  }

  Future<void> _abrirEnlace(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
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
                value: categoria,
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
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            ),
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
                      // Credencial digital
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
                              Text('Matrícula: ${u['matricula'] ?? '-'}',
                                  style: const TextStyle(color: Colors.white)),
                              Text('${u['carrera'] ?? ''}',
                                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
                              Text('${u['campus'] ?? ''}',
                                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Accesos rápidos
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _abrirEnlace('https://teams.microsoft.com'),
                              icon: const Icon(Icons.video_call),
                              label: const Text('Teams'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _abrirEnlace('https://uvm.blackboard.com'),
                              icon: const Icon(Icons.menu_book),
                              label: const Text('Blackboard'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text('Mis Tareas y Calificaciones',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      if (_tareas.isEmpty)
                        const Text('No tienes tareas asignadas.')
                      else
                        ..._tareas.map((t) => Card(
                              child: CheckboxListTile(
                                value: t['entregada'] == 1,
                                onChanged: (_) => _toggleEntrega(t),
                                title: Text('${t['materia']} - ${t['titulo']}'),
                                subtitle: Text('Entrega: ${t['fecha_limite']} • Calif: ${t['calificacion']}'),
                              ),
                            )),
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
          NavigationDestination(icon: Icon(Icons.assignment), label: 'Inicio y Tareas'),
          NavigationDestination(icon: Icon(Icons.support_agent), label: 'Soporte CAE'),
        ],
      ),
    );
  }
}

// ============================================================================
// VISTA PROFESOR (ASIGNAR TAREAS Y CALIFICAR)
// ============================================================================
class ProfesorHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const ProfesorHomeScreen({super.key, required this.usuario});

  @override
  State<ProfesorHomeScreen> createState() => _ProfesorHomeScreenState();
}

class _ProfesorHomeScreenState extends State<ProfesorHomeScreen> {
  List<dynamic> _tareas = [];
  bool _cargando = true;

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
      if (res.statusCode == 200) _tareas = jsonDecode(res.body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _dialogoNuevaTarea() {
    final materiaCtrl = TextEditingController();
    final tituloCtrl = TextEditingController();
    final fechaCtrl = TextEditingController(text: 'Próximo viernes');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Asignar tarea a todos los alumnos'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: materiaCtrl, decoration: const InputDecoration(labelText: 'Materia')),
            TextField(controller: tituloCtrl, decoration: const InputDecoration(labelText: 'Título de la tarea')),
            TextField(controller: fechaCtrl, decoration: const InputDecoration(labelText: 'Fecha límite')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              if (materiaCtrl.text.trim().isEmpty || tituloCtrl.text.trim().isEmpty) return;
              await http.post(
                Uri.parse('$apiBaseUrl/api/tareas'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'materia': materiaCtrl.text.trim(),
                  'titulo': tituloCtrl.text.trim(),
                  'fecha_limite': fechaCtrl.text.trim(),
                  'profesor_correo': widget.usuario['correo'],
                  'para_todos': true,
                }),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _cargarTareas();
            },
            child: const Text('Asignar'),
          ),
        ],
      ),
    );
  }

  void _dialogoCalificar(Map<String, dynamic> tarea) {
    final califCtrl = TextEditingController(text: tarea['calificacion'] ?? 'Pendiente');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Calificar a ${tarea['alumno_nombre']}'),
        content: TextField(
          controller: califCtrl,
          decoration: const InputDecoration(labelText: 'Calificación (ej. 9.5 / 10)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              await http.put(
                Uri.parse('$apiBaseUrl/api/tareas/${tarea['id']}'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({'calificacion': califCtrl.text.trim()}),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _cargarTareas();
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
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarTareas),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            ),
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
                return Card(
                  child: ListTile(
                    leading: Icon(
                      entregada ? Icons.check_circle : Icons.pending_actions,
                      color: entregada ? Colors.green : Colors.orange,
                    ),
                    title: Text('${t['materia']} - ${t['titulo']}'),
                    subtitle: Text(
                      'Alumno: ${t['alumno_nombre']}\nEstado: ${entregada ? "Entregada" : "Pendiente"} • Calif: ${t['calificacion']}',
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.grade, color: Colors.blue),
                          onPressed: () => _dialogoCalificar(t),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () async {
                            await http.delete(Uri.parse('$apiBaseUrl/api/tareas/${t['id']}'));
                            _cargarTareas();
                          },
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
// VISTA ADMIN (CRUD DE USUARIOS Y GESTIÓN DE TICKETS CAE)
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
      final resT = await http.get(Uri.parse('$apiBaseUrl/api/tickets'));
      if (resU.statusCode == 200) _usuarios = jsonDecode(resU.body);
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
                  value: rol,
                  items: const [
                    DropdownMenuItem(value: 'alumno', child: Text('Alumno')),
                    DropdownMenuItem(value: 'profesor', child: Text('Profesor')),
                    DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setDialogState(() => rol = v!),
                  decoration: const InputDecoration(labelText: 'Rol'),
                ),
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
                  'matricula': matriculaCtrl.text.trim(),
                  'carrera': carreraCtrl.text.trim(),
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
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            ),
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
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.people), label: 'Usuarios'),
          NavigationDestination(icon: Icon(Icons.support_agent), label: 'Tickets CAE'),
        ],
      ),
    );
  }
}