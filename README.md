# 🐾 Conexión Lince UVM

Aplicación móvil y web desarrollada en **Flutter** para centralizar los servicios académicos y administrativos de la comunidad de la **Universidad del Valle de México (UVM)**.

> **📦 Nota importante sobre el archivo ejecutable (APK):**  
> Debido a las restricciones de tamaño de archivo de GitHub, el instalador `app-release.apk` se encuentra **comprimido** dentro de este repositorio (archivo `.7z`).  
> **Para instalarlo en Android:** descarga el archivo comprimido, descomprímelo en tu computadora o celular, transfiere `app-release.apk` a tu dispositivo Android y habilita *"Instalar aplicaciones de orígenes desconocidos"* al abrirlo.
> **Usuarios y Contraseñas**: Se encuentra un `.txt` en el github en el cual están todos los usuarios usados para las pruebas.

---

## 🚀 Funcionalidades principales

### 👨‍🎓 Rol Alumno
* **Inicio centralizado:** saludo personalizado, horario en cuadrícula (presencial y en línea) con acceso directo a sesiones de Microsoft Teams y resumen de materias.
* **Credencial Digital:** visualización de matrícula, carrera, campus y código QR institucional.
* **Blackboard y Teams:** consulta de actividades filtradas por plataforma, entrega de tareas en formato PDF y visualización de calificaciones y retroalimentación.
* **Promedios y Boleta PDF:** cálculo automático ponderado (materias prácticas 50/30/20 y teóricas 50/20/30) y descarga de boleta semestral en PDF.
* **CAE (Centro de Atención al Estudiante):** creación, consulta y cancelación de tickets con carga de evidencias (PDF o imagen).
* **Notificaciones locales (RF-07):** recordatorios automáticos para tareas próximas a vencer (48 horas o menos).
* **Modo sin conexión (RNF-06):** caché cifrado local para consultar perfil, credencial, horario y materias sin internet.

### 👨‍🏫 Rol Profesor
* Consulta de horario docente en cuadrícula con enlace a Microsoft Teams.
* Asignación de tareas por materia (Blackboard, Teams o Examen) a todos los alumnos inscritos.
* Revisión de entregas PDF, registro de calificaciones y retroalimentación.

### 🛠️ Rol Administrador
* Gestión completa (CRUD) de usuarios (alta, edición, deshabilitación y eliminación).
* Gestión de materias (modalidad, horario, salón, docente asignado) e inscripción de alumnos.
* Seguimiento y actualización de estado de solicitudes CAE.

---

## 🔐 Seguridad y Arquitectura

* **Autenticación en la nube:** Microsoft Azure **Entra ID** (OAuth 2.0 / MSAL) con validación de *Access Token* en cada petición del backend mediante Microsoft Graph (`/v1.0/me`).
* **Desbloqueo biométrico / PIN:** protección local con `local_auth` y cierre automático de sesión cifrada tras 3 intentos fallidos.
* **Almacenamiento cifrado:** tokens y caché offline resguardados con `flutter_secure_storage` (Android Keystore).
* **Backend API REST:** Python (Flask) + SQLite (`lince.db`) desplegado sobre HTTPS (`https://uvmapp.ursrvr.uk`).

---

## 📂 Estructura del proyecto (`lib/`)

```text
lib/
├── main.dart                     # Punto de entrada, tema UVM (#B71C1C) y notificaciones
├── services/
│   └── app_config.dart           # Configuración Entra ID, headers HTTP, caché y alertas
├── widgets/
│   └── horario_grid.dart         # Cuadrícula de horario compartida (Alumno / Profesor)
└── screens/
    ├── login_screen.dart         # Inicio de sesión Microsoft 365 y biometría/PIN
    ├── alumno_screen.dart        # Home, Credencial QR, CAE, Boleta y Menú
    ├── profesor_screen.dart      # Horario docente y gestión/calificación de tareas
    ├── admin_screen.dart         # Panel CRUD de usuarios, materias, inscripciones y CAE
    ├── plataforma_screen.dart    # Vista integrada de Blackboard y Microsoft Teams
    └── teams_screen.dart         # Sala de espera / acceso a sesiones de Teams
