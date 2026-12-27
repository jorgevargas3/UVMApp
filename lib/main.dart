import 'package:flutter/material.dart';

import 'screens/login_screen.dart';
import 'services/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await inicializarNotificaciones();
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
