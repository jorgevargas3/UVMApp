import os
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
                    _TOKEN_CACHE[token] = (correo, ahora + 300)  # Caché 5 min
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
# UTILIDADES DE BASE DE DATOS Y PROMEDIOS
# ==========================================
def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def calcular_promedio_materia(tareas_materia, tipo_materia):
    # Práctica: examen 50%, práctica 30%, proyecto 20%
    # Teórica: examen 50%, práctica 20%, proyecto 30%
    pesos = (
        {"examen": 0.50, "practica": 0.30, "proyecto": 0.20}
        if tipo_materia == "practica"
        else {"examen": 0.50, "practica": 0.20, "proyecto": 0.30}
    )
    por_rubro = {"examen": [], "practica": [], "proyecto": []}
    for t in tareas_materia:
        if t["calificacion"] is not None and t["rubro"] in por_rubro:
            por_rubro[t["rubro"]].append(float(t["calificacion"]))

    total_ponderado = 0.0
    peso_acumulado = 0.0
    for rubro, lista in por_rubro.items():
        if lista:
            prom_rubro = sum(lista) / len(lista)
            total_ponderado += prom_rubro * pesos[rubro]
            peso_acumulado += pesos[rubro]

    if peso_acumulado == 0:
        return None
    return round(total_ponderado / peso_acumulado, 2)


# ==========================================
# ENDPOINTS DE LA API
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
    with get_db() as conn:
        conn.execute(
            """INSERT INTO usuarios (nombre, correo, rol, matricula, carrera, campus, semestre)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (
                data["nombre"],
                data["correo"],
                data.get("rol", "alumno"),
                data.get("matricula"),
                data.get("carrera"),
                data.get("campus", "Campus Texcoco / CDMX"),
                data.get("semestre", "6to Semestre"),
            ),
        )
        conn.commit()
    return jsonify({"mensaje": "Usuario creado"}), 201


@app.route("/api/materias", methods=["GET"])
def api_materias():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT rol FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        rol = user["rol"] if user else "alumno"

        if rol == "profesor":
            materias = conn.execute(
                "SELECT * FROM materias WHERE LOWER(profesor_correo) = LOWER(?)", (correo,)
            ).fetchall()
        else:
            materias = conn.execute("SELECT * FROM materias").fetchall()

        resultado = []
        for m in materias:
            m_dict = dict(m)
            if rol == "alumno":
                tareas = conn.execute(
                    "SELECT rubro, calificacion FROM tareas WHERE materia_id = ? AND LOWER(alumno_correo) = LOWER(?)",
                    (m["id"], correo),
                ).fetchall()
                m_dict["promedio"] = calcular_promedio_materia(tareas, m["tipo"])
            resultado.append(m_dict)

    return jsonify(resultado)


@app.route("/api/horarios", methods=["GET"])
def api_horarios():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT rol FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        rol = user["rol"] if user else "alumno"

        query = """
            SELECT h.id, h.materia_id, m.nombre AS materia, m.plataforma, m.teams_url,
                   m.profesor_correo, h.dia, h.hora_inicio, h.hora_fin, h.salon
            FROM horarios h
            JOIN materias m ON m.id = h.materia_id
        """
        params = []
        if rol == "profesor":
            query += " WHERE LOWER(m.profesor_correo) = LOWER(?)"
            params.append(correo)
        query += " ORDER BY h.hora_inicio"

        rows = conn.execute(query, params).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/tareas", methods=["GET", "POST"])
def api_tareas():
    if request.method == "POST":
        data = request.get_json(force=True)
        with get_db() as conn:
            conn.execute(
                """INSERT INTO tareas (materia_id, titulo, descripcion, plataforma, rubro, fecha_limite, alumno_correo)
                   VALUES (?, ?, ?, ?, ?, ?, ?)""",
                (
                    data["materia_id"],
                    data["titulo"],
                    data.get("descripcion", ""),
                    data.get("plataforma", "Blackboard"),
                    data.get("rubro", "practica"),
                    data["fecha_limite"],
                    data["alumno_correo"],
                ),
            )
            conn.commit()
        return jsonify({"mensaje": "Tarea creada"}), 201

    correo = (request.args.get("correo") or "").strip()
    plataforma = request.args.get("plataforma")
    with get_db() as conn:
        user = conn.execute(
            "SELECT rol FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        rol = user["rol"] if user else "alumno"

        query = """
            SELECT t.*, m.nombre AS materia, m.tipo AS tipo_materia
            FROM tareas t
            JOIN materias m ON m.id = t.materia_id
            WHERE 1=1
        """
        params = []
        if rol == "alumno":
            query += " AND LOWER(t.alumno_correo) = LOWER(?)"
            params.append(correo)
        elif rol == "profesor":
            query += " AND LOWER(m.profesor_correo) = LOWER(?)"
            params.append(correo)

        if plataforma:
            query += " AND LOWER(t.plataforma) = LOWER(?)"
            params.append(plataforma)

        query += " ORDER BY t.fecha_limite ASC"
        rows = conn.execute(query, params).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/tareas/<int:tarea_id>/entregar", methods=["POST"])
def api_entregar_tarea(tarea_id):
    archivo = request.files.get("archivo")
    if not archivo:
        return jsonify({"error": "No se recibió ningún archivo"}), 400

    nombre_seguro = f"tarea_{tarea_id}_{int(time.time())}_{secure_filename(archivo.filename)}"
    archivo.save(os.path.join(UPLOAD_FOLDER, nombre_seguro))

    with get_db() as conn:
        conn.execute(
            "UPDATE tareas SET archivo_entrega = ?, estado = 'Entregada' WHERE id = ?",
            (nombre_seguro, tarea_id),
        )
        conn.commit()
    return jsonify({"mensaje": "Tarea entregada", "archivo": nombre_seguro})


@app.route("/api/tareas/<int:tarea_id>/calificar", methods=["POST"])
def api_calificar_tarea(tarea_id):
    data = request.get_json(force=True)
    with get_db() as conn:
        conn.execute(
            """UPDATE tareas
               SET calificacion = ?, retroalimentacion = ?, estado = 'Calificada'
               WHERE id = ?""",
            (data.get("calificacion"), data.get("retroalimentacion", ""), tarea_id),
        )
        conn.commit()
    return jsonify({"mensaje": "Tarea calificada"})


@app.route("/api/cae", methods=["GET", "POST"])
def api_cae():
    if request.method == "POST":
        if request.content_type and "multipart/form-data" in request.content_type:
            alumno_correo = request.form.get("alumno_correo", "")
            asunto = request.form.get("asunto", "")
            descripcion = request.form.get("descripcion", "")
            archivo = request.files.get("evidencia")
            nombre_evidencia = None
            if archivo and archivo.filename:
                nombre_evidencia = f"cae_{int(time.time())}_{secure_filename(archivo.filename)}"
                archivo.save(os.path.join(UPLOAD_FOLDER, nombre_evidencia))
        else:
            data = request.get_json(force=True)
            alumno_correo = data.get("alumno_correo", "")
            asunto = data.get("asunto", "")
            descripcion = data.get("descripcion", "")
            nombre_evidencia = None

        fecha = datetime.now().strftime("%Y-%m-%d %H:%M")
        with get_db() as conn:
            conn.execute(
                """INSERT INTO cae_solicitudes (alumno_correo, asunto, descripcion, evidencia, fecha)
                   VALUES (?, ?, ?, ?, ?)""",
                (alumno_correo, asunto, descripcion, nombre_evidencia, fecha),
            )
            conn.commit()
        return jsonify({"mensaje": "Solicitud CAE registrada"}), 201

    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT rol FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        rol = user["rol"] if user else "alumno"

        if rol == "admin":
            rows = conn.execute("SELECT * FROM cae_solicitudes ORDER BY id DESC").fetchall()
        else:
            rows = conn.execute(
                "SELECT * FROM cae_solicitudes WHERE LOWER(alumno_correo) = LOWER(?) ORDER BY id DESC",
                (correo,),
            ).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/cae/<int:cae_id>/estado", methods=["POST"])
def api_cae_estado(cae_id):
    data = request.get_json(force=True)
    with get_db() as conn:
        conn.execute(
            "UPDATE cae_solicitudes SET estado = ? WHERE id = ?",
            (data.get("estado", "En revisión"), cae_id),
        )
        conn.commit()
    return jsonify({"mensaje": "Estado actualizado"})


@app.route("/api/boleta", methods=["GET"])
def api_boleta():
    correo = (request.args.get("correo") or "").strip()
    with get_db() as conn:
        user = conn.execute(
            "SELECT * FROM usuarios WHERE LOWER(correo) = LOWER(?)", (correo,)
        ).fetchone()
        if not user:
            return jsonify({"error": "Alumno no encontrado"}), 404

        materias = conn.execute("SELECT * FROM materias").fetchall()
        filas = []
        promedios = []
        for m in materias:
            tareas = conn.execute(
                "SELECT rubro, calificacion FROM tareas WHERE materia_id = ? AND LOWER(alumno_correo) = LOWER(?)",
                (m["id"], correo),
            ).fetchall()
            prom = calcular_promedio_materia(tareas, m["tipo"])
            if prom is not None:
                promedios.append(prom)
            filas.append((m["nombre"], m["tipo"].capitalize(), f"{prom:.2f}" if prom is not None else "S/C"))

    prom_general = round(sum(promedios) / len(promedios), 2) if promedios else 0.0

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.cell(0, 10, "Universidad del Valle de Mexico - Boleta Semestral", ln=True, align="C")
    pdf.ln(5)
    pdf.set_font("Helvetica", "", 11)
    pdf.cell(0, 8, f"Alumno: {user['nombre']}", ln=True)
    pdf.cell(0, 8, f"Matricula: {user['matricula'] or 'N/A'} | Semestre: {user['semestre']}", ln=True)
    pdf.cell(0, 8, f"Carrera: {user['carrera'] or 'N/A'} | Campus: {user['campus']}", ln=True)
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


@app.route("/uploads/<path:filename>", methods=["GET"])
def descargar_upload(filename):
    return send_from_directory(UPLOAD_FOLDER, filename)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5005)
