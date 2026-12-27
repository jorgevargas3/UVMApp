import 'dart:convert';
import 'package:aad_oauth/aad_oauth.dart';
import 'package:aad_oauth/model/config.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher.dart';

const String apiBaseUrl = 'https://uvmapp.ursrvr.uk';
const FlutterSecureStorage secureStorage = FlutterSecureStorage();

// IDs DE AZURE PORTAL (ENTRA ID)
const String entraTenantId = 'be3819ba-6dcd-4cca-a2d8-8478e8f10d92';
const String entraClientId = '9cba53cb-b29d-4ff9-9095-49c174430f2c';

Future<Map<String, String>> _authHeaders({bool esJson = false}) async {
  final token = await secureStorage.read(key: 'access_token');
  return {
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    if (esJson) 'Content-Type': 'application/json',
  };
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final LocalAuthentication localAuth = LocalAuthentication();

final Config entraConfig = Config(
  tenant: entraTenantId,
  clientId: entraClientId,
  scope: 'openid profile email offline_access User.Read',
  redirectUri: 'https://login.live.com/oauth20_desktop.srf',
  navigatorKey: navigatorKey,
);
final AadOAuth entraOAuth = AadOAuth(entraConfig);

void main() {
  runApp(const ConexionLinceApp());
}

class ConexionLinceApp extends StatelessWidget {
  const ConexionLinceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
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
  try {
    final abierto = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!abierto) {
      debugPrint('No se pudo abrir el enlace: $url');
    }
  } catch (e) {
    debugPrint('Error al abrir enlace: $e');
  }
}

Future<void> cerrarSesionGlobal(BuildContext context) async {
  await secureStorage.deleteAll();
  await entraOAuth.logout();
  if (!context.mounted) return;
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}

// ============================================================================
// LOGIN (MICROSOFT ENTRA ID + BIOMETRÍA / PIN + ALMACENAMIENTO CIFRADO)
// ============================================================================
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
          setState(() => _error = 'Error de Microsoft 365: ${fallo.toString()}');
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

  Future<void> _entrarConCorreo(String correo) async {
    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final uri = Uri.parse(
          '$apiBaseUrl/api/perfil?correo=${Uri.encodeComponent(correo.trim())}');
      final res = await http
          .get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final Map<String, dynamic> usuario = jsonDecode(res.body);
        await secureStorage.write(
            key: 'correo_institucional', value: usuario['correo']);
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
            context, MaterialPageRoute(builder: (_) => destino));
      } else if (res.statusCode == 401) {
        setState(() => _error =
            'Tu sesión de Microsoft 365 expiró. Inicia sesión nuevamente.');
      } else {
        final body = jsonDecode(res.body);
        setState(() =>
            _error = body['error'] ?? 'El correo $correo no está registrado.');
      }
    } catch (e) {
      setState(() => _error = 'Error de conexión con el servidor: $e');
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
                        icon: const Icon(Icons.fingerprint, size: 26),
                        label: const Text('Desbloquear con Huella / PIN'),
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

// ============================================================================
// VISTA ALUMNO (4 PESTAÑAS: INICIO, CREDENCIAL, CAE, MENÚ)
// ============================================================================
class AlumnoHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const AlumnoHomeScreen({super.key, required this.usuario});

  @override
  State<AlumnoHomeScreen> createState() => _AlumnoHomeScreenState();
}

class _AlumnoHomeScreenState extends State<AlumnoHomeScreen> {
  int _tabIndex = 0;
  List<dynamic> _horarios = [];
  List<dynamic> _materias = [];
  List<dynamic> _tareas = [];
  List<dynamic> _cae = [];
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
      final headers = await _authHeaders();
      final res = await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/horarios?correo=$correo'),
            headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/materias?correo=$correo'),
            headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'),
            headers: headers),
        http.get(Uri.parse('$apiBaseUrl/api/cae?correo=$correo'),
            headers: headers),
      ]);
      if (!mounted) return;
      setState(() {
        if (res[0].statusCode == 200) _horarios = jsonDecode(res[0].body);
        if (res[1].statusCode == 200) _materias = jsonDecode(res[1].body);
        if (res[2].statusCode == 200) _tareas = jsonDecode(res[2].body);
        if (res[3].statusCode == 200) _cae = jsonDecode(res[3].body);
      });
    } catch (_) {}
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _subirEntregaPdf(int tareaId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    final req = http.MultipartRequest(
        'POST', Uri.parse('$apiBaseUrl/api/tareas/$tareaId/entregar'));
    req.headers.addAll(await _authHeaders());
    if (file.bytes != null) {
      req.files.add(http.MultipartFile.fromBytes('archivo', file.bytes!,
          filename: file.name));
    } else if (file.path != null) {
      req.files.add(await http.MultipartFile.fromPath('archivo', file.path!));
    }

    final streamed = await req.send();
    if (!mounted) return;
    if (streamed.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF entregado correctamente')));
      _cargarTodo();
    }
  }

  Future<void> _nuevaSolicitudCae() async {
    final asuntoCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    PlatformFile? evidencia;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Nueva Solicitud CAE'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: asuntoCtrl,
                    decoration: const InputDecoration(labelText: 'Asunto')),
                TextField(
                  controller: descCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Descripción'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.attach_file),
                  label: Text(evidencia != null
                      ? evidencia!.name
                      : 'Adjuntar evidencia (PDF/Imagen)'),
                  onPressed: () async {
                    final res =
                        await FilePicker.platform.pickFiles(withData: true);
                    if (res != null && res.files.isNotEmpty) {
                      setDlg(() => evidencia = res.files.first);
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
                final req = http.MultipartRequest(
                    'POST', Uri.parse('$apiBaseUrl/api/cae'));
                req.headers.addAll(await _authHeaders());
                req.fields['alumno_correo'] = widget.usuario['correo'];
                req.fields['asunto'] = asuntoCtrl.text.trim();
                req.fields['descripcion'] = descCtrl.text.trim();
                if (evidencia?.bytes != null) {
                  req.files.add(http.MultipartFile.fromBytes(
                      'evidencia', evidencia!.bytes!,
                      filename: evidencia!.name));
                } else if (evidencia?.path != null) {
                  req.files.add(await http.MultipartFile.fromPath(
                      'evidencia', evidencia!.path!));
                }
                await req.send();
                if (ctx.mounted) Navigator.pop(ctx);
                _cargarTodo();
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
    final tabs = [
      _buildInicio(),
      _buildCredencial(),
      _buildCae(),
      _buildMenu()
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conexión Lince UVM'),
        backgroundColor: const Color(0xFFB71C1C),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _cargarTodo),
          IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () => cerrarSesionGlobal(context)),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : tabs[_tabIndex],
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

  Widget _buildInicio() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Hola, ${widget.usuario['nombre']}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        Text('${widget.usuario['carrera']} • ${widget.usuario['semestre']}',
            style: TextStyle(color: Colors.grey[700])),
        const SizedBox(height: 16),
        const Text('Horario de Clases',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._horarios.map((h) => Card(
              child: ListTile(
                leading: const Icon(Icons.schedule, color: Color(0xFFB71C1C)),
                title: Text(h['materia']),
                subtitle: Text(
                    '${h['dia']} ${h['hora_inicio']} - ${h['hora_fin']} • Salón ${h['salon']}'),
                trailing: IconButton(
                  icon: const Icon(Icons.video_call, color: Color(0xFF4B53BC)),
                  tooltip: 'Unirse a Teams',
                  onPressed: () => abrirEnlaceExterno(h['teams_url']),
                ),
              ),
            )),
        const SizedBox(height: 16),
        const Text('Materias y Promedios',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._materias.map((m) => Card(
              child: ListTile(
                title: Text(m['nombre']),
                subtitle:
                    Text('Tipo: ${m['tipo']} • Plataforma: ${m['plataforma']}'),
                trailing: CircleAvatar(
                  backgroundColor: const Color(0xFFB71C1C),
                  foregroundColor: Colors.white,
                  child: Text('${m['promedio'] ?? '-'}'),
                ),
              ),
            )),
        const SizedBox(height: 16),
        const Text('Tareas (Blackboard / Teams)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._tareas.map((t) => Card(
              child: ListTile(
                title: Text(t['titulo']),
                subtitle: Text(
                  '${t['materia']} (${t['plataforma']})\nLímite: ${t['fecha_limite']} • Estado: ${t['estado']}'
                  '${t['calificacion'] != null ? '\nCalificación: ${t['calificacion']} - ${t['retroalimentacion'] ?? ''}' : ''}',
                ),
                isThreeLine: true,
                trailing: t['estado'] == 'Pendiente'
                    ? IconButton(
                        icon: const Icon(Icons.upload_file,
                            color: Color(0xFFB71C1C)),
                        tooltip: 'Subir PDF',
                        onPressed: () => _subirEntregaPdf(t['id']),
                      )
                    : const Icon(Icons.check_circle, color: Colors.green),
              ),
            )),
      ],
    );
  }

  Widget _buildCredencial() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Card(
          elevation: 6,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                colors: [Color(0xFFB71C1C), Color(0xFF7F0000)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('CREDENCIAL DIGITAL UVM',
                    style:
                        TextStyle(color: Colors.white70, letterSpacing: 1.5)),
                const SizedBox(height: 16),
                const CircleAvatar(
                    radius: 40,
                    backgroundColor: Colors.white,
                    child:
                        Icon(Icons.person, size: 48, color: Color(0xFFB71C1C))),
                const SizedBox(height: 12),
                Text(widget.usuario['nombre'],
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold)),
                Text('Matrícula: ${widget.usuario['matricula']}',
                    style: const TextStyle(color: Colors.white)),
                Text('${widget.usuario['carrera']}',
                    style: const TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center),
                Text('${widget.usuario['campus']}',
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.qr_code_2,
                      size: 110, color: Colors.black87),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCae() {
    return Scaffold(
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _cae.length,
        itemBuilder: (_, i) {
          final c = _cae[i];
          return Card(
            child: ListTile(
              title: Text(c['asunto']),
              subtitle: Text('${c['descripcion']}\nFecha: ${c['fecha']}'),
              isThreeLine: true,
              trailing: Chip(label: Text(c['estado'])),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nuevaSolicitudCae,
        icon: const Icon(Icons.add),
        label: const Text('Solicitud CAE'),
      ),
    );
  }

  Widget _buildMenu() {
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFB71C1C)),
          title: const Text('Descargar Boleta Semestral (PDF)'),
          onTap: () async {
            final token = await secureStorage.read(key: 'access_token') ?? '';
            abrirEnlaceExterno(
                '$apiBaseUrl/api/boleta?correo=$correo&token=$token');
          },
        ),
        ListTile(
          leading: const Icon(Icons.school, color: Colors.black87),
          title: const Text('Abrir Blackboard'),
          onTap: () => abrirEnlaceExterno('https://uvmonline.blackboard.com'),
        ),
        ListTile(
          leading: const Icon(Icons.groups, color: Color(0xFF4B53BC)),
          title: const Text('Abrir Microsoft Teams'),
          onTap: () => abrirEnlaceExterno('https://teams.microsoft.com'),
        ),
      ],
    );
  }
}

// ============================================================================
// VISTA PROFESOR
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
    final res = await http.get(
      Uri.parse('$apiBaseUrl/api/tareas?correo=$correo'),
      headers: await _authHeaders(),
    );
    if (mounted) {
      setState(() {
        if (res.statusCode == 200) _tareas = jsonDecode(res.body);
        _cargando = false;
      });
    }
  }

  Future<void> _calificar(Map<String, dynamic> tarea) async {
    final calCtrl =
        TextEditingController(text: tarea['calificacion']?.toString() ?? '');
    final retroCtrl =
        TextEditingController(text: tarea['retroalimentacion'] ?? '');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Calificar: ${tarea['titulo']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Alumno: ${tarea['alumno_correo']}'),
            TextField(
                controller: calCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Calificación (0-10)')),
            TextField(
                controller: retroCtrl,
                decoration:
                    const InputDecoration(labelText: 'Retroalimentación')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              await http.post(
                Uri.parse('$apiBaseUrl/api/tareas/${tarea['id']}/calificar'),
                headers: await _authHeaders(esJson: true),
                body: jsonEncode({
                  'calificacion': double.tryParse(calCtrl.text) ?? 0,
                  'retroalimentacion': retroCtrl.text.trim(),
                }),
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
            onPressed: () => cerrarSesionGlobal(context),
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _tareas.length,
              itemBuilder: (_, i) {
                final t = _tareas[i];
                return Card(
                  child: ListTile(
                    title: Text(t['titulo']),
                    subtitle:
                        Text('${t['alumno_correo']} • Estado: ${t['estado']}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (t['archivo_entrega'] != null)
                          IconButton(
                            icon: const Icon(Icons.picture_as_pdf,
                                color: Colors.red),
                            onPressed: () => abrirEnlaceExterno(
                                '$apiBaseUrl/uploads/${t['archivo_entrega']}'),
                          ),
                        IconButton(
                            icon: const Icon(Icons.grade, color: Colors.amber),
                            onPressed: () => _calificar(t)),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ============================================================================
// VISTA ADMIN (CREAR CON ENTRA ID + EDITAR / DESHABILITAR CUENTAS + CAE)
// ============================================================================
class AdminHomeScreen extends StatefulWidget {
  final Map<String, dynamic> usuario;
  const AdminHomeScreen({super.key, required this.usuario});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  List<dynamic> _usuarios = [];
  List<dynamic> _cae = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    final correo = Uri.encodeComponent(widget.usuario['correo']);
    final headers = await _authHeaders();
    final res = await Future.wait([
      http.get(Uri.parse('$apiBaseUrl/api/usuarios'), headers: headers),
      http.get(Uri.parse('$apiBaseUrl/api/cae?correo=$correo'),
          headers: headers),
    ]);
    if (mounted) {
      setState(() {
        if (res[0].statusCode == 200) _usuarios = jsonDecode(res[0].body);
        if (res[1].statusCode == 200) _cae = jsonDecode(res[1].body);
        _cargando = false;
      });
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

  Future<void> _nuevoUsuario() async {
    final nombreCtrl = TextEditingController();
    final correoCtrl = TextEditingController();
    final carreraCtrl =
        TextEditingController(text: 'Ing. en Sistemas Computacionales');
    String rol = 'alumno';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Nuevo Usuario'),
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
                    decoration:
                        const InputDecoration(labelText: 'Correo (@ursrvr.uk)')),
                TextField(
                    controller: carreraCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Carrera / Área')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: rol,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: const [
                    DropdownMenuItem(value: 'alumno', child: Text('Alumno')),
                    DropdownMenuItem(
                        value: 'profesor', child: Text('Profesor')),
                    DropdownMenuItem(
                        value: 'admin', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setDlg(() => rol = v ?? 'alumno'),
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
                final res = await http.post(
                  Uri.parse('$apiBaseUrl/api/usuarios'),
                  headers: await _authHeaders(esJson: true),
                  body: jsonEncode({
                    'nombre': nombreCtrl.text.trim(),
                    'correo': correoCtrl.text.trim(),
                    'rol': rol,
                    'carrera': carreraCtrl.text.trim(),
                  }),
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
                _cargarTodo();
              },
              child: const Text('Crear'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editarUsuario(Map<String, dynamic> u) async {
    final nombreCtrl = TextEditingController(text: u['nombre'] ?? '');
    final carreraCtrl = TextEditingController(text: u['carrera'] ?? '');
    final semestreCtrl = TextEditingController(text: u['semestre'] ?? '');
    String rol = u['rol'] ?? 'alumno';
    bool activo = (u['activo'] ?? 1) == 1;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Editar Usuario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(u['correo'],
                    style: TextStyle(
                        color: Colors.grey[700], fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                    controller: nombreCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Nombre completo')),
                TextField(
                    controller: carreraCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Carrera / Área')),
                TextField(
                    controller: semestreCtrl,
                    decoration: const InputDecoration(labelText: 'Semestre')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: rol,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: const [
                    DropdownMenuItem(value: 'alumno', child: Text('Alumno')),
                    DropdownMenuItem(
                        value: 'profesor', child: Text('Profesor')),
                    DropdownMenuItem(
                        value: 'admin', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setDlg(() => rol = v ?? rol),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(activo ? 'Cuenta activa' : 'Cuenta deshabilitada'),
                  subtitle: Text(
                    activo
                        ? 'Puede iniciar sesión en la app y Entra ID'
                        : 'Bloqueada en la app y Microsoft 365',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: activo,
                  onChanged: (v) => setDlg(() => activo = v),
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
                final res = await http.put(
                  Uri.parse('$apiBaseUrl/api/usuarios/${u['id']}'),
                  headers: await _authHeaders(esJson: true),
                  body: jsonEncode({
                    'nombre': nombreCtrl.text.trim(),
                    'rol': rol,
                    'carrera': carreraCtrl.text.trim(),
                    'semestre': semestreCtrl.text.trim(),
                    'activo': activo,
                  }),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted && res.statusCode == 200) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(activo
                            ? 'Usuario actualizado'
                            : 'Cuenta deshabilitada')),
                  );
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
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('Usuarios Registrados',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ..._usuarios.map((u) {
                  final bool activo = (u['activo'] ?? 1) == 1;
                  return Card(
                    color: activo ? null : Colors.grey[200],
                    child: ListTile(
                      leading: Icon(
                        activo ? Icons.person : Icons.person_off,
                        color: activo ? const Color(0xFFB71C1C) : Colors.grey,
                      ),
                      title: Text(
                        u['nombre'],
                        style: TextStyle(
                          decoration: activo ? null : TextDecoration.lineThrough,
                          color: activo ? null : Colors.grey[700],
                        ),
                      ),
                      subtitle: Text(
                          '${u['correo']} • ${u['rol']}${activo ? '' : ' • DESHABILITADA'}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.edit),
                        tooltip: 'Editar / Deshabilitar',
                        onPressed: () => _editarUsuario(u),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 20),
                const Text('Solicitudes CAE',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ..._cae.map((c) => Card(
                      child: ListTile(
                        title: Text('${c['asunto']} (${c['alumno_correo']})'),
                        subtitle: Text(c['descripcion']),
                        trailing: DropdownButton<String>(
                          value: c['estado'],
                          items: const [
                            DropdownMenuItem(
                                value: 'En revisión',
                                child: Text('En revisión')),
                            DropdownMenuItem(
                                value: 'Atendida', child: Text('Atendida')),
                          ],
                          onChanged: (v) async {
                            await http.post(
                              Uri.parse('$apiBaseUrl/api/cae/${c['id']}/estado'),
                              headers: await _authHeaders(esJson: true),
                              body: jsonEncode({'estado': v}),
                            );
                            _cargarTodo();
                          },
                        ),
                      ),
                    )),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nuevoUsuario,
        icon: const Icon(Icons.person_add),
        label: const Text('Nuevo Usuario'),
      ),
    );
  }
}