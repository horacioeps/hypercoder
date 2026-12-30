# Manual de Hypercoder

## Para empezar {#start}

Hypercoder reúne en una ventana tus sesiones de Claude Code, Codex y Cursor CLI, proyecto a proyecto. Ves cuáles trabajan y cuáles te esperan, y pasas de una a otra sin perder ninguna.

No hace falta leerlo en orden. Usa el índice de la izquierda o el buscador que tiene encima. **A−** y **A+**, arriba, cambian el tamaño de esta letra; también ⌘+ y ⌘− mientras el manual está abierto. Esc lo cierra y te devuelve a la sesión.

### Tu primera sesión {#first-session}

Añade un proyecto, empieza en él una sesión y escribe lo que quieres. No necesitas más para empezar.

1. Pulsa ⌘O y elige la carpeta de un proyecto. Mira [Añadir un proyecto](#add-project).
2. Pulsa ⌘N. Se abre una sesión de Claude en esa carpeta, en este Mac.
3. Escribe lo que quieres y pulsa Intro.
4. Abre otra sesión con ⌘N, u otro proyecto con ⌘O. La primera sigue trabajando.
5. Cuando una sesión termina o te necesita, recibes una notificación y su punto se pone naranja.

Claude Code, Codex o Cursor CLI tienen que estar instalados y con la sesión iniciada. La pantalla de sesión nueva te lo dice: mira [Qué hay instalado](#installed).

### Las partes de la ventana {#window}

La ventana tiene una barra superior, un panel izquierdo con proyectos y sesiones, la sesión en el centro y un panel derecho con información.

| Parte | Qué tiene |
|---|---|
| Barra superior | Workflows y Agentic Swarms, vista de trabajo, estilo, atajos, este manual, tamaño del texto y los botones que esconden los paneles |
| Panel izquierdo | Tus proyectos y, debajo, las sesiones del seleccionado |
| Centro | La sesión en la que estás, con su propia barra encima |
| Panel derecho | Las sesiones abiertas de todos los proyectos y, después, los datos de la seleccionada |

Puedes esconder los dos paneles y cambiar su ancho: mira [Mostrar y esconder los paneles](#panels).

### Inicio {#home}

El primer botón de la barra superior. Te devuelve a la sesión en la que estabas desde cualquier otra pantalla, como Consumo, Resumen del día o este manual. Su atajo es ⇧⌘H.

### Palabras que se usan aquí {#words}

Unas pocas palabras salen en todos los apartados. Estas son las que conviene conocer.

| Palabra | Qué quiere decir |
|---|---|
| Agente | El programa con el que hablas: Claude Code, Codex o Cursor CLI |
| Sesión | Una conversación con un agente |
| Proyecto | Una carpeta tuya; sus sesiones trabajan dentro de ella |
| Contexto | Todo lo que el agente recuerda de una conversación |
| Tokens | Los trozos de texto con los que se mide el gasto de un agente |
| Fork | Una sesión nueva que sale de un punto de otra |

## Proyectos {#projects}

Un proyecto es una carpeta con sus sesiones. La lista muestra los que tienes abiertos: haz clic en uno para ir a él. Su punto está naranja si allí te espera una sesión, y verde si hay una trabajando.

El último proyecto que abriste o en el que trabajaste sale el primero. Junto a cada nombre ves cuántas de sus sesiones te esperan y la memoria que ocupan. Con el ratón encima, en su lugar salen una carpeta y una cruz: abren su carpeta en el Finder y cierran el proyecto.

- ⌘W va al proyecto siguiente y ⇧⌘W al anterior.
- De ⌘1 a ⌘9 vas directo a uno, según su posición.
- Arrastra la línea de debajo de la lista para darle más o menos sitio. Con doble clic queda el justo.

Cerrar un proyecto no borra nada. Se cierran las sesiones que tenga aquí y, si hay alguna, Hypercoder pregunta antes.

### Añadir un proyecto {#add-project}

Abre un buscador para encontrar una carpeta y añadirla a tus proyectos. Su atajo es ⌘O.

Escribe parte del nombre, muévete con ↑ y ↓ y pulsa Intro. La lista sale de los proyectos recientes de Cursor; eso se puede quitar en Ajustes. Si la carpeta no está, usa «Elegir otra carpeta…».

### Un proyecto desde cero {#new-project}

Crea un proyecto que todavía no existe: su carpeta, git, un repositorio en GitHub si lo quieres, y una primera sesión que ya conoce tu idea. Su atajo es ⌥⌘N.

Escribe el nombre y la idea, revisa la carpeta y pulsa «Crear y empezar». La próxima vez propone el mismo sitio, la misma cuenta y el mismo tipo de repositorio.

- **Carpeta:** la primera vez va donde están la mayoría de tus proyectos.
- **Repositorio:** ninguno, privado o público. Usa el programa de GitHub (`gh`) con la cuenta que elijas.
- **Primera sesión:** recibe tu idea, pregunta lo que necesita saber y propone un plan antes de escribir código. Sin idea, se abre vacía.

La idea no se escribe en ningún fichero, porque el repositorio puede ser público. El proyecto empieza con un `README.md` que solo tiene el nombre, y un `.gitignore` que deja fuera los ficheros con claves.

Si algo falla, lo hecho se queda. «Probar otra vez» sigue desde ahí, y «Abrir sin repositorio» se salta GitHub.

### Chat rápido {#quick-chat}

Un chat para las preguntas que no son de ningún proyecto, como las que harías en un navegador. El botón «Chat rápido» de la barra superior, o ⌥⌘C, empieza uno nuevo, y todos quedan juntos en un proyecto propio.

Se abre en la vista de chat, uses la que uses en las demás sesiones. Para preguntar a varios agentes a la vez, activa el [Consenso](#consensus).

El agente recibe una lista de tus proyectos, con el sitio y las últimas sesiones de cada uno, y así puedes preguntar por cualquiera. Claude lee esas carpetas y tus notas de Obsidian sin pedir permiso; para el resto del Mac, lo pide. Los ficheros con claves quedan fuera.

El proyecto es una carpeta llamada Quick Chat, junto a la mayoría de tus proyectos. Las normas para el agente están en su `CLAUDE.md` y su `AGENTS.md`: cámbialas como quieras. No tiene repositorio git.

### Las listas junto al buscador {#project-lists}

Estas listas te ayudan a volver a un proyecto: los que más abres, los que has abierto hace poco y los que llevas más de 30 días sin abrir. Haz clic en cualquiera para abrirlo.

- **Los más abiertos** cuenta las veces que has ido a cada uno en Hypercoder.
- **Abiertos hace poco** tiene en cuenta Hypercoder, Cursor, Claude y Codex.
- **Sin abrir en los últimos 30 días** dice cuándo se creó cada carpeta y cuándo se abrió por última vez. La papelera mueve la carpeta a la Papelera del Mac sin preguntar; «Deshacer» la devuelve a su sitio. Un proyecto con sesiones abiertas no se mueve.

Cada proyecto dice también cuántas tareas abiertas tiene, de [su nota](#project-note) y de [Faena](#faena), para que veas cuáles están vivos.

Lo que escribes en el buscador filtra también estas listas.

### La carpeta de un proyecto {#project-finder}

Abre la carpeta del proyecto en el Finder, para ver o arrastrar sus ficheros. Su atajo es ⌥⌘O.

Si la quieres en una pestaña y no en otra ventana, eso depende del Finder: «Abrir carpetas en pestañas», en sus ajustes.

### La nota de Obsidian de un proyecto {#project-note}

Cada proyecto puede tener una nota en tu bóveda de Obsidian, con sus tareas. Está encima de las sesiones, en «Proyecto»: un clic la abre en Obsidian, y junto a su nombre ves cuántas tareas hay abiertas.

- Hypercoder propone la nota cuyo nombre se parece más al del proyecto. Di que sí, elige otra o créala.
- Un proyecto sin nota, o con menos de 2 tareas abiertas en ella, sale marcado en rojo también en la lista.
- Clic derecho en la nota para abrir las notas que enlaza, cambiarla o desvincularla.

La bóveda es la que tienes abierta en Obsidian. Si está en Documentos, en el Escritorio o en iCloud, escribe su carpeta en Ajustes → Obsidian. Ahí se quitan también las marcas rojas. Sin Obsidian no aparece nada de esto.

### Nombre y tipo de un proyecto {#project-options}

Haz clic derecho en un proyecto para cambiar el nombre que ves, decir si es personal o de trabajo, abrir su carpeta o cerrarlo.

El nombre que le pones vale solo en Hypercoder: la carpeta no cambia. El tipo lo usa la [vista de trabajo](#work-view).

### Vista de trabajo {#work-view}

Oculta tus proyectos personales, con sus sesiones y sus notificaciones, y deja solo los de trabajo. Sirve para compartir la pantalla. Púlsalo otra vez para que vuelvan; su atajo es ⌃⌘H.

Las sesiones ocultas siguen trabajando. Di antes qué proyectos son de trabajo: clic derecho en un proyecto → «Tipo de proyecto». Los que no tienen tipo también se ocultan.

### Proyectos en la barra superior {#project-tabs}

Si prefieres pestañas, elige Ajustes → Aspecto → Proyectos → «En la barra superior». El panel izquierdo queda entonces solo para las sesiones.

Cuando los nombres no caben, se acortan los más largos, menos el seleccionado. Las pestañas salen también mientras el panel izquierdo está escondido.

## Sesiones {#sessions}

Son las conversaciones del proyecto seleccionado, la más reciente arriba. Un clic abre una y la retoma donde estaba. Con las flechas del teclado solo la lees; Intro la abre.

Cada fila tiene un punto con su estado, su nombre y cuánto hace que se usó. Si no es una sesión de Claude en este Mac, unas etiquetas pequeñas dicen de qué agente es y dónde corre.

- ⌃Tab y ⌃⇧Tab van a la sesión siguiente y a la anterior.
- Las pospuestas y las archivadas están al final, en grupos que se despliegan.
- Para todo lo demás, clic derecho: mira [Qué puedes hacer con una sesión](#session-actions).

### Qué significan los colores {#states}

El punto te dice cómo está una sesión sin abrirla: verde, trabajando; naranja, te espera; gris, en reposo; y una luna, dormida.

| Marca | Estado |
|---|---|
| Verde | El agente está trabajando |
| Naranja | Ha terminado y aún no lo has mirado, o te pregunta algo |
| Gris | En reposo: ni trabaja ni te pide nada |
| Luna | [Dormida](#sleep): no ocupa memoria y se retoma cuando vuelves a ella |
| Campana | Estaba pospuesta y vuelve hoy |
| Reloj | Pospuesta hasta otro momento |

### Empezar una sesión {#new-session}

Empieza una sesión en el proyecto seleccionado. El botón dice en qué proyecto y, si no es Claude en este Mac, con qué agente y dónde. Su atajo es ⌘N.

La flecha de al lado muestra cada agente en cada sitio, como «Codex · labserver». Lo que eliges ahí se recuerda para ese proyecto, y ⌘N lo repite.

### La pantalla de sesión nueva {#new-screen}

Aquí eliges el agente y el sitio donde va a correr: este Mac, uno de tus servidores o la nube. Después pulsa el botón azul. Hypercoder recuerda la elección para este proyecto.

Esta pantalla sale cuando no hay ninguna sesión seleccionada. Codex no se puede empezar en la nube desde aquí.

### Qué hay instalado {#installed}

Esta tabla muestra, para cada máquina, qué agentes hay instalados, su versión y si has iniciado sesión. Haz clic en una casilla para elegir ese agente allí. La flecha redonda lo comprueba otra vez.

Una flecha naranja junto a una versión quiere decir que tienes otra más nueva en otra máquina. Hypercoder no instala ni actualiza los agentes: hazlo en una terminal, como diga cada uno.

### Qué puedes hacer con una sesión {#session-actions}

Haz clic derecho en una sesión para renombrarla, cerrarla, dormirla, posponerla, continuarla en otra máquina, archivarla o eliminarla.

- **Renombrar** vale para las sesiones de Claude. El nombre nuevo sale también en `claude -r` y en Cursor.
- **Archivar** la saca de la lista. Solo archivas tú, y si escribes en una archivada vuelve a la lista.
- **Eliminar** mueve la conversación a la Papelera, después de preguntar. Se puede recuperar mientras no la vacíes.
- **Cerrar sesión** termina su proceso. La conversación no se pierde.

Las sesiones de Cursor CLI de este Mac no se pueden eliminar desde aquí.

### Sesiones por revisar {#to-review}

Una etiqueta morada marca las sesiones que empiezan y trabajan solas desde una tarea que enviaste desde Faena. Te recuerda que mires lo que han hecho, y se queda hasta que digas que ya lo has visto.

- Cuando hayas mirado una, pulsa «Revisada» encima de la sesión.
- Clic derecho en cualquier otra sesión para ponerle tú la etiqueta, o para quitarla.

### Sesiones abiertas en otro sitio {#outside}

Una etiqueta naranja quiere decir que la sesión corre fuera de Hypercoder: en Cursor, en otra terminal o en la app de Claude. Aquí la puedes leer, pero es más seguro no abrirla dos veces.

Dos copias de la misma conversación pueden pisarse y perder mensajes. Ciérrala antes allí; si aun así la abres aquí, Hypercoder te avisa.

## La barra de la sesión {#session-bar}

Esta barra dice qué proyecto y qué sesión estás viendo y, con su punto, cómo está la sesión. A la derecha están los botones que valen solo para esta sesión.

De izquierda a derecha puedes encontrar: el [agente y el sitio](#agent-place), la [carpeta del servidor](#remote-folder), el [tiempo](#time), [Workflow](#workflow-button) y [Chat o Terminal](#chat-terminal). Algunos salen solo cuando tienen sentido: por ejemplo, las sesiones de un servidor no tienen vista de chat.

### Códigos: SH y TF {#codes}

Cada sesión tiene un código corto que es solo suyo, como SH-k7m2pq. Está en la barra de la sesión. Haz clic en él para copiarlo, y úsalo para decir a qué sesión te refieres.

Si la sesión está enlazada con una [tarea de Faena](#faena), a su lado está el código de la tarea, como `TF-ab12cd`. Haz clic en él para ver la tarea en Faena. Sigue ahí cuando la tarea se termina.

- Pulsa ⌘O y escribe un código para ir a esa sesión, aunque su proyecto no esté abierto. Con el código de una tarea salen sus sesiones.
- Haz clic derecho en el código de una sesión para copiar su enlace. Un enlace abre esta ventana en esa sesión. Nunca empieza una sesión ni escribe en ella.
- El código de una sesión sale de su propio identificador, así que es el mismo en todos los ordenadores y también en las sesiones antiguas. Un fork, o `/clear`, es otra sesión con otro código.
- El código de una tarea es el 🆔 del plugin Tasks de Obsidian. Se escribe en la tarea al enlazarla, o con «Darle un código», y no cambia aunque cambies el texto.

### Agente y sitio {#agent-place}

Dice qué agente usa esta sesión y dónde corre. Es solo información: no se puede cambiar con la sesión abierta.

- **Este Mac**: la sesión se para si sales de Hypercoder o apagas el Mac.
- El nombre de un **servidor**: sigue aunque salgas de Hypercoder o cierres el Mac.
- **Nube**: sigue aunque apagues el Mac.

Para llevar una sesión a otro sitio, clic derecho en ella → «Continuar en…». Mira [Continuar en otro sitio](#continue-on).

### Tiempo de hoy {#time}

Cuenta los minutos que has tenido hoy esta sesión delante. Haz clic para posponerla hasta otro momento o para ponerle un tiempo máximo para hoy.

Con un máximo, el botón muestra los dos números, como «12 / 30 min». Al llegar, el botón se pone rojo e Hypercoder te avisa. No se para nada. La cuenta empieza de cero cada día.

### Posponer una sesión {#snooze}

Quita de la vista una sesión hasta el momento que elijas. Hasta entonces sale de las listas y no envía notificaciones; ese día vuelve la primera, con una campana.

El panel tiene tres columnas: las opciones que más usas, los momentos habituales y un calendario. Muévete con ↑ y ↓, acepta con Intro y cancela con Esc.

Cuando vuelve, una franja sobre la sesión muestra lo último que pediste y lo último que hizo. Puedes elegir:

- **Volver a normal**: vuelve a ser una sesión más.
- **Que me lo resuma y me pregunte**: la sesión te recuerda dónde estabas y te pregunta qué hacer, sin hacer nada más.
- **Posponer otra vez…**
- **Archivar**

A la derecha de su nombre, en los dos paneles, hay un reloj mientras está pospuesta y una campana cuando vuelve. Haz clic en cualquiera de los dos y la sesión vuelve a normal al momento.

Escribir en una sesión pospuesta también la devuelve a normal: pasa a «Trabajando», en verde, mientras el agente trabaja.

Posponer una sesión que está trabajando no la detiene.

### El botón Workflow {#workflow-button}

Pasa la última respuesta de esta sesión a otros agentes: para que la revisen, la critiquen o sigan con ella. Eliges el workflow y después puedes traer el resultado a esta sesión.

Abre el panel de [workflows](#workflows) con la respuesta ya puesta. Nada se ejecuta hasta que pulsas «Ejecutar».

### Resumen de la sesión {#summary}

La nota de una sesión: lo que pediste y lo que se hizo, desde una línea hasta la conversación entera. Tú eliges cuánto detalle quieres, y puedes abrir una línea solo donde te interese. Su atajo es ⌥⌘Y.

- **Una línea** dice para qué era la sesión y hasta dónde llegó.
- **Puntos principales** añade sus temas, con el resultado de cada uno, y lo que queda por hacer.
- **Cada petición** añade lo que pediste, de una en una, con su resultado y su fecha.
- **Todo** añade la propia conversación, tal como fue.

Claude escribe la nota cuando pulsas «Escribir el resumen». Lee tus mensajes y el final de cada respuesta, también en las sesiones de Codex y Cursor, y cuenta para los límites de tu plan. Una sesión muy larga necesita varias preguntas. Más tarde, «Ponerlo al día» solo lee lo nuevo.

«Proyecto» enseña juntas las notas de todas las sesiones del proyecto. Elige algunas para escribir las que faltan o para llevarte solo esas. «Llevárselo» copia lo que ves o lo guarda como una nota de Markdown, por ejemplo en Obsidian.

Las sesiones de un servidor o de la nube no tienen resumen, porque su conversación no está en este Mac.

### Resumen del día {#daily}

Lo que se hizo en un día en todos tus proyectos, junto y como texto, para ver el día en perspectiva. Primero el día en conjunto y luego cada proyecto, con sus resultados y lo que queda por hacer. Su atajo es ⇧⌘Y.

Elige un día a la izquierda: los últimos 14 con trabajo, y cualquier otro que tenga resumen. Antes de escribirlo ya ves los proyectos y las sesiones de ese día, con cuántas peticiones tuvo cada una.

Claude escribe el resumen cuando pulsas «Escribir el resumen». Lee lo que pediste ese día y el final de cada respuesta, y cuenta para los límites de tu plan. Si sigues trabajando, «Ponerlo al día» solo lee lo nuevo.

- **Escribir cada día por sí solo:** cuando un día termina, Claude escribe su resumen sin que se lo pidas. Hypercoder tiene que estar abierto. Si faltaba algo, como un servidor sin conexión, vuelve a mirar cada pocas horas. Viene apagado.
- **Llevárselo** copia el texto o lo guarda como una nota de Markdown, por ejemplo en Obsidian.
- **El tiempo** junto a cada proyecto es el de «Tus días»: con Hypercoder delante y tú usando el Mac.

También cuentan las sesiones de tus servidores y las de la nube de Cursor. Hypercoder lee allí sus conversaciones, sin cambiar nada. Si un servidor no contesta, por ejemplo sin la VPN, un aviso lo dice, y el día se puede poner al día más tarde.

La nube de Claude solo se puede leer en su página: de ella ves solo el nombre de la sesión. En la nube de Cursor los mensajes no tienen fecha, así que de un agente con varios mensajes en más de un día sale solo su nombre.

### Chat o terminal {#chat-terminal}

Son dos vistas de la misma sesión. El chat se lee mejor, con tablas y texto con formato. La terminal es el programa real del agente, con todos sus comandos. Cambia cuando quieras con ⌘T: no se interrumpe nada.

Lo que escribes en el chat se teclea en la terminal que hay detrás. Si algo se ve raro en el chat, o un comando pregunta algo que ahí no sale, mira la terminal.

La vista que eliges vale para todas las sesiones. Las de un servidor se ven siempre como terminal.

### Carpeta del servidor {#remote-folder}

Abre en el Finder la carpeta de esta sesión en el servidor donde corre la sesión, para copiar ficheros en los dos sentidos.

Necesita que el disco de ese servidor esté montado en tu Mac, con rclone, sshfs o algo parecido. En Ajustes → Terminal dices en qué carpeta está y, si quieres, el comando que lo monta. Para copiar un solo fichero no necesitas nada de esto: mira [Ficheros en un servidor](#server-files).

## Escribir y leer {#chat}

Escribe en el cuadro de abajo y pulsa Intro para enviar. ⇧Intro empieza una línea nueva y Esc detiene al agente.

Cuando Claude pide permiso u ofrece varias opciones, salen como botones sobre el cuadro. Debajo de cada respuesta ves cuándo terminó. Haz clic derecho en un mensaje tuyo para copiarlo o para hacer un [fork](#fork) desde él.

### La barra bajo el prompt {#prompt-bar}

Debajo del cuadro donde escribes, en el chat y en la terminal, una fila de botones tiene lo que más haces mientras escribes. Junto a cada uno está su atajo.

- [Dictar](#dictate), [Adjuntar](#attach) y tus [frases](#phrases).
- [Modo y Modelo](#agent-mode) del agente, y Compactar, que resume la conversación.
- [Principio](#answer-start), para leer desde arriba una respuesta larga.
- Parar, solo mientras el agente trabaja.

Con poco sitio se quitan primero los nombres y luego los atajos; el ratón sobre un botón dice los dos. Puedes ocultar la barra en Ajustes → Prompt: los atajos y el menú Prompt siguen valiendo.

### Dictar {#dictate}

Escribe lo que dices. Púlsalo, o ⌃⌘V, y habla; púlsalo otra vez para terminar. No se envía nada hasta que lo lees y pulsas Intro, salvo con el dictado propio de Claude.

- En una sesión de Claude, en la vista de terminal, usa el dictado de Claude si lo tienes activado con un toque de la barra espaciadora. Ese envía solo tu mensaje al acabar, si tiene tres palabras o más.
- En lo demás usa el dictado del Mac, que tiene que estar activado en Ajustes del Sistema → Teclado → Dictado.

### Tus frases {#phrases}

Textos que envías a menudo, a un clic: preguntar cómo va, decirle que siga, pedirle un repaso. Las nueve primeras tienen también un atajo, de ⌥⌘1 a ⌥⌘9.

Escribe las tuyas en Ajustes → Prompt, una por línea. Una frase se envía al momento, salvo que acabe en «…»: entonces solo se escribe, para que la termines.

### Sugerencias {#suggest}

Cuatro maneras de seguir lo que estás escribiendo, o de empezar si no has escrito nada. Pulsa ⌥⌘G, elige una del 1 al 4 y se escribe detrás de tu texto. La envías tú.

Tardan unos 5 segundos. También eliges con ↑, ↓ e Intro, y Esc las cierra. Si sigues escribiendo, se van. Pulsa otra vez ⌥⌘G y salen otras cuatro.

Para pensarlas, Claude Sonnet lee tu texto, el final de la conversación, los últimos commits, las tareas abiertas de la nota del proyecto, y los nombres de tus otros proyectos y sus últimas sesiones. Los proyectos ocultos por la vista de trabajo no entran. Pasa también en las sesiones de Codex y Cursor, y gasta tokens de tu plan de Claude.

**Aprende de ti.** Recuerda lo que elegiste, y apunta en un fichero de texto lo que nota de cómo pides las cosas. Ábrelo con «Lo que ha aprendido» para leerlo, corregirlo o borrarlo. El fichero se queda en este Mac; sus líneas van en cada petición.

### Consenso {#consensus}

Mientras está activo, cada mensaje que envías va primero a varios agentes, cada uno por su cuenta. Después el agente de la sesión compara sus respuestas y te dice en qué coinciden y en qué difieren. Su atajo es ⌥⌘E.

- Vale en cualquier sesión de este Mac, en el chat y en la terminal, y cada sesión tiene su propio interruptor.
- Una tarjeta muestra quién ha contestado. «Comparar ya» no espera a los demás, y «Enviar sin comparar» envía solo tu mensaje.
- En el chat, los nombres bajo tu mensaje abren lo que dijo cada agente.
- Haz clic derecho en el botón para elegir quién contesta.

Los agentes que contestan pueden leer ficheros y buscar en la web, pero no cambiar nada. También reciben tus últimos mensajes, así que puedes preguntar por lo ya dicho. Cada mensaje cuesta una respuesta de cada agente y otra más para comparar: quítalo en las preguntas sencillas.

### Modo y modelo del agente {#agent-mode}

Modo pasa a la siguiente manera de trabajar del agente: preguntar antes de cada cambio, aceptar los cambios, solo planear. Modelo abre la lista de modelos para elegir.

Modo es lo mismo que ⇧Tab y sale en la vista de terminal, donde el agente dice en qué modo está. Los que hay dependen del agente.

### Imágenes y ficheros {#attach}

Adjunta ficheros a tu mensaje. Las imágenes se ven sobre el texto, y el agente las ve también; de cualquier otro fichero se envía su ruta.

Hay tres maneras: el botón «Adjuntar» (⇧⌘A), arrastrarlos al cuadro o pegar una imagen con ⌘V. La cruz de una imagen la quita. En la vista de terminal, ⌘V y ⌃V también pegan imágenes.

### Principio de la respuesta {#answer-start}

Cuando una respuesta es larga, ⌘↑ va a donde empieza, en el chat y en la terminal, para leerla desde arriba. Púlsalo otra vez para ir a la respuesta anterior.

⌘↓ vuelve al final. El botón Principio de la barra bajo el prompt hace lo mismo que ⌘↑. Si tienes algo escrito en el cuadro del chat, las dos teclas se mueven por tu texto, como en cualquier otra aplicación.

En las sesiones de un servidor, cuya conversación no está en este Mac, va a tu último mensaje.

### Enlaces {#links}

Las direcciones web y las rutas de ficheros que existen se abren con un clic, en el chat y en la terminal.

Vale con rutas completas, con espacios, cortadas en varias líneas o relativas al proyecto, como `Sources/App.swift:12`. Los programas y los scripts nunca se ejecutan: se muestran en el Finder. En una sesión de un servidor, un clic en una ruta baja ese fichero.

### Solo el resultado {#only-results}

Hace que las sesiones de Claude muestren tu último mensaje y la respuesta, sin los pasos intermedios. Está en Ajustes → Aspecto y en el menú Vista.

Las sesiones paradas cambian al momento; las ocupadas, la próxima vez que se abran. Dentro de una sesión, `/focus` vuelve a enseñar los pasos.

## Dónde corren las sesiones {#places}

Una sesión puede correr en este Mac, en un servidor tuyo o en la nube del agente. Lo eliges al empezarla.

| | Este Mac | Tu servidor | Nube |
|---|---|---|---|
| Sigue si sales de Hypercoder | No | Sí | Sí |
| Sigue con el Mac apagado | No | Sí | Sí |
| Trabaja con tus ficheros | Sí | Su propia copia de la carpeta | Su copia de GitHub |
| Vista de chat | Sí | No, terminal | En su página web |
| Agentes | Los tres | Los tres, y [modelos locales](#local-models) | Claude y Cursor |

### Servidores {#servers}

Añade otra máquina donde pueden correr las sesiones. Tienes que poder entrar en ella por SSH sin contraseña. Con clic derecho en su nombre la quitas de la lista.

Escríbela como detrás de `ssh`: `usuario@máquina`, o su nombre en `~/.ssh/config`. Tiene que ser Linux y tener `tmux` y los agentes instalados y con la sesión iniciada.

Cada sesión tiene allí su carpeta, `~/Hypercoder-remote-mac/<proyecto>/<sesión>`. Si el proyecto ya tenía una en `~/hypercoder`, sus sesiones nuevas trabajan en esa. Si tu servidor necesita una VPN, actívala antes.

Una sesión nueva empieza preparada, y su terminal muestra cómo va:

- **El proyecto** se clona desde su repositorio, en la rama en la que estás. Los cambios sin commit o sin subir de este Mac no están allí; la sección [Acceso a este Mac](#mac-access) dice cuántos. El servidor tiene que poder descargar el repositorio.
- **Claude** recibe además tus reglas (`~/.claude/CLAUDE.md` y los ficheros que nombra), tus skills y lo que recuerda del proyecto. Solo viaja lo que ha cambiado.
- Lo que Claude aprende allí vuelve a este Mac cada pocos minutos. Una nota cambiada en los dos sitios se guarda dos veces.
- Lo que se editó en el servidor no se sustituye, y los ficheros que parecen tener claves no se llevan.

Cada parte se puede apagar en Ajustes → Terminal.

Claude, Codex y Cursor pueden preguntar, la primera vez, si confías en la carpeta de la sesión. Con «Confiar en la carpeta de cada sesión de allí, sin preguntar», en Ajustes → Terminal, Hypercoder anota esa carpeta como de confianza, y ninguna otra. Viene apagado, porque lo que hay en la carpeta, como un repositorio clonado, puede entonces ejecutar código en cuanto se abre la sesión. En Codex es lo mismo que elegir que pueda trabajar en esa carpeta sin pedir aprobación.

### Modelos locales {#local-models}

Una sesión donde el modelo corre en tu propio servidor. No intervienen Claude Code, Codex ni Cursor, y no necesita ninguna cuenta. En la pantalla de sesión nueva elige «Local», el servidor y el modelo; también están en el menú de sesiones nuevas.

El servidor necesita Python 3 y un programa con modelos: Ollama, o cualquiera con la API de OpenAI, como llama.cpp, vLLM o LM Studio. Hypercoder los busca en sus puertos habituales, solo en el propio servidor. Los modelos de la nube de Ollama no salen, porque corren fuera.

- Puede leer y buscar ficheros, cambiarlos y ejecutar órdenes. Pregunta antes de cambiar o ejecutar nada, y antes de leer un fichero que parezca tener claves. Con «a» permites lo mismo durante el resto de la sesión.
- Para mirar los ficheros de este Mac usa el mismo permiso que los demás: [Acceso a este Mac](#mac-access).
- Los modelos que no saben usar herramientas solo conversan. Salen aparte en la lista.

Cada modelo de la lista dice cuándo lo publicaron sus autores, primero los más recientes; uno rehecho por otros lleva la fecha del original. Después van su tamaño y cómo funciona en ese servidor:

| Marca | Qué significa |
|---|---|
| ✓ usa 1 de 4 GPU | Cabe en una tarjeta gráfica. Con más no iría más rápido |
| ✓ usa 4 de 4 GPU | Es demasiado grande para una y se reparte entre todas |
| ⚠︎ y el procesador | No cabe en las tarjetas y una parte corre en el procesador: lento |
| ✗ no cabe allí | El servidor no tiene memoria suficiente |

Se mide cada vez que el modelo se usa allí él solo, con el contexto que tenga entonces. Antes se calcula por su tamaño y lleva el signo ≈.

- Esc lo para. Lo que escribas mientras trabaja se envía después.

| Escribe | Para |
|---|---|
| `/model` | Elegir otro modelo |
| `/context 32768` | Cambiar el tamaño del contexto; al principio, 65536. Uno mayor ocupa más memoria de la tarjeta gráfica |
| `/compact` | Resumir la conversación para liberar contexto. También ocurre solo |
| `/think` | Que piense o no antes de responder |
| `/auto` | Que deje de preguntar antes de ejecutar o escribir en ese servidor, en esta sesión y en las nuevas. Otra vez, y vuelve a preguntar. Lo que puede hacer en este Mac es lo que diga «Acceso a este Mac» |
| `/clear`, `/help`, `/exit` | Empezar de cero, ver la lista, cerrar |

El modelo deja la tarjeta gráfica tras diez minutos sin uso. La conversación se guarda en el servidor y se abre otra vez donde estaba. No sale de allí: estas sesiones no están en Daily Summary ni tienen Suggest, que preguntan a Claude. Las órdenes que ejecuta pueden usar internet, como cualquier otra.

### Si se pierde la conexión {#reconnection}

La sesión sigue allí si se corta la conexión, el Mac se duerme o sales de Hypercoder. Hypercoder lo intenta otra vez cada pocos segundos, y al momento cuando el Mac despierta o vuelve la red. Una franja sobre el terminal dice cómo está:

| Franja | Qué significa | Qué puedes hacer |
|---|---|---|
| Naranja, conexión perdida | Desde cuándo y, si se sabe, por qué. La etiqueta de la sesión también se pone naranja | «Probar ahora» o «Dejar de intentarlo» |
| Verde, conectado otra vez | Ha seguido sin problemas, y si está trabajando o te espera | Nada: se quita en un minuto |
| Naranja, la sesión se había parado | El servidor se reinició o su programa terminó. La conversación está abierta otra vez | «Pedirle que siga», «Empezar de cero» o «OK» |

También recibes una notificación tras dos minutos sin conexión, y cuando una sesión se había parado.

### Ficheros en un servidor {#server-files}

En una sesión de un servidor puedes pegar o arrastrar imágenes y ficheros: Hypercoder los copia allí y escribe su ruta. Para traer un fichero, haz clic en su ruta en la terminal y se baja a Descargas.

Con los ficheros grandes pregunta antes. Para mover muchos, usa el [botón de carpeta](#remote-folder).

### Acceso a este Mac {#mac-access}

Permite que una sesión de un servidor use los ficheros de este Mac sin copiarlos allí antes. Está en el botón del portátil que hay sobre la sesión y en el panel derecho; empieza apagado y se elige en cada sesión:

| | Qué puede hacer la sesión en este Mac |
|---|---|
| Apagado | Nada |
| Lectura | Ver tu carpeta de usuario, sin claves, cuentas ni datos de tus apps |
| Igual que en local | Todo lo que puede una sesión de aquí: leerlo todo, escribir, borrar y ejecutar órdenes |

La tabla la compara con una sesión de este Mac. Debajo salen los **avisos**: lo que la sesión pidió y no se le dio. «Permitir» le da solo ese fichero; la flecha de al lado, toda su carpeta. El número de avisos sale también sobre la sesión y en las listas.

El último sale además sobre la conversación. Si es una orden, «Permitir una vez» le deja ejecutar esa, tal cual y una sola vez; una orden muy larga o de varias líneas no se puede permitir así. Lo que permites ahí queda escrito en el cuadro de la sesión: pulsa Intro para enviarlo. «Seguir en este Mac» trae la conversación a una sesión de aquí, que no necesita el permiso.

«Igual que en local» pregunta antes, y termina cuando lo apagas, cierras la sesión o sales de Hypercoder. Mientras dura, también podría usarlo cualquier programa que corra con tu usuario en ese servidor, o quien lo administre.

- El agente usa una orden llamada `mac`, que Hypercoder pone en el servidor. Allí hace falta Python 3. Las sesiones que ya estaban abiertas no la conocen: «Avisar a la sesión» lo escribe en su cuadro.
- El Mac tiene que estar despierto y con Hypercoder abierto. Si no, la sesión sigue, pero sin tus ficheros.
- Cuando se sustituye un fichero, la versión anterior queda en `~/Library/Application Support/Hypercoder/Replaced`.
- Cada petición queda apuntada en `~/Library/Logs/Hypercoder-mac-access.log`.
- Lo que bloquea el propio macOS, como Correo o Mensajes, sigue bloqueado. Lo que la sesión lee se queda en su conversación, en el servidor.

### La nube {#cloud}

Las sesiones en la nube corren en las máquinas de Claude o de Cursor, aunque apagues el Mac. Se leen en su página web. A las de Claude también les puedes escribir desde aquí, y traerlas a este Mac.

Trabajan con la copia de GitHub de tu proyecto. Con Claude, sube tus cambios antes de empezar; Cursor envía los que no has subido a una rama temporal. No tienen tus ajustes personales y gastan de tu plan.

«Traer a este Mac» abre aquí una copia de la conversación y de su rama. El proyecto no puede tener cambios sin commit.

### iPhone y iPad {#phone}

La app Hypercoder para iPhone y iPad enseña las sesiones de este Mac y te deja seguir con ellas. Las sesiones siguen corriendo aquí: el Mac tiene que estar encendido, despierto y con Hypercoder abierto.

Para añadir un aparato, abre Ajustes (⌘,) → iPhone y iPad → «Añadir un iPhone o iPad…» y escanea el código con la app. El código vale una vez, durante 10 minutos. Quien lo tenga puede usar tus sesiones, así que no lo compartas.

- **Qué puedes hacer:** leer las conversaciones, escribir, enviar fotos, contestar a lo que pregunta el agente, pararlo, ver su terminal y empezar sesiones, aquí o en un servidor. Al escribir en una sesión cerrada o dormida, se abre.
- **Qué no cambia:** nada de lo que hagas allí cambia lo que hay en la pantalla de este Mac. Los proyectos personales ocultos tampoco salen allí.
- **Las sesiones de un servidor** se ven como terminal. En las de la nube, y en las que están abiertas en otro programa, no se puede escribir desde allí.
- **En casa** funciona en la misma red que el Mac.
- **Fuera de casa** pasa por un servidor tuyo. Escríbelo en Ajustes como lo harías tras `ssh` y pulsa Intro, añade allí a `~/.ssh/authorized_keys` la línea que te da «Copiar la línea para el servidor» y abre el puerto 8443 en su cortafuegos. El servidor necesita Python 3. Su clave solo permite esto, y el servidor no puede leer lo que pasa. Después conéctate una vez en casa, para que el aparato aprenda la dirección. En lugar de un servidor puedes usar Tailscale en los dos.
- **Mantener este Mac despierto mientras esté enchufado**, en Ajustes, evita que se duerma solo. Con la tapa cerrada y sin monitor conectado se duerme de todos modos.
- **Seguridad:** lo que viaja va cifrado desde el aparato hasta este Mac, con una clave para cada aparato. Si pierdes uno, quítalo en Ajustes y ya no podrá conectarse.

No da avisos: abre la app para ver quién te espera. La app está en inglés.

### Continuar con otro agente {#continue-with}

Sigue una conversación en un agente distinto, por ejemplo de Claude a Codex cuando Claude está cerca de su límite. Clic derecho en la sesión → «Continuar con…».

- Se abre una sesión nueva en la misma carpeta. Su primer mensaje lleva lo último que pediste, la última respuesta y dónde está la conversación entera.
- Te dice qué está hecho y qué falta, y luego te espera.
- La primera sesión se queda como estaba. No dejes que las dos cambien los mismos ficheros a la vez.

Vale de cualquier agente a cualquier otro, con sesiones de este Mac. El mensaje cuenta para los límites del agente nuevo, y su empresa recibe lo que dice el mensaje.

### Continuar en otro sitio {#continue-on}

Lleva una sesión de este Mac a un servidor o a la nube, para que siga cuando cierres el Mac, o trae una del servidor a este Mac. Clic derecho en la sesión → «Continuar en…». No puede estar trabajando.

- Claude puede ir a tu servidor y volver, o ir a su nube.
- Codex puede ir a tu servidor y volver.
- Cursor puede ir a tu servidor y volver, o ir a su nube. Las sesiones anteriores a diciembre de 2026, no.

Se copia la conversación entera. La que se deja se cierra, pero no se borra.

Los ficheros del proyecto van por su repositorio: en el servidor se clona y aquí haces un `git pull`. Antes de seguir, un aviso dice qué está sin commit o sin subir, porque se quedaría atrás.

## Varios agentes juntos {#several-agents}

Hay trabajos que salen mejor con más de un agente: uno escribe y otro revisa. Hypercoder tiene cuatro maneras: los objetivos, donde solo dices lo que quieres; los workflows, donde tú decides los pasos; los swarms, donde los decide un coordinador; y los ayudantes, que son proyectos con nombre.

Todos corren en este Mac y gastan de los límites de tus planes. Los agentes solo leen tus ficheros, salvo que les dejes cambiarlos.

### Objetivos {#goals}

Escribes lo que quieres conseguir. Un agente mira el proyecto y propone tres maneras de hacerlo: una corta, una media y una larga. Tú eliges, y un agente la hace en una sesión nueva del proyecto. Su atajo es ⌥⌘L.

Cada opción dice lo que tendrás al final, lo que queda fuera, cuánto tarda más o menos y cuántas ejecuciones puede usar como mucho. Una viene recomendada, con el motivo. Nada empieza hasta que pulsas «Empezar esta».

- Puedes seguir con otra cosa: un aviso te dice cuándo están las opciones, y otro cuándo ha terminado el objetivo.
- **Quién lo hace** elige el agente y el sitio: Claude, Codex o Cursor, en este Mac o en uno de tus servidores.
- Solo lee y busca en la web, salvo que le dejes cambiar los ficheros del proyecto.
- Su sesión está en «Trabajando» en el panel derecho mientras trabaja, y después en «Te esperan». Se queda en la lista de su proyecto, con una etiqueta verde azulada **Objetivos** junto al nombre; las de Noche llevan una etiqueta violeta **Noche**.
- «Tus objetivos», debajo del cuadro, enseña los últimos, con un botón para abrir la sesión de cada uno.
- «Seguir con él», una vez terminado, estima otras tres maneras a partir de ese resultado.
- Debajo del objetivo ves lo que espera en **Noche**. La estimación lee las tareas de ese proyecto, para no proponer dos veces el mismo trabajo.

La estimación es una ejecución más del agente que elijas. El tiempo y los tokens salen de lo que tardaron tus últimos pasos; con menos de cinco, el tiempo es una cifra aproximada y los tokens no salen. Si cierras Hypercoder con un objetivo en marcha, sigue en la misma sesión cuando lo abres otra vez, dentro de doce horas.

### Noche {#night}

Una cola de tareas largas que los agentes hacen una detrás de otra mientras duermes, o cuando tú digas. Apruebas cada una antes de que entre, con su tiempo y su consumo ya estimados. Su atajo es ⌥⌘B.

Hay dos formas de llenar la cola. En **Objetivos**, pulsa «Dejarlo para la noche» en la opción que te guste. O pulsa «Buscar tareas largas en mis proyectos»: un agente lee las listas de pendientes de tus proyectos (ficheros como TODO o ROADMAP, y el histórico) y propone las largas; tú añades las que quieras.

Cada tarea es una sesión nueva de su propio proyecto. Mientras trabaja, está en «Trabajando» en el panel derecho, con una etiqueta violeta **Noche** junto a su nombre: haz clic en ella para verla. La etiqueta se queda ahí después. Cuando acaba pasa a «Te esperan», y puedes seguir con ella como con cualquier otra sesión.

- **Las hace** dice qué agente hace las tareas y dónde: Claude, Codex o Cursor, en este Mac o en uno de tus servidores. Cada tarea de la cola tiene su propio menú, para cambiarlo solo en ella antes de que empiece.
- **Cada noche** hace que empiece sola a la hora que elijas. «Empezar ahora» la pone en marcha en cualquier momento, y «Hacer solo esta» hace una sola tarea.
- Cuando acaba la noche, o un plan pasa del límite que permites, no empieza otra tarea. A la que está en marcha se le pide que acabe con lo que tenga. Cursor no dice cuánto de su plan se ha gastado, así que no tiene ese freno.
- Solo una tarea marcada «Cambia ficheros» puede cambiarlos; las demás solo leen y buscan en la web. Ninguna puede usar tu correo ni otros conectores en este Mac. Si una se para a preguntarte algo, empieza la siguiente y su sesión te espera.
- En un servidor, una tarea trabaja sobre la última versión subida al repositorio, y sigue allí aunque el Mac se duerma.
- Una tarea que cambia ficheros espera mientras una de tus sesiones trabaja en el mismo proyecto. Los cambios se quedan sin commit, para que los revises.
- El Mac no se duerme mientras trabaja. Tiene que estar abierto, y enchufado para empezar sola.
- Si Hypercoder se cierra a medias, la tarea vuelve a la cola y sigue en su misma sesión cuando lo abres otra vez.

Por la mañana, una notificación y un punto naranja en el botón te avisan de que hay resultados. Cada uno dice qué se ha hecho, qué queda y qué tienes que decidir.

### Plan {#plan}

Las tareas abiertas de un proyecto en el orden en que se pueden hacer: lo que puedes empezar ya y lo que espera a otra cosa. Sale si usas Faena, y las dos enseñan el mismo plan. Su atajo es ⌥⌘K.

Arriba eliges la nota con las tareas; al principio es la nota del propio proyecto. **Árbol** cuelga cada tarea de la última a la que espera. **Calendario** las dibuja una detrás de otra en una línea de días.

- «Proponer el orden» pregunta a un agente qué tareas esperan a otras y cuánto dura cada una. Tú quitas lo que no te convenza, y no se escribe nada hasta que pulsas «Escribirlo en las notas».
- Las fechas solo se escriben si lo pides, y nunca encima de una que hubieras puesto.
- Con el botón «…» de una tarea dices a mano a qué espera, o empiezas una sesión con ella. «Sesión con todo el plan» da todos los pasos a Claude.
- Cuando una tarea se termina, las que la esperaban quedan libres.

El orden se escribe en las notas, con los signos del plugin Tasks de Obsidian: 🆔 da nombre a una tarea y ⛔ dice a cuál espera. Por eso Hypercoder, Faena y Obsidian siempre coinciden. El servidor de Faena tiene que ser de la versión 0.34 o posterior.

### Workflows {#workflows}

Pasa un prompt por varios agentes, en cadena o a la vez, según un dibujo de cajas y flechas. Úsalo cuando sabes qué pasos quieres. Su atajo es ⌥⌘W.

Estos vienen hechos:

- **Revisión en cadena**: uno contesta y los demás lo revisan por turno.
- **Consenso de tres**: tres contestan por separado y uno escribe la mejor respuesta única.
- **Revisar una respuesta**: dos critican un texto y uno lo corrige.
- **Planear, hacer y revisar**: uno planea, otro lo hace y otro lo revisa.

Para hacer el tuyo: «Nuevo workflow» y haz clic en una caja para cambiar su agente, su modelo o su instrucción. Arrastra desde el punto de su derecha hasta otra caja para pasarle la respuesta. Escribe el prompt y pulsa «Ejecutar» o ⌘Intro.

Los resultados anteriores se guardan en «Resultados».

### Revisar las últimas sesiones {#review-sessions}

Hace que otro agente compruebe a la vez el último trabajo de varias sesiones y diga sus fallos: lo que hizo Codex lo lee Claude, y lo que hizo Claude, Codex. Su atajo es ⌥⌘R.

- La lista tiene las sesiones de este Mac que han contestado en las últimas 24 horas, de todos los proyectos. Las que te esperan, o están [por revisar](#to-review), salen elegidas.
- El revisor lee lo que pediste, la última respuesta y los ficheros del proyecto. No cambia nada.
- Cada sesión dice cuántos fallos se han encontrado. Haz clic ahí para leerlos.
- «Llevar a la sesión» la abre con la revisión escrita, para que la envíes.

Van dos revisiones a la vez y las demás esperan. Cada una cuenta para los límites del plan de su agente. Los resultados están también en los workflows, en «Resultados».

### Agentic Swarms {#swarms}

Escribes un objetivo y un coordinador lo reparte entre varios agentes. Recoge lo que entregan y decide si hace falta otra ronda. Úsalo cuando no sabes qué pasos hacen falta. Su atajo es ⌥⌘S.

Tú pones cuántos agentes trabajan a la vez y cuántas rondas hay como mucho. Eso es también lo máximo que puede gastar. En «Ejemplos» hay objetivos para empezar.

### Ayudantes {#helpers}

Un ayudante es uno de tus proyectos con nombre. Desde cualquier otro proyecto le dices al agente «dile a Alma que reduzca estas fotos», y el agente se lo pide a Alma, que lo hace en su propio proyecto y devuelve el resultado. El atajo es ⌥⌘A.

Para hacer uno, pulsa «Ayudante nuevo», o haz clic derecho en un proyecto y elige «Convertirlo en ayudante…». Ponle un nombre corto y di qué sabe hacer; con «Escríbelo tú», un agente mira el proyecto y lo escribe. Elige también qué agente hace el trabajo.

- Hypercoder escribe una skill con su nombre para Claude, Codex y Cursor, así que todos lo conocen. El agente también puede pedírselo por su cuenta cuando el trabajo necesita justo eso.
- «Puede ejecutar cosas y cambiar ficheros de su proyecto» le deja hacer cosas, no solo contestar. No toca otros proyectos, y hace una cosa cada vez.
- «Últimas peticiones» enseña quién pidió cada una, qué se le pidió y qué contestó. También puedes pedírselo tú con «Pedirle algo…».

Cada petición empieza de cero y cuenta para los límites de tus planes. Funciona también con Hypercoder cerrado, pero solo en este Mac: las sesiones de un servidor no lo tienen.

## Hilos y forks {#forks}

Una conversación se puede ramificar: vuelves a un mensaje tuyo y empiezas otra sesión desde ahí. La original no cambia.

Sirve para probar otro camino sin perder lo que tienes, o para preguntar algo aparte sin llenar el contexto.

### Hilos {#threads}

Dibuja las sesiones de Claude del proyecto como líneas, con un punto por cada mensaje tuyo. Ves qué sesiones salen de otras y desde qué punto. Su atajo es ⌥⌘T.

Haz clic en un punto para leer ese mensaje. Desde ahí, «Nueva sesión hija desde aquí» empieza otra que recuerda todo hasta la respuesta a ese mensaje. «Solo las que tienen hijas» oculta las sesiones que nunca se ramificaron.

### Fork {#fork}

Empieza otra sesión que recuerda todo lo que sabe esta. La original no cambia. Vale para sesiones de Claude que ya tienen mensajes. Su atajo es ⌥⌘F.

Este botón lo hace desde el final. Para empezar desde un punto anterior, usa los [hilos](#threads), o haz clic derecho en un mensaje tuyo del chat → «Hacer fork desde aquí».

## El panel derecho {#right-panel}

Muestra las sesiones abiertas de todos los proyectos y, debajo, los datos de la seleccionada. Haz clic en el título de una sección para plegarla.

Se esconde con ⌥⌘I. Su ancho se cambia arrastrando el borde.

### Sesiones abiertas {#open-sessions}

Las sesiones abiertas de todos tus proyectos, agrupadas según cómo están. Haz clic en una para ir a ella, esté donde esté. ⌥⌘↓ y ⌥⌘↑ las recorren una a una.

| Grupo | Qué hay en él |
|---|---|
| Se quedaron a medias | Trabajaban cuando se cerró Hypercoder o se apagó el Mac |
| Trabajando | El agente está ocupado |
| Vuelven hoy | Las habías pospuesto y ha llegado su día |
| Te esperan | Han terminado o necesitan una respuesta |
| En reposo | Abiertas, sin nada que hacer |
| Dormidas | Cerradas para liberar memoria; se retoman cuando vuelves |
| Pospuestas | Hasta el momento que elegiste |
| Cerradas hace poco | Las que se cerraron en las últimas 24 horas |

Haz clic en el título de un grupo para plegarlo. Con clic derecho en una sesión la archivas, la pospones o la eliminas.

### Se quedaron a medias {#cut}

Después de un corte de luz, un cuelgue o un reinicio, las sesiones que estaban trabajando siguen solas. Las demás esperan en este grupo hasta que escribes en ellas.

- Las que siguieron llevan una flecha redonda junto al nombre hasta que escribes en ellas. Un clic en la flecha también la quita.
- Solo siguen las sesiones que estaban abiertas en Hypercoder, si se pararon hace menos de 24 horas. Una que se corta otra vez en 10 minutos te espera.
- Si una sesión pregunta algo al abrirse, espera antes tu respuesta.

En Ajustes → Después de un reinicio puedes quitarlo o cambiar lo que se les dice.

Cada sesión se queda ahí hasta que escribes en ella o la quitas con su cruz. Quitarla del aviso no toca la sesión.

### Plegar las secciones {#fold}

Pliega o despliega a la vez todas las secciones del panel derecho. Su atajo es ⌥⌘P. Para plegar solo una, haz clic en su título.

### Tema de la terminal {#theme}

Elige los colores de las terminales: claro, oscuro o el mismo que el Mac. Hay versiones para daltonismo y otras que usan los colores de la terminal.

Con «Automático», las sesiones abiertas de Claude y Cursor cambian con el Mac al momento. Codex no puede cambiar abierto, así que Hypercoder lo reabre cuando está parado. Para las sesiones de un servidor sale un botón, «Aplicar a la sesión abierta»; no se pierde nada.

### Tareas de Faena {#faena}

Enlaza esta sesión, de cualquier agente y en cualquier máquina, con una tarea de Faena, un gestor de tareas en un servidor tuyo. Si no lo usas, deja vacía su dirección en Ajustes y no sale.

Escribe para buscar una tarea, o escribe su [código](#codes), y haz clic en ella. Una vez enlazadas, posponer la sesión hasta otro día pospone la tarea, y al revés.

Con ⇧⌘N, o «Desde una tarea…», vas en el otro sentido: eliges una tarea y se abre en su proyecto una sesión de Claude con el texto escrito y sin enviar.

### Contexto de la sesión {#context}

Lo llena que está la memoria de esta conversación. Cuando se acerca al final, el agente olvida detalles y gasta más. Desde el 70 % la barra se pone naranja: es buen momento para escribir /compact.

`/compact` resume la conversación y sigue con el resumen. Otra manera es empezar una sesión nueva para el tema siguiente. Cursor CLI no da este dato.

### Tokens {#tokens}

Lo que ha gastado esta sesión y lo que han gastado hoy todas las del mismo agente. Te ayuda a ver qué conversaciones salen caras.

Cuenta lo que el agente lee además de lo que escribe. En una conversación larga el agente la vuelve a leer entera en cada paso, y por eso las sesiones largas gastan mucho más. Cursor CLI no da este dato.

### Consumo {#usage}

Los tokens de Claude, Codex y Cursor en un solo sitio: cuántos ha gastado cada uno hoy, en los últimos 7 días o en los últimos 14, por día, modelo, proyecto y sesión. Su atajo es ⌥⌘U.

Arriba eliges los días y el agente. El gráfico tiene una barra por día, con un color para cada agente. Haz clic en una sesión para ir a ella.

- **Total** es todo lo que ha procesado el modelo. **Releídos** es la parte que ya estaba en la conversación, casi siempre la mayor y la más barata. **Nuevos** es lo que leyó por primera vez, y **escritos** lo que contestó.
- Los límites de los planes de Claude y Codex están juntos aquí, sea cual sea la sesión abierta.
- El trabajo sin terminal también cuenta: objetivos, workflows, swarms y ayudantes.

Cursor no dice sus cifras, así que solo se cuentan sus sesiones. Las sesiones de un servidor tampoco están: sus ficheros están en el servidor.

### Límites del plan {#limits}

Cuánto has gastado de tu plan y cuándo se renueva. Claude y Codex tienen un límite de unas horas y otro de la semana. Al llegar al 100 %, el agente se para hasta la hora que se indica.

Los datos de Claude se leen cada 10 minutos. Los de Codex son los que dio en su última respuesta. Cursor CLI no los da.

### Git {#git}

El estado del repositorio del proyecto: la rama, los ficheros sin commit y lo que queda por subir o por bajar.

«Sincronizar» baja los cambios del remoto (`git pull --rebase`) y sube los tuyos (`git push`), después de preguntar. Los cambios sin commit no se tocan. El botón solo sale si la rama tiene un remoto.

### Versión {#version}

La versión de Hypercoder que usas y cuándo se compiló. Haz clic para ver las novedades de cada una. El botón «Cambios» de la barra superior abre la misma lista, en el centro de la ventana. A la izquierda, elige una versión o un tema, o busca una palabra. Cambia el tamaño de su letra con los botones A, o con ⌘+ y ⌘−.

## Memoria {#memory}

La memoria que ocupan Hypercoder y las sesiones de tus proyectos abiertos. Haz clic para ver cada proyecto y cada sesión, de mayor a menor.

Cada sesión abierta es un programa aparte, y muchas juntas suman. Si el Mac va lento, cierra las que no necesites o deja que se [duerman](#sleep). Estas cifras se pueden quitar en Ajustes → Aspecto.

### Sesiones dormidas {#sleep}

Una sesión de Claude que no usas en 30 minutos se duerme: su programa se cierra para liberar memoria. Sigue en las listas con una luna y se retoma cuando vuelves a ella.

No pierdes nada. Estas sesiones nunca se duermen solas:

- Las que trabajan o te esperan.
- Las que tienen texto sin enviar.
- Las que tienen en marcha un comando o un temporizador.

El tiempo se elige en Ajustes → Memoria, o «Nunca». Para hacerlo ya, clic derecho en una sesión → «Dormir ahora».

## El aspecto {#looks}

Puedes cambiar el tamaño del texto, el estilo y lo que está a la vista. Todo se recuerda.

El claro y el oscuro siguen al Mac.

### Tamaño del texto del chat y la terminal {#text-size}

Agranda o reduce el texto del chat y de la terminal. Los atajos son ⌘+ y ⌘−; con ⌘0, o con doble clic en el porcentaje, vuelve al tamaño normal.

Los paneles tienen [su propio tamaño](#panel-text), y este manual otro. En Ajustes → Terminal puedes cambiar además el tamaño de letra de la terminal, su interlineado y su ancho máximo.

El chat usa la letra, el tamaño y el interlineado de la terminal. Para leerlo con la letra del [estilo](#style), quita esa opción en Ajustes → Terminal.

### Tamaño del texto de los paneles {#panel-text}

Agranda o reduce el texto de los paneles laterales, sin cambiar el chat. Los atajos son ⌥⌘+ y ⌥⌘−. Con doble clic en el porcentaje vuelve al tamaño normal.

### Mostrar y esconder los paneles {#panels}

Estos dos botones esconden o muestran el panel izquierdo, con tus proyectos y sesiones, y el derecho, con la información. Al esconderlos queda más sitio para la sesión.

Los atajos son ⌃⌘S para el izquierdo y ⌥⌘I para el derecho. Arrastra el borde de un panel para cambiar su ancho.

### Estilo {#style}

Cambia el aspecto de toda la app. Hay dos estilos hechos, Clásico y Apple, y once detalles que puedes activar uno a uno. ⌃⌘E alterna entre los dos.

Son detalles como el tamaño de lectura del chat, una letra serif para las respuestas o el espacio entre cajas. En Ajustes → Estilo se dice qué hace cada uno.

### Atajos en los botones {#hints}

Muestra u oculta el atajo de teclado junto a cada botón. Es una buena manera de aprenderlos. El suyo es ⌃⌘K.

Están todos en Ayuda → Atajos de teclado (⌘/).

## Conviene saber {#good-to-know}

Qué hace Hypercoder cuando se actualiza y cuando te avisa de algo, y dónde guarda sus datos.

### Reiniciar para usar una versión nueva {#restart}

Hay una versión nueva de Hypercoder en este Mac, y empieza a funcionar cuando reinicias. El botón cierra la app y la vuelve a abrir con tus sesiones.

Si alguna sesión perdería algo, porque trabaja o tiene texto sin enviar, Hypercoder pregunta antes. «Reiniciar cuando acaben» las espera a todas; pulsa «Cancelar» en la franja si cambias de idea. Las conversaciones no se pierden nunca. Las tareas programadas dentro de una sesión, sí. Las sesiones que te esperaban siguen después en «Te esperan».

### Notificaciones {#notifications}

Recibes una notificación cuando una sesión termina o te necesita, salvo que sea la que estás viendo. El número del icono del Dock dice cuántas te esperan.

Si no salen, mira Ajustes del Sistema → Notificaciones → Hypercoder. Las sesiones pospuestas y los proyectos ocultos no avisan.

### Ajustes {#settings}

Los ajustes se abren con ⌘, y tienen lo que no cabe en la ventana: idioma, memoria, aspecto, terminal, servidores, Cursor, Faena y ayuda.

El cambio de idioma se aplica al reiniciar. Todo se guarda en `~/Library/Preferences/com.horacio.hypercoder.plist`.

### Tus días {#journal}

Lo que hiciste cada día: en qué proyectos y sesiones trabajaste, cuánto tiempo, cuántas veces cambiaste y los tokens. El detalle de los tokens está en la primera parte del panel. Tiene a la vista los últimos 14 días.

Es la segunda parte de **Consumo**: ábrelo con ⌥⌘J, o con «Tus días» en lo alto de ese panel. Elige un día a la izquierda. La tira de colores muestra el día en orden, cada proyecto con su color.

- **El tiempo** solo cuenta con Hypercoder delante y tú usando el Mac. Empieza en esta versión: los días anteriores solo tienen tokens y sesiones.
- **Los tokens** se leen de los ficheros de Claude y Codex, uses el programa que uses. Cursor CLI no los da.
- **Lo que llama la atención** está escrito sobre las listas: tramos largos, sesiones que gastan casi todos los tokens, otras muy cortas.
- **Sesiones:** haz clic en una para ir a ella.

«Copiar» copia el día como texto. «Preguntar a Claude…» abre una sesión con los últimos 7 días y pregunta qué cambiar. Esa sesión gasta tokens de tu plan.

### Ayuda en los botones {#help}

Deja el ratón quieto 4 segundos sobre un botón y una tarjeta explica lo que es. Haz clic en la tarjeta para abrir este manual por ese apartado. El botón «Manual» de la barra superior también lo abre.

La tarjeta se va cuando sacas el ratón del botón, haces clic o pulsas una tecla. En Ajustes → Ayuda puedes cambiar el tiempo o quitarla.

### Dónde se guardan las cosas {#data}

Tus conversaciones se quedan donde las guarda cada agente. Hypercoder lee esos ficheros y no hace una copia propia.

| Qué | Dónde |
|---|---|
| Conversaciones de Claude | `~/.claude/projects` |
| Conversaciones de Codex | `~/.codex/sessions` |
| Conversaciones de Cursor CLI | `~/.cursor/chats` |
| Tu tiempo en cada proyecto y sesión, por días | `~/Library/Application Support/Hypercoder/days` |
| Lo que las sugerencias han aprendido de ti | `~/Library/Application Support/Hypercoder/suggest` |
| Registro de los proyectos y sesiones que abres | `~/Library/Logs/Hypercoder/activity.log` |

El registro se queda en este Mac y no contiene conversaciones.

### Si algo va mal {#problems}

Los problemas más habituales y qué hacer.

| Qué pasa | Qué hacer |
|---|---|
| «No encuentro claude» | Instálalo e inicia sesión en una terminal. Si está en un sitio poco común, escribe su ruta en Ajustes → Terminal |
| Una sesión de un servidor no conecta | Comprueba la conexión y si el servidor necesita VPN. Hypercoder lo intenta otra vez cada pocos segundos y [dice por qué](#reconnection) |
| El chat no muestra nada nuevo | Mira la terminal con ⌘T: puede que el agente pregunte algo |
| Falta un proyecto | Puede estar oculto: pulsa el botón de la [vista de trabajo](#work-view) |
| Falta una sesión | Mira en «Pospuestas» y «Archivadas», al final de la lista |
| «Esta sesión está abierta en otro sitio» | Ciérrala antes allí |
