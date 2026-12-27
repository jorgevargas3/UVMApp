import os
import re
import time
import json
import sqlite3
import urllib.request
from datetime import datetime
from flask import Flask, request, jsonify, send_file, send_from_directory
from flask_cors import CORS
from werkzeug.utils import secure_filename
from fpdf import FPDF

BASE_DIR = "/opt/lince_api"
DB_PATH = os.path.join(BASE_DIR, "lince.db")
UPLOAD_FOLDER = os.path.join(BASE_DIR, "uploads")
os.makedirs(UPLOAD_FOLDER, exist_ok=True)

app = Flask(__name__)
CORS(app)

# ==========================================
# SEGURIDAD: VALIDACIÓN DE TOKEN ENTRA ID
# ==========================================
_TOKEN_CACHE = {}  # {token: (correo_lower, timestamp_expiracion)}


def _validar_token_microsoft(token):
    ahora = time.time()
    if token in _TOKEN_CACHE:
        correo_cache, expira = _TOKEN_CACHE[token]
        if ahora < expira:
            return correo_cache
        del _TOKEN_CACHE[token]

    req = urllib.request.Request(
        "https://graph.microsoft.com/v1.0/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            if resp.status == 200:
                data = json.loads(resp.read().decode("utf-8"))
                correo = (data.get("mail") or data.get("userPrincipalName") or "").strip().lower()
                if correo:
                    _TOKEN_CACHE[token] = (correo, ahora + 300)
                    return correo
    except Exception:
        return None
    return None


@app.before_request
def verificar_autenticacion():
    if request.method == "OPTIONS" or not request.path.startswith("/api/"):
        return None

    auth_header = request.headers.get("Authorization", "")
    token = None
    if auth_header.startswith("Bearer "):
        token = auth_header.split(" ", 1)[1].strip()
    elif request.args.get("token"):
        token = request.args.get("token").strip()

    if not token:
        return jsonify({"error": "No autorizado: falta token de Microsoft 365"}), 401

    correo_real = _validar_token_microsoft(token)
    if not correo_real:
        return jsonify({"error": "Token inválido o expirado"}), 401

    correo_solicitado = (request.args.get("correo") or "").strip().lower()
    if correo_solicitado and correo_solicitado != correo_real:
        with get_db() as conn:
            row = conn.execute(
                "SELECT rol FROM usuarios WHERE LOWER(correo) = ?", (correo_real,)
            ).fetchone()
            rol = row["rol"] if row else "alumno"
        if rol not in ("admin", "profesor"):
            return jsonify({"error": "Prohibido: no puedes consultar datos de otro usuario"}), 403


# ==========================================
# BASE DE DATOS Y MIGRACIÓN AUTOMÁTICA
# ==========================================
def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_and_migrate_db():
    with get_db() as conn:
        # 1. Tabla inscripciones (alumno <-> materia)
        conn.execute("""
            CREATE TABLE IF NOT EXISTS inscripciones (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                materia_id INTEGER NOT NULL,
                alumno_id INTEGER NOT NULL,
                UNIQUE(materia_id, alumno_id)
            )
        """)

        # 2. Tabla tickets CAE
        conn.execute("""
            CREATE TABLE IF NOT EXISTS tickets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                alumno_correo TEXT NOT NULL,
                categoria TEXT NOT NULL,
                descripcion TEXT NOT NULL,
                evidencia TEXT,
                estado TEXT DEFAULT 'Abierto',
                fecha_creacion TEXT NOT NULL
            )
        """)

        # 3. Columnas faltantes en materias
        cols_mat = [r["name"] for r in conn.execute("PRAGMA table_info(materias)").fetchall()]
        if "profesor_id" not in cols_mat:
            conn.execute("ALTER TABLE materias ADD COLUMN profesor_id INTEGER")
        if "modalidad" not in cols_mat:
            conn.execute("ALTER TABLE materias ADD COLUMN modalidad TEXT DEFAULT 'En línea'")
        if "horario" not in cols_mat:
            conn.execute("ALTER TABLE materias ADD COLUMN horario TEXT DEFAULT 'Lun y Mié 18:00 - 20:00'")
        if "salon" not in cols_mat:
            conn.execute("ALTER TABLE materias ADD COLUMN salon TEXT DEFAULT 'Virtual'")

        # Sincronizar profesor_id desde profesor_correo si aplica
        if "profesor_correo" in cols_mat:
            conn.execute("""
                UPDATE materias
                SET profesor_id = (
                    SELECT id FROM usuarios
                    WHERE LOWER(usuarios.correo) = LOWER(materias.profesor_correo)
                )
                WHERE profesor_id IS NULL AND profesor_correo IS NOT NULL
            """)

        # 4. Recrear tabla tareas si tiene el CHECK antiguo que bloquea Blackboard/Teams/Examen
        cols_tar = [r["name"] for r in conn.execute("PRAGMA table_info(tareas)").fetchall()]
        if "entregada" not in cols_tar:
            conn.execute("DROP TABLE IF EXISTS tareas")
            conn.execute("""
                CREATE TABLE tareas (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    materia_id INTEGER NOT NULL,
                    alumno_correo TEXT NOT NULL,
                    rubro TEXT NOT NULL DEFAULT 'Blackboard',
                    titulo TEXT NOT NULL,
                    fecha_limite TEXT NOT NULL,
                    entregada INTEGER DEFAULT 0,
                    archivo_pdf TEXT,
                    calificacion TEXT DEFAULT 'Pendiente',
                    retroalimentacion TEXT DEFAULT ''
                )
            """)
        conn.commit()


def _parsear_calificacion(valor):
    if valor is None:
        return None
    texto = str(valor).strip()
    if not texto or texto.lower() == "pendiente":
        return None
    match = re.search(r"(\d+(?:\.\d+)?)", texto)
    return float(match.group(1)) if match else None


def _pesos_materia(tipo):
    if tipo == "practica":
        return 50, 30, 20
    return 50, 20, 30


def _calcular_resumen_materia(tareas, tipo):
    p_bb, p_tm, p_ex = _pesos_materia(tipo)
    rubros = {"Blackboard": [], "Teams": [], "Examen": []}
    for t in tareas:
        val = _parsear_calificacion(t["calificacion"])
        rubro = t["rubro"] if t["rubro"] in rubros else "Blackboard"
        if val is not None:
            rubros[rubro].append(val)

    def prom(lista):
        return round(sum(lista) / len(lista), 2) if lista else 0.0

    prom_bb = prom(rubros["Blackboard"])
    prom_tm = prom(rubros["Teams"])
    prom_ex = prom(rubros["Examen"])

    total = 0.0
    peso_usado = 0
    if rubros["Blackboard"]:
        total += prom_bb * p_bb
        peso_usado += p_bb
    if rubros["Teams"]:
        total += prom_tm * p_tm
        peso_usado += p_tm
    if rubros["Examen"]:
        total += prom_ex * p_ex
        peso_usado += p_ex

    prom_final = round(total / peso_usado, 2) if peso_usado > 0 else 0.0
    return {
        "peso_blackboard": p_bb,
        "peso_teams": p_tm,
        "peso_examen": p_ex,
        "promedio_blackboard": prom_bb,
        "promedio_teams": prom_tm,
        "promedio_examen": prom_ex,
        "promedio_final": prom_final,
    }


# ==========================================
# ENDPOINTS: PERFIL Y USUARIOS
# ==========================================
@app.route("/api/perfil", methods=["GET"])
def api_perfil():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT * FROM usuarios WHERE LOWER(correo) = LOWER(?) AND activo = 1",
            (correo,),
        ).fetchone()
    if not user:
        return jsonify({"error": "Usuario no encontrado o inactivo"}), 404
    return jsonify(dict(user))


@app.route("/api/usuarios", methods=["GET", "POST"])
def api_usuarios():
    if request.method == "GET":
        with get_db() as conn:
            rows = conn.execute("SELECT * FROM usuarios ORDER BY rol, nombre").fetchall()
        return jsonify([dict(r) for r in rows])

    data = request.get_json(force=True)
    matricula = data.get("matricula") or f"UVM{int(time.time()) % 1000000}"
    with get_db() as conn:
        cur = conn.execute(
            """INSERT INTO usuarios (nombre, correo, rol, matricula, carrera, campus, semestre, activo)
               VALUES (?, ?, ?, ?, ?, ?, ?, 1)""",
            (
                data["nombre"],
                data["correo"],
                data.get("rol", "alumno"),
                matricula,
                data.get("carrera", "Ing. en Sistemas Computacionales"),
                data.get("campus", "Campus Texcoco / CDMX"),
                data.get("semestre", "6to Semestre"),
            ),
        )
        conn.commit()
    return jsonify({"id": cur.lastrowid, "correo": data["correo"], "mensaje": "Usuario creado"}), 201


@app.route("/api/usuarios/<int:user_id>", methods=["PUT", "DELETE"])
def api_usuario_detalle(user_id):
    if request.method == "DELETE":
        with get_db() as conn:
            conn.execute("DELETE FROM inscripciones WHERE alumno_id = ?", (user_id,))
            conn.execute("DELETE FROM usuarios WHERE id = ?", (user_id,))
            conn.commit()
        return jsonify({"mensaje": "Usuario eliminado"})

    data = request.get_json(force=True)
    with get_db() as conn:
        actual = conn.execute("SELECT * FROM usuarios WHERE id = ?", (user_id,)).fetchone()
        if not actual:
            return jsonify({"error": "Usuario no encontrado"}), 404
        activo_val = actual["activo"]
        if "activo" in data:
            activo_val = 1 if data["activo"] in (True, 1, "1") else 0
        conn.execute(
            """UPDATE usuarios
               SET nombre = ?, correo = ?, rol = ?, matricula = ?, carrera = ?, semestre = ?, activo = ?
               WHERE id = ?""",
            (
                data.get("nombre", actual["nombre"]),
                data.get("correo", actual["correo"]),
                data.get("rol", actual["rol"]),
                data.get("matricula", actual["matricula"]),
                data.get("carrera", actual["carrera"]),
                data.get("semestre", actual["semestre"]),
                activo_val,
                user_id,
            ),
        )
        conn.commit()
    return jsonify({"mensaje": "Usuario actualizado"})


# ==========================================
# ENDPOINTS: MATERIAS E INSCRIPCIONES
# ==========================================
@app.route("/api/materias", methods=["GET", "POST"])
def api_materias():
    if request.method == "POST":
        data = request.get_json(force=True)
        prof_id = data.get("profesor_id")
        prof_correo = ""
        with get_db() as conn:
            if prof_id:
                p = conn.execute("SELECT correo FROM usuarios WHERE id = ?", (prof_id,)).fetchone()
                if p:
                    prof_correo = p["correo"]
            cur = conn.execute(
                """INSERT INTO materias (nombre, tipo, profesor_correo, profesor_id, plataforma, modalidad, horario, salon, teams_url)
                   VALUES (?, ?, ?, ?, 'Blackboard', ?, ?, ?, ?)""",
                (
                    data["nombre"],
                    data.get("tipo", "practica"),
                    prof_correo,
                    prof_id,
                    data.get("modalidad", "En línea"),
                    data.get("horario", "Lun y Mié 18:00 - 20:00"),
                    data.get("salon", "Virtual"),
                    data.get("teams_url", "https://teams.microsoft.com"),
                ),
            )
            conn.commit()
        return jsonify({"id": cur.lastrowid, "mensaje": "Materia creada"}), 201

    profesor_correo = (request.args.get("profesor_correo") or "").strip()
    with get_db() as conn:
        query = """
            SELECT m.*, u.nombre AS profesor_nombre
            FROM materias m
            LEFT JOIN usuarios u ON u.id = m.profesor_id
        """
        params = []
        if profesor_correo:
            query += " WHERE LOWER(u.correo) = LOWER(?) OR LOWER(m.profesor_correo) = LOWER(?)"
            params.extend([profesor_correo, profesor_correo])

        materias = conn.execute(query, params).fetchall()
        resultado = []
        for m in materias:
            d = dict(m)
            p_bb, p_tm, p_ex = _pesos_materia(d["tipo"])
            d["peso_blackboard"] = p_bb
            d["peso_teams"] = p_tm
            d["peso_examen"] = p_ex
            inscritos = conn.execute(
                "SELECT alumno_id FROM inscripciones WHERE materia_id = ?", (m["id"],)
            ).fetchall()
            d["alumno_ids"] = [r["alumno_id"] for r in inscritos]
            resultado.append(d)
    return jsonify(resultado)


@app.route("/api/materias/<int:materia_id>", methods=["PUT", "DELETE"])
def api_materia_detalle(materia_id):
    if request.method == "DELETE":
        with get_db() as conn:
            conn.execute("DELETE FROM inscripciones WHERE materia_id = ?", (materia_id,))
            conn.execute("DELETE FROM tareas WHERE materia_id = ?", (materia_id,))
            conn.execute("DELETE FROM materias WHERE id = ?", (materia_id,))
            conn.commit()
        return jsonify({"mensaje": "Materia eliminada"})

    data = request.get_json(force=True)
    prof_id = data.get("profesor_id")
    with get_db() as conn:
        prof_correo = ""
        if prof_id:
            p = conn.execute("SELECT correo FROM usuarios WHERE id = ?", (prof_id,)).fetchone()
            if p:
                prof_correo = p["correo"]
        conn.execute(
            """UPDATE materias
               SET nombre = ?, tipo = ?, profesor_id = ?, profesor_correo = ?,
                   modalidad = ?, horario = ?, salon = ?, teams_url = ?
               WHERE id = ?""",
            (
                data["nombre"],
                data.get("tipo", "practica"),
                prof_id,
                prof_correo,
                data.get("modalidad", "En línea"),
                data.get("horario", "Por definir"),
                data.get("salon", "Virtual"),
                data.get("teams_url", "https://teams.microsoft.com"),
                materia_id,
            ),
        )
        conn.commit()
    return jsonify({"mensaje": "Materia actualizada"})


@app.route("/api/materias/<int:materia_id>/inscripciones", methods=["POST"])
def api_inscripciones(materia_id):
    data = request.get_json(force=True)
    alumno_ids = data.get("alumno_ids", [])
    with get_db() as conn:
        conn.execute("DELETE FROM inscripciones WHERE materia_id = ?", (materia_id,))
        for aid in alumno_ids:
            conn.execute(
                "INSERT OR IGNORE INTO inscripciones (materia_id, alumno_id) VALUES (?, ?)",
                (materia_id, aid),
            )
        conn.commit()
    return jsonify({"mensaje": "Inscripciones actualizadas"})


# ==========================================
# ENDPOINTS: BOLETA (JSON + PDF)
# ==========================================
@app.route("/api/alumnos/boleta", methods=["GET"])
def api_alumnos_boleta():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        alumno = conn.execute(
            "SELECT * FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        if not alumno:
            return jsonify([])

        materias = conn.execute(
            """SELECT m.*, u.nombre AS profesor_nombre
               FROM materias m
               JOIN inscripciones i ON i.materia_id = m.id
               LEFT JOIN usuarios u ON u.id = m.profesor_id
               WHERE i.alumno_id = ?""",
            (alumno["id"],),
        ).fetchall()

        resultado = []
        for m in materias:
            tareas = conn.execute(
                """SELECT * FROM tareas
                   WHERE materia_id = ? AND LOWER(alumno_correo) = LOWER(?)
                   ORDER BY id DESC""",
                (m["id"], correo),
            ).fetchall()
            tareas_list = [dict(t) for t in tareas]
            d = dict(m)
            d.update(_calcular_resumen_materia(tareas_list, m["tipo"]))
            d["tareas"] = tareas_list
            resultado.append(d)
    return jsonify(resultado)


@app.route("/api/alumnos/boleta/pdf", methods=["GET"])
@app.route("/api/boleta", methods=["GET"])
def api_boleta_pdf():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT * FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        if not user:
            return jsonify({"error": "Alumno no encontrado"}), 404

        materias = conn.execute(
            """SELECT m.* FROM materias m
               JOIN inscripciones i ON i.materia_id = m.id
               WHERE i.alumno_id = ?""",
            (user["id"],),
        ).fetchall()

        filas = []
        promedios = []
        for m in materias:
            tareas = conn.execute(
                "SELECT * FROM tareas WHERE materia_id = ? AND LOWER(alumno_correo) = LOWER(?)",
                (m["id"], correo),
            ).fetchall()
            resumen = _calcular_resumen_materia([dict(t) for t in tareas], m["tipo"])
            prom = resumen["promedio_final"]
            promedios.append(prom)
            filas.append((m["nombre"], m["tipo"].capitalize(), f"{prom:.2f}"))

    prom_general = round(sum(promedios) / len(promedios), 2) if promedios else 0.0

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.cell(0, 10, "Universidad del Valle de Mexico - Boleta Semestral", ln=True, align="C")
    pdf.ln(5)
    pdf.set_font("Helvetica", "", 11)
    pdf.cell(0, 8, f"Alumno: {user['nombre']}".encode("latin-1", "replace").decode("latin-1"), ln=True)
    pdf.cell(0, 8, f"Matricula: {user['matricula'] or 'N/A'} | Semestre: {user['semestre']}", ln=True)
    pdf.cell(0, 8, f"Carrera: {user['carrera'] or 'N/A'} | Campus: {user['campus']}".encode("latin-1", "replace").decode("latin-1"), ln=True)
    pdf.ln(6)

    pdf.set_font("Helvetica", "B", 11)
    pdf.cell(110, 8, "Materia", border=1)
    pdf.cell(40, 8, "Tipo", border=1, align="C")
    pdf.cell(40, 8, "Promedio", border=1, align="C", ln=True)

    pdf.set_font("Helvetica", "", 11)
    for nombre, tipo, prom_str in filas:
        pdf.cell(110, 8, nombre.encode("latin-1", "replace").decode("latin-1"), border=1)
        pdf.cell(40, 8, tipo, border=1, align="C")
        pdf.cell(40, 8, prom_str, border=1, align="C", ln=True)

    pdf.ln(6)
    pdf.set_font("Helvetica", "B", 12)
    pdf.cell(0, 10, f"Promedio General: {prom_general:.2f}", ln=True, align="R")

    pdf_path = os.path.join(UPLOAD_FOLDER, f"boleta_{user['id']}.pdf")
    pdf.output(pdf_path)
    return send_file(pdf_path, as_attachment=False, download_name=f"boleta_{user['id']}.pdf")


# ==========================================
# ENDPOINTS: TAREAS
# ==========================================
@app.route("/api/tareas", methods=["GET", "POST"])
def api_tareas():
    if request.method == "POST":
        data = request.get_json(force=True)
        materia_id = data["materia_id"]
        with get_db() as conn:
            alumnos = conn.execute(
                """SELECT u.correo FROM usuarios u
                   JOIN inscripciones i ON i.alumno_id = u.id
                   WHERE i.materia_id = ?""",
                (materia_id,),
            ).fetchall()
            if not alumnos:
                return jsonify({"error": "No hay alumnos inscritos en esta materia"}), 400

            for a in alumnos:
                conn.execute(
                    """INSERT INTO tareas (materia_id, alumno_correo, rubro, titulo, fecha_limite)
                       VALUES (?, ?, ?, ?, ?)""",
                    (
                        materia_id,
                        a["correo"],
                        data.get("rubro", "Blackboard"),
                        data["titulo"],
                        data["fecha_limite"],
                    ),
                )
            conn.commit()
        return jsonify({"mensaje": "Tarea asignada a los alumnos inscritos"}), 201

    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT * FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        rol = user["rol"] if user else "alumno"

        query = """
            SELECT t.*, m.nombre AS materia, u.nombre AS alumno_nombre
            FROM tareas t
            JOIN materias m ON m.id = t.materia_id
            LEFT JOIN usuarios u ON LOWER(u.correo) = LOWER(t.alumno_correo)
            WHERE 1=1
        """
        params = []
        if rol == "alumno":
            query += " AND LOWER(t.alumno_correo) = LOWER(?)"
            params.append(correo)
        elif rol == "profesor":
            query += " AND (m.profesor_id = ? OR LOWER(m.profesor_correo) = LOWER(?))"
            params.extend([user["id"], correo])

        query += " ORDER BY t.id DESC"
        rows = conn.execute(query, params).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/tareas/<int:tarea_id>", methods=["PUT", "DELETE"])
def api_tarea_detalle(tarea_id):
    if request.method == "DELETE":
        with get_db() as conn:
            conn.execute("DELETE FROM tareas WHERE id = ?", (tarea_id,))
            conn.commit()
        return jsonify({"mensaje": "Tarea eliminada"})

    data = request.get_json(force=True)
    with get_db() as conn:
        actual = conn.execute("SELECT * FROM tareas WHERE id = ?", (tarea_id,)).fetchone()
        if not actual:
            return jsonify({"error": "Tarea no encontrada"}), 404
        conn.execute(
            """UPDATE tareas
               SET calificacion = ?, retroalimentacion = ?, entregada = ?
               WHERE id = ?""",
            (
                data.get("calificacion", actual["calificacion"]),
                data.get("retroalimentacion", actual["retroalimentacion"]),
                data.get("entregada", actual["entregada"]),
                tarea_id,
            ),
        )
        conn.commit()
    return jsonify({"mensaje": "Tarea actualizada"})


@app.route("/api/tareas/<int:tarea_id>/pdf", methods=["POST"])
def api_subir_pdf_tarea(tarea_id):
    archivo = request.files.get("archivo")
    if not archivo:
        return jsonify({"error": "No se recibió archivo"}), 400

    nombre_seguro = f"tarea_{tarea_id}_{int(time.time())}_{secure_filename(archivo.filename)}"
    archivo.save(os.path.join(UPLOAD_FOLDER, nombre_seguro))

    with get_db() as conn:
        conn.execute(
            "UPDATE tareas SET archivo_pdf = ?, entregada = 1 WHERE id = ?",
            (nombre_seguro, tarea_id),
        )
        conn.commit()
    return jsonify({"mensaje": "PDF subido", "archivo": nombre_seguro})


# ==========================================
# ENDPOINTS: TICKETS CAE
# ==========================================
@app.route("/api/tickets", methods=["GET", "POST"])
def api_tickets():
    if request.method == "POST":
        data = request.get_json(force=True)
        fecha = datetime.now().strftime("%Y-%m-%d %H:%M")
        with get_db() as conn:
            cur = conn.execute(
                """INSERT INTO tickets (alumno_correo, categoria, descripcion, estado, fecha_creacion)
                   VALUES (?, ?, ?, 'Abierto', ?)""",
                (data["correo"], data["categoria"], data["descripcion"], fecha),
            )
            conn.commit()
        return jsonify({"id": cur.lastrowid, "mensaje": "Ticket creado"}), 201

    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        query = """
            SELECT tk.*, COALESCE(u.nombre, tk.alumno_correo) AS alumno_nombre
            FROM tickets tk
            LEFT JOIN usuarios u ON LOWER(u.correo) = LOWER(tk.alumno_correo)
        """
        params = []
        if correo:
            user = conn.execute(
                "SELECT rol FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
            ).fetchone()
            if not user or user["rol"] != "admin":
                query += " WHERE LOWER(tk.alumno_correo) = LOWER(?)"
                params.append(correo)
        query += " ORDER BY tk.id DESC"
        rows = conn.execute(query, params).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/tickets/<int:ticket_id>", methods=["PUT", "DELETE"])
def api_ticket_detalle(ticket_id):
    if request.method == "DELETE":
        with get_db() as conn:
            conn.execute("DELETE FROM tickets WHERE id = ?", (ticket_id,))
            conn.commit()
        return jsonify({"mensaje": "Ticket eliminado"})

    data = request.get_json(force=True)
    with get_db() as conn:
        conn.execute(
            "UPDATE tickets SET estado = ? WHERE id = ?",
            (data.get("estado", "En revisión"), ticket_id),
        )
        conn.commit()
    return jsonify({"mensaje": "Ticket actualizado"})


@app.route("/api/tickets/<int:ticket_id>/evidencia", methods=["POST"])
def api_ticket_evidencia(ticket_id):
    archivo = request.files.get("archivo")
    if not archivo:
        return jsonify({"error": "No se recibió evidencia"}), 400

    nombre_seguro = f"cae_{ticket_id}_{int(time.time())}_{secure_filename(archivo.filename)}"
    archivo.save(os.path.join(UPLOAD_FOLDER, nombre_seguro))

    with get_db() as conn:
        conn.execute(
            "UPDATE tickets SET evidencia = ? WHERE id = ?",
            (nombre_seguro, ticket_id),
        )
        conn.commit()
    return jsonify({"mensaje": "Evidencia guardada", "archivo": nombre_seguro})


# ==========================================
# DESCARGA DE ARCHIVOS SUBIDOS
# ==========================================
@app.route("/api/uploads/<path:filename>", methods=["GET"])
@app.route("/uploads/<path:filename>", methods=["GET"])
def descargar_upload(filename):
    return send_from_directory(UPLOAD_FOLDER, filename)


init_and_migrate_db()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5005)
