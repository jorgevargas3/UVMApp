import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../services/app_config.dart';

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
      final headers = await authHeaders();
      final res = await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/usuarios'), headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/materias'), headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/tickets'), headers: headers),
      ]);
      if (res[0].statusCode == 200) _usuarios = jsonDecode(res[0].body);
      if (res[1].statusCode == 200) _materias = jsonDecode(res[1].body);
      if (res[2].statusCode == 200) _tickets = jsonDecode(res[2].body);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _mostrarCredencialesCreadas(
      String correo, String? passwordTemp, String? entraError) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green),
            SizedBox(width: 8),
            Expanded(child: Text('Usuario creado')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Comparte estas credenciales con el usuario:'),
            const SizedBox(height: 12),
            SelectableText('Correo: $correo',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            if (passwordTemp != null) ...[
              SelectableText(
                'Contraseña temporal: $passwordTemp',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, color: Color(0xFFB71C1C)),
              ),
              const SizedBox(height: 8),
              Text(
                'Microsoft 365 le pedirá cambiar esta contraseña en su primer inicio de sesión.',
                style: TextStyle(fontSize: 12, color: Colors.grey[700]),
              ),
            ] else ...[
              Text(
                'Guardado en la app, pero no se creó en Entra ID${entraError != null ? ": $entraError" : "."}',
                style: const TextStyle(fontSize: 12, color: Colors.orange),
              ),
            ],
          ],
        ),
        actions: [
          if (passwordTemp != null)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.copy),
              label: const Text('Copiar'),
              onPressed: () {
                Clipboard.setData(ClipboardData(
                    text: 'Correo: $correo\nContraseña temporal: $passwordTemp'));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('Credenciales copiadas al portapapeles')),
                );
              },
            ),
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
        ],
      ),
    );
  }

  void _dialogoUsuario({Map<String, dynamic>? existente}) {
    final nombreCtrl = TextEditingController(text: existente?['nombre'] ?? '');
    final correoCtrl = TextEditingController(text: existente?['correo'] ?? '');
    final matriculaCtrl =
        TextEditingController(text: existente?['matricula'] ?? '');
    final carreraCtrl = TextEditingController(
        text: existente?['carrera'] ?? 'Ing. en Sistemas Computacionales');
    String rol = existente?['rol'] ?? 'alumno';
    bool activo = (existente?['activo'] ?? 1) == 1;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title:
              Text(existente == null ? 'Alta de Usuario' : 'Editar Usuario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nombreCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Nombre completo')),
                TextField(
                    controller: correoCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Correo institucional (@ursrvr.uk)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: rol,
                  items: const [
                    DropdownMenuItem(value: 'alumno', child: Text('Alumno')),
                    DropdownMenuItem(
                        value: 'profesor', child: Text('Profesor')),
                    DropdownMenuItem(
                        value: 'admin', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setDialogState(() => rol = v!),
                  decoration: const InputDecoration(labelText: 'Rol'),
                ),
                if (existente != null)
                  TextField(
                      controller: matriculaCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Matrícula / ID')),
                TextField(
                    controller: carreraCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Carrera / Área')),
                if (existente != null) ...[
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:
                        Text(activo ? 'Cuenta activa' : 'Cuenta deshabilitada'),
                    subtitle: Text(
                      activo
                          ? 'Puede iniciar sesión en la app y Entra ID'
                          : 'Bloqueada en la app y Microsoft 365',
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: activo,
                    onChanged: (v) => setDialogState(() => activo = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                final payload = {
                  'nombre': nombreCtrl.text.trim(),
                  'correo': correoCtrl.text.trim(),
                  'rol': rol,
                  'carrera': carreraCtrl.text.trim(),
                  if (existente != null) 'matricula': matriculaCtrl.text.trim(),
                  if (existente != null) 'activo': activo,
                };
                if (existente == null) {
                  final res = await http.post(
                    Uri.parse('$apiBaseUrl/api/usuarios'),
                    headers: await authHeaders(esJson: true),
                    body: jsonEncode(payload),
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (res.statusCode == 201 && mounted) {
                    final data = jsonDecode(res.body);
                    _mostrarCredencialesCreadas(
                      data['correo'] ?? correoCtrl.text.trim(),
                      data['password_temporal'],
                      data['entra_error'],
                    );
                  }
                } else {
                  await http.put(
                    Uri.parse('$apiBaseUrl/api/usuarios/${existente['id']}'),
                    headers: await authHeaders(esJson: true),
                    body: jsonEncode(payload),
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                }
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
    final horarioCtrl = TextEditingController(
        text: existente?['horario'] ?? 'Lun y Mié 18:00 - 20:00');
    final salonCtrl =
        TextEditingController(text: existente?['salon'] ?? 'Virtual');
    final teamsCtrl = TextEditingController(
        text: existente?['teams_url'] ?? 'https://teams.microsoft.com');
    String tipo = existente?['tipo'] ?? 'practica';
    String modalidad = existente?['modalidad'] ?? 'En línea';
    int? profesorId = existente?['profesor_id'] ??
        (profesores.isNotEmpty ? profesores.first['id'] : null);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existente == null ? 'Nueva Materia' : 'Editar Materia'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nombreCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Nombre de la materia')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: tipo,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                        value: 'practica',
                        child: Text('Práctica (BB 50% / Teams 30% / Exam 20%)')),
                    DropdownMenuItem(
                        value: 'teorica',
                        child: Text('Teórica (BB 50% / Teams 20% / Exam 30%)')),
                  ],
                  onChanged: (v) => setDialogState(() => tipo = v!),
                  decoration:
                      const InputDecoration(labelText: 'Tipo de materia'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: profesorId,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem<int?>(
                        value: null, child: Text('Sin profesor asignado')),
                    ...profesores.map((p) => DropdownMenuItem<int?>(
                        value: p['id'], child: Text(p['nombre']))),
                  ],
                  onChanged: (v) => setDialogState(() => profesorId = v),
                  decoration:
                      const InputDecoration(labelText: 'Profesor asignado'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: modalidad,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'En línea', child: Text('En línea')),
                    DropdownMenuItem(
                        value: 'Presencial', child: Text('Presencial')),
                    DropdownMenuItem(value: 'Mixta', child: Text('Mixta')),
                  ],
                  onChanged: (v) => setDialogState(() => modalidad = v!),
                  decoration: const InputDecoration(labelText: 'Modalidad'),
                ),
                TextField(
                    controller: horarioCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Horario (ej. Lun y Mié 18:00)')),
                TextField(
                    controller: salonCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Salón / Edificio')),
                TextField(
                    controller: teamsCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Enlace de Teams')),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (nombreCtrl.text.trim().isEmpty) return;
                final payload = {
                  'nombre': nombreCtrl.text.trim(),
                  'tipo': tipo,
                  'profesor_id': profesorId,
                  'modalidad': modalidad,
                  'horario': horarioCtrl.text.trim(),
                  'salon': salonCtrl.text.trim(),
                  'teams_url': teamsCtrl.text.trim(),
                };
                if (existente == null) {
                  await http.post(
                    Uri.parse('$apiBaseUrl/api/materias'),
                    headers: await authHeaders(esJson: true),
                    body: jsonEncode(payload),
                  );
                } else {
                  await http.put(
                    Uri.parse('$apiBaseUrl/api/materias/${existente['id']}'),
                    headers: await authHeaders(esJson: true),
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
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                await http.post(
                  Uri.parse(
                      '$apiBaseUrl/api/materias/${materia['id']}/inscripciones'),
                  headers: await authHeaders(esJson: true),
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
            onPressed: () => cerrarSesionGlobal(context),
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
                    final bool activo = (u['activo'] ?? 1) == 1;
                    return Card(
                      color: activo ? null : Colors.grey[200],
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              activo ? const Color(0xFFB71C1C) : Colors.grey,
                          foregroundColor: Colors.white,
                          child: Text((u['rol'] as String)[0].toUpperCase()),
                        ),
                        title: Text(
                          u['nombre'] ?? '',
                          style: TextStyle(
                            decoration:
                                activo ? null : TextDecoration.lineThrough,
                            color: activo ? null : Colors.grey[700],
                          ),
                        ),
                        subtitle: Text(
                          '${u['correo']}\nRol: ${u['rol']} • Matrícula: ${u['matricula'] ?? '-'}${activo ? '' : ' • DESHABILITADA'}',
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: () => _dialogoUsuario(existente: u),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red),
                              onPressed: () async {
                                await http.delete(
                                  Uri.parse(
                                      '$apiBaseUrl/api/usuarios/${u['id']}'),
                                  headers: await authHeaders(),
                                );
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
                        final numAlumnos =
                            (m['alumno_ids'] as List?)?.length ?? 0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m['nombre'],
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16)),
                                const SizedBox(height: 4),
                                Text(
                                  'Tipo: ${m['tipo'] == 'practica' ? 'Práctica' : 'Teórica'} '
                                  '(BB ${m['peso_blackboard']}% • Teams ${m['peso_teams']}% • Exam ${m['peso_examen']}%)',
                                ),
                                Text(
                                    '${m['modalidad'] ?? 'En línea'} • ${m['horario'] ?? ''} • Salón: ${m['salon'] ?? ''}'),
                                Text(
                                    'Profesor: ${m['profesor_nombre'] ?? 'Sin asignar'} • Inscritos: $numAlumnos'),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    FilledButton.tonalIcon(
                                      icon: const Icon(Icons.group_add,
                                          size: 18),
                                      label: const Text('Alumnos'),
                                      onPressed: () =>
                                          _dialogoInscribirAlumnos(m),
                                    ),
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.edit, size: 18),
                                      label: const Text('Editar'),
                                      onPressed: () =>
                                          _dialogoMateria(existente: m),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.delete_outline,
                                          color: Colors.red, size: 18),
                                      label: const Text('Eliminar',
                                          style: TextStyle(color: Colors.red)),
                                      onPressed: () async {
                                        await http.delete(
                                          Uri.parse(
                                              '$apiBaseUrl/api/materias/${m['id']}'),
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
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _tickets.length,
                      itemBuilder: (_, i) {
                        final tk = _tickets[i];
                        final tieneEvidencia =
                            (tk['evidencia'] ?? '').toString().isNotEmpty;
                        return Card(
                          child: ListTile(
                            title: Text(
                                '${tk['categoria']} (${tk['alumno_nombre']})'),
                            subtitle: Text(
                              '${tk['descripcion']}\nEstado actual: ${tk['estado']}'
                              '${tieneEvidencia ? "\nCon evidencia adjunta" : ""}',
                            ),
                            isThreeLine: true,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (tieneEvidencia)
                                  IconButton(
                                    tooltip: 'Ver evidencia',
                                    icon: const Icon(Icons.attachment,
                                        color: Colors.green),
                                    onPressed: () => abrirEnlaceConToken(
                                        '$apiBaseUrl/api/uploads/${tk['evidencia']}'),
                                  ),
                                PopupMenuButton<String>(
                                  onSelected: (nuevoEstado) async {
                                    await http.put(
                                      Uri.parse(
                                          '$apiBaseUrl/api/tickets/${tk['id']}'),
                                      headers: await authHeaders(esJson: true),
                                      body: jsonEncode({'estado': nuevoEstado}),
                                    );
                                    _cargarTodo();
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                        value: 'Abierto',
                                        child: Text('Marcar Abierto')),
                                    PopupMenuItem(
                                        value: 'En revisión',
                                        child: Text('Marcar En revisión')),
                                    PopupMenuItem(
                                        value: 'Cerrado',
                                        child: Text('Marcar Cerrado')),
                                  ],
                                ),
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
          NavigationDestination(
              icon: Icon(Icons.support_agent), label: 'Tickets CAE'),
        ],
      ),
    );
  }
}
