import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/app_config.dart';
import '../widgets/horario_grid.dart';
import 'plataforma_screen.dart';
import 'teams_screen.dart';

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
  bool _modoOffline = false;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  Future<void> _cargarDatos() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    try {
      final headers = await authHeaders();
      final res = await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/alumnos/boleta?correo=$correo'),
            headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/tickets?correo=$correo'),
            headers: headers),
      ]).timeout(const Duration(seconds: 8));

      if (!mounted) return;
      if (res[0].statusCode == 200) {
        final boletaData = jsonDecode(res[0].body);
        await secureStorage.write(key: 'cache_boleta', value: res[0].body);
        final ticketsData =
            res[1].statusCode == 200 ? jsonDecode(res[1].body) : _tickets;
        if (res[1].statusCode == 200) {
          await secureStorage.write(key: 'cache_tickets', value: res[1].body);
        }

        // Recolectar tareas de todas las materias para notificaciones locales (RF-07)
        final List<dynamic> todasTareas = [];
        for (final m in boletaData) {
          final List<dynamic> lista = m['tareas'] ?? [];
          for (final t in lista) {
            final copia = Map<String, dynamic>.from(t);
            copia['materia'] = m['nombre'];
            todasTareas.add(copia);
          }
        }

        setState(() {
          _modoOffline = false;
          _boleta = boletaData;
          _tickets = ticketsData;
        });
        notificarTareasProximas(todasTareas);
      }
    } catch (_) {
      final b = await secureStorage.read(key: 'cache_boleta');
      final tk = await secureStorage.read(key: 'cache_tickets');
      if (!mounted) return;
      setState(() {
        _modoOffline = true;
        if (b != null) _boleta = jsonDecode(b);
        if (tk != null) _tickets = jsonDecode(tk);
      });
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _abrirReunionTeams(Map<String, dynamic> materia) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeamsReunionSimuladaScreen(
          usuario: widget.usuario,
          materia: materia,
        ),
      ),
    );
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
        const SnackBar(
            content: Text('PDF subido y tarea marcada como entregada')),
      );
      _cargarDatos();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error al subir el PDF')),
      );
    }
  }

  Future<void> _subirEvidenciaTicket(int ticketId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$apiBaseUrl/api/tickets/$ticketId/evidencia'),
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
        const SnackBar(content: Text('Evidencia adjuntada al ticket')),
      );
      _cargarDatos();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error al subir evidencia')),
      );
    }
  }

  void _mostrarDialogoTicket() {
    final descCtrl = TextEditingController();
    String categoria = 'Plataforma / Blackboard';
    PlatformFile? archivoAdjunto;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Nueva solicitud CAE'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: categoria,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                        value: 'Plataforma / Blackboard',
                        child: Text('Plataforma / Blackboard')),
                    DropdownMenuItem(
                        value: 'Servicios Escolares',
                        child: Text('Servicios Escolares')),
                    DropdownMenuItem(
                        value: 'Pagos y Colegiaturas',
                        child: Text('Pagos y Colegiaturas')),
                    DropdownMenuItem(
                        value: 'Soporte TI / Correo',
                        child: Text('Soporte TI / Correo')),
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
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final res = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
                      withData: true,
                    );
                    if (res != null && res.files.isNotEmpty) {
                      setDialogState(() => archivoAdjunto = res.files.first);
                    }
                  },
                  icon: const Icon(Icons.attach_file),
                  label: Text(
                    archivoAdjunto == null
                        ? 'Adjuntar captura o PDF (opcional)'
                        : 'Adjunto: ${archivoAdjunto!.name}',
                    overflow: TextOverflow.ellipsis,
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
                if (descCtrl.text.trim().isEmpty) return;
                final res = await http.post(
                  Uri.parse('$apiBaseUrl/api/tickets'),
                  headers: await authHeaders(esJson: true),
                  body: jsonEncode({
                    'correo': widget.usuario['correo'],
                    'categoria': categoria,
                    'descripcion': descCtrl.text.trim(),
                  }),
                );

                if (res.statusCode == 201 && archivoAdjunto != null) {
                  final body = jsonDecode(res.body);
                  final int ticketId = body['id'];
                  final req = http.MultipartRequest(
                    'POST',
                    Uri.parse('$apiBaseUrl/api/tickets/$ticketId/evidencia'),
                  );
                  req.headers.addAll(await authHeaders());
                  if (archivoAdjunto!.bytes != null) {
                    req.files.add(http.MultipartFile.fromBytes(
                        'archivo', archivoAdjunto!.bytes!,
                        filename: archivoAdjunto!.name));
                  } else if (archivoAdjunto!.path != null) {
                    req.files.add(await http.MultipartFile.fromPath(
                        'archivo', archivoAdjunto!.path!));
                  }
                  await req.send();
                }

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

  Widget _construirInicio() {
    final u = widget.usuario;
    final proximaClase =
        _boleta.isNotEmpty ? Map<String, dynamic>.from(_boleta.first) : null;

    return RefreshIndicator(
      onRefresh: _cargarDatos,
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

          // Saludo y acceso rápido a credencial
          Card(
            color: const Color(0xFFB71C1C),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              title: Text(
                'Hola, ${u['nombre'] ?? ''}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Matrícula: ${u['matricula'] ?? '-'}\n${u['carrera'] ?? ''}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
              trailing: IconButton(
                tooltip: 'Ver Credencial',
                icon: const Icon(Icons.badge, color: Colors.white, size: 32),
                onPressed: () => setState(() => _tabIndex = 1),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Próxima clase
          if (proximaClase != null) ...[
            const Text('Próxima Clase',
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
                    Text(
                        'Salón / Ubicación: ${proximaClase['salon'] ?? 'Virtual'}'),
                    Text('Docente: ${proximaClase['profesor_nombre']}'),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF464EB8)),
                        icon: const Icon(Icons.video_call),
                        label: const Text('Unirse a Teams'),
                        onPressed: () => _abrirReunionTeams(proximaClase),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Accesos integrados a Teams y Blackboard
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
                  icon: const Icon(Icons.groups, color: Color(0xFF464EB8)),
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

          // Mi Horario en cuadrícula (reutilizable)
          const Text('Mi Horario',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          HorarioGridWidget(usuario: widget.usuario, materias: _boleta),
          const SizedBox(height: 16),

          // Materias y Promedios
          const Text('Mis Materias y Promedios',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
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
                  title: Text(m['nombre'],
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          'Docente: ${m['profesor_nombre']} • ${esPractica ? "Práctica" : "Teórica"}'),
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
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold),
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
                        final tienePdf =
                            (t['archivo_pdf'] ?? '').toString().isNotEmpty;
                        final retro =
                            (t['retroalimentacion'] ?? '').toString().trim();
                        return ListTile(
                          leading: Icon(
                            t['entregada'] == 1
                                ? Icons.check_circle
                                : Icons.pending_actions,
                            color: t['entregada'] == 1
                                ? Colors.green
                                : Colors.orange,
                          ),
                          title: Text('[${t['rubro']}] ${t['titulo']}'),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  'Entrega: ${t['fecha_limite']} • Calif: ${t['calificacion']}'),
                              if (retro.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Retroalimentación: $retro',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.blueGrey[700],
                                        fontStyle: FontStyle.italic),
                                  ),
                                ),
                              if (tienePdf)
                                const Text('Archivo PDF adjunto',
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
                                      '$apiBaseUrl/api/uploads/${t['archivo_pdf']}'),
                                ),
                              IconButton(
                                tooltip: 'Subir PDF',
                                icon: const Icon(Icons.upload_file,
                                    color: Colors.blue),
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
    );
  }

  Widget _construirCredencial() {
    final u = widget.usuario;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          elevation: 6,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                color: const Color(0xFFB71C1C),
                padding:
                    const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                child: const Column(
                  children: [
                    Icon(Icons.school, color: Colors.white, size: 42),
                    SizedBox(height: 6),
                    Text(
                      'UNIVERSIDAD DEL VALLE DE MÉXICO',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1),
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      'CREDENCIAL DIGITAL ESTUDIANTIL',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 42,
                      backgroundColor: Color(0xFFFFEBEE),
                      child: Icon(Icons.person,
                          size: 48, color: Color(0xFFB71C1C)),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      u['nombre'] ?? '',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Chip(
                      label: Text('ESTUDIANTE ACTIVO • ${u['matricula'] ?? '-'}'),
                      backgroundColor: const Color(0xFFFFEBEE),
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.menu_book,
                          color: Color(0xFFB71C1C)),
                      title: const Text('Programa Académico'),
                      subtitle: Text(u['carrera'] ?? ''),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.location_on,
                          color: Color(0xFFB71C1C)),
                      title: const Text('Campus'),
                      subtitle: Text(u['campus'] ?? 'Campus San Rafael'),
                    ),
                    ListTile(
                      dense: true,
                      leading:
                          const Icon(Icons.email, color: Color(0xFFB71C1C)),
                      title: const Text('Correo Institucional'),
                      subtitle: Text(u['correo'] ?? ''),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.qr_code_2, size: 110),
                          Text(
                            'ID DE ACCESO: ${u['matricula'] ?? '-'}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.5,
                                fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirCAE() {
    return RefreshIndicator(
      onRefresh: _cargarDatos,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Centro de Atención al Estudiante (CAE)',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_tickets.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No tienes solicitudes abiertas en el CAE.',
                    textAlign: TextAlign.center),
              ),
            )
          else
            ..._tickets.map((tk) {
              final tieneEvidencia =
                  (tk['evidencia'] ?? '').toString().isNotEmpty;
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text(tk['categoria'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '${tk['descripcion']}\nEstado: ${tk['estado']} (${tk['fecha_creacion']})'
                    '${tieneEvidencia ? "\nEvidencia adjunta" : ""}',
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
                      IconButton(
                        tooltip: 'Subir evidencia',
                        icon:
                            const Icon(Icons.upload_file, color: Colors.blue),
                        onPressed: () => _subirEvidenciaTicket(tk['id']),
                      ),
                      IconButton(
                        tooltip: 'Eliminar',
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.red),
                        onPressed: () async {
                          await http.delete(
                            Uri.parse('$apiBaseUrl/api/tickets/${tk['id']}'),
                            headers: await authHeaders(),
                          );
                          _cargarDatos();
                        },
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _construirMenu() {
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Servicios y Documentos',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading:
                const Icon(Icons.picture_as_pdf, color: Color(0xFFB71C1C)),
            title: const Text('Descargar Boleta Semestral (PDF)'),
            subtitle:
                const Text('Genera y descarga tus calificaciones oficiales'),
            trailing: const Icon(Icons.download),
            onTap: () => abrirEnlaceConToken(
                '$apiBaseUrl/api/alumnos/boleta/pdf?correo=$correo'),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Mi Horario Completo',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_boleta.isEmpty)
          const Text('Sin materias inscritas.')
        else
          ..._boleta.map((m) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: Icon(
                    (m['modalidad'] ?? 'En línea') == 'Presencial'
                        ? Icons.apartment
                        : Icons.laptop_mac,
                    color: const Color(0xFFB71C1C),
                  ),
                  title: Text(m['nombre'],
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '${m['horario'] ?? 'Por definir'}\n'
                    '${m['modalidad'] ?? 'En línea'} • Salón: ${m['salon'] ?? 'Virtual'}\n'
                    'Docente: ${m['profesor_nombre']}',
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: 'Unirse a Teams',
                    icon: const Icon(Icons.video_call,
                        color: Color(0xFF464EB8)),
                    onPressed: () =>
                        _abrirReunionTeams(Map<String, dynamic>.from(m)),
                  ),
                ),
              )),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => cerrarSesionGlobal(context),
          icon: const Icon(Icons.logout, color: Colors.red),
          label:
              const Text('Cerrar sesión', style: TextStyle(color: Colors.red)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_cargando) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      switch (_tabIndex) {
        case 0:
          body = _construirInicio();
          break;
        case 1:
          body = _construirCredencial();
          break;
        case 2:
          body = _construirCAE();
          break;
        default:
          body = _construirMenu();
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Conexión Lince'),
        backgroundColor: const Color(0xFFB71C1C),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarDatos),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => cerrarSesionGlobal(context),
          ),
        ],
      ),
      body: body,
      floatingActionButton: _tabIndex == 2
          ? FloatingActionButton.extended(
              onPressed: _mostrarDialogoTicket,
              icon: const Icon(Icons.add),
              label: const Text('Nueva solicitud'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Inicio'),
          NavigationDestination(icon: Icon(Icons.badge), label: 'Credencial'),
          NavigationDestination(icon: Icon(Icons.support_agent), label: 'CAE'),
          NavigationDestination(icon: Icon(Icons.menu), label: 'Menú'),
        ],
      ),
    );
  }
}
