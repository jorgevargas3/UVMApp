import 'package:aad_oauth/aad_oauth.dart';
import 'package:aad_oauth/model/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/login_screen.dart';

const String apiBaseUrl = 'https://uvmapp.ursrvr.uk';
const FlutterSecureStorage secureStorage = FlutterSecureStorage();

// IDs DE AZURE PORTAL (ENTRA ID)
const String entraTenantId = 'be3819ba-6dcd-4cca-a2d8-8478e8f10d92';
const String entraClientId = '9cba53cb-b29d-4ff9-9095-49c174430f2c';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final LocalAuthentication localAuth = LocalAuthentication();
final FlutterLocalNotificationsPlugin notificaciones =
    FlutterLocalNotificationsPlugin();

// Configuración dual: Web (Edge) usa localhost:8080; Android APK usa su URI original
final Config entraConfig = Config(
  tenant: entraTenantId,
  clientId: entraClientId,
  scope: 'openid profile email offline_access User.Read',
  redirectUri: kIsWeb
      ? 'http://localhost:8080'
      : 'https://login.live.com/oauth20_desktop.srf',
  navigatorKey: navigatorKey,
);
final AadOAuth entraOAuth = AadOAuth(entraConfig);

Future<Map<String, String>> authHeaders({bool esJson = false}) async {
  final token = await secureStorage.read(key: 'access_token');
  return {
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    if (esJson) 'Content-Type': 'application/json',
  };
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

Future<void> abrirEnlaceConToken(String url) async {
  final token = await secureStorage.read(key: 'access_token') ?? '';
  final separador = url.contains('?') ? '&' : '?';
  final urlFinal = token.isNotEmpty ? '$url${separador}token=$token' : url;
  await abrirEnlaceExterno(urlFinal);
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

Future<void> inicializarNotificaciones() async {
  if (kIsWeb) return;
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidInit);
  await notificaciones.initialize(settings: initSettings);
  await notificaciones
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

DateTime? _parsearFechaLimite(String raw) {
  final texto = raw.trim();
  final iso = DateTime.tryParse(texto);
  if (iso != null) return iso;

  // Soporta formato DD/MM/YYYY
  final partes = texto.split('/');
  if (partes.length == 3) {
    final dia = int.tryParse(partes[0]);
    final mes = int.tryParse(partes[1]);
    final anio = int.tryParse(partes[2]);
    if (dia != null && mes != null && anio != null) {
      return DateTime(anio, mes, dia, 23, 59);
    }
  }
  return null;
}

Future<void> notificarTareasProximas(List<dynamic> tareas) async {
  if (kIsWeb) return;
  final ahora = DateTime.now();
  int idNotif = 100;

  for (final t in tareas) {
    final bool yaEntregada =
        t['entregada'] == 1 || t['estado'] == 'Entregada';
    if (yaEntregada || t['fecha_limite'] == null) continue;

    final fecha = _parsearFechaLimite(t['fecha_limite'].toString());
    if (fecha == null) continue;

    final horasRestantes = fecha.difference(ahora).inHours;
    if (horasRestantes <= 48) {
      const androidDetails = AndroidNotificationDetails(
        'tareas_uvm',
        'Recordatorios de Tareas',
        channelDescription: 'Alertas de tareas próximas a vencer',
        importance: Importance.high,
        priority: Priority.high,
      );
      final materia = t['materia'] ?? t['rubro'] ?? 'UVM';
      await notificaciones.show(
        id: idNotif++,
        title: 'Tarea próxima: ${t['titulo']}',
        body: '$materia • Límite: ${t['fecha_limite']}',
        notificationDetails:
            const NotificationDetails(android: androidDetails),
      );
    }
  }
}
