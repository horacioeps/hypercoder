# Hypercoder

App nativa de Mac, muy ligera, para manejar las sesiones de Claude Code (CLI) como en Cursor, pero sin editor.

- **Una pestaña arriba por proyecto.** Se añaden con ⌘O o con el botón `+`.
- **A la izquierda, las sesiones del proyecto:**
  - **Activas:** abiertas ahora, aquí, en Cursor, en otra terminal o en `claude agents`.
  - **Archivadas:** todo el resto del historial.
- **A la derecha, la sesión como chat** (igual que el panel de Claude Code en Cursor: markdown, tablas, burbujas, scroll suave). Claude corre por detrás en su terminal real; ⌘T alterna chat ↔ terminal. Las preguntas con opciones (permisos, menús) salen como botones en el chat.
- **Avisos:** punto naranja «te espera» y notificación del Mac cuando una sesión abierta aquí termina o te pide algo.
- **Renombrar sesiones** con clic derecho o el botón *Renombrar…*. El nombre también se ve en `claude -r` y en Cursor.

## Uso

| Quiero… | Hago |
|---|---|
| Añadir un proyecto | ⌘O o `+`: selector con los recientes de Cursor (escribe para filtrar, ↑↓, Intro) |
| Cambiar de proyecto | Clic en la pestaña, ⌘1…⌘9, o ⌘W / ⌘⇧W (siguiente / anterior) |
| Cambiar de sesión | ⌃Tab / ⌃⇧Tab (recorre las activas del proyecto) |
| Sesión nueva | ⌘N o «+ Nueva» |
| Ver de qué iba una sesión | Clic: salen sus últimos mensajes |
| Abrirla | Doble clic, Intro o «Abrir sesión» |
| Renombrar | Clic derecho → Renombrar… |
| Cerrar una sesión abierta aquí | Clic derecho → Cerrar sesión |
| Texto más grande o más pequeño | ⌘+ / ⌘- (⌘0 vuelve al normal), o los botones «A A» arriba a la derecha |
| Quitar un proyecto | Pasar el ratón por la pestaña → ✕, o menú Archivo → Cerrar proyecto |

- **Cerrar la ventana no cierra las sesiones:** siguen trabajando y vuelves con un clic en el icono del Dock.
- **Salir con ⌘Q:** te avisa si hay sesiones abiertas, y cuáles están trabajando.
- **Sesión abierta en otro sitio:** si intentas abrirla también aquí, te avisa antes, porque dos copias a la vez pueden perder mensajes.
- **Ejecuciones de `claude -p`:** las de scripts y automatismos no salen en la lista.

## Memoria y ajustes

- **Arriba a la derecha:** memoria total (Hypercoder + las sesiones de Claude de los proyectos abiertos). En cada pestaña, `Nombre | memoria del proyecto` (sus sesiones, estén aquí, en Cursor o en la terminal, con lo que hayan lanzado).
- **Ajustes (⌘,):** tamaño del texto, vista por defecto (chat o terminal), mostrar memoria, letra e interlineado de la terminal, ruta de `claude`, usar recientes y archivadas de Cursor. Se guardan en `~/Library/Preferences/com.horacio.hypercoder.plist` (para editarlo a mano, cierra antes la app).

## Compilar e instalar

Necesita macOS 14 o posterior y las Command Line Tools (no hace falta Xcode).

```bash
./scripts/build-app.sh            # crea build/Hypercoder.app
./scripts/build-app.sh --install  # y la copia a ~/Applications
```

## Cómo funciona

- **Sesiones:** se leen de `~/.claude/projects/*/<id>.jsonl`. El título sale del nombre que le hayas puesto; si no hay, del título automático de Claude Code y, si tampoco, del primer mensaje.
- **Estado en vivo:** se lee de `~/.claude/sessions/<pid>.json`, que escriben la CLI, Cursor, la app y `claude agents`. Se mira cada segundo.
- **Terminal:** [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). Cada sesión abierta es un `claude --resume <id>` (o `claude --session-id <id>` si es nueva), con el mismo entorno que tu shell de inicio.
- **Renombrar:** añade al `.jsonl` el mismo registro que escribe `/rename` (`{"type":"custom-title",…}`).

## Repos

- **Público** ([horacioeps/hypercoder](https://github.com/horacioeps/hypercoder)): solo el código. Se actualiza con `./scripts/publicar.sh`, que copia `Sources/`, `scripts/build-app.sh`, `scripts/make-icon.swift`, `Package.*` y este README sin esta parte, y firma como Horacio Pérez Sánchez <horacio@horacio-ps.com>.
- **Privado** (`origin`, horacioeps/hypercoder-privado): todo, con `sesiones/` e `HISTORICO.md`.

