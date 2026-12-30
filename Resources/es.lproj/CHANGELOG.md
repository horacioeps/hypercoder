# Novedades de Hypercoder

## 0.51.3 · 2026-12-30

- Fuera de casa, el servidor para iPhone y iPad usa ahora el puerto 8443, que muchos cortafuegos ya dejan pasar. Actualiza también la app del aparato. {#phone}

## 0.51.2 · 2026-12-30

- Un modelo local ya no pregunta para mirar en este Mac cuando junta varias órdenes en una o filtra lo que sale. {#local-models}
- Con un modelo local, `/auto` se recuerda: las sesiones nuevas de ese servidor tampoco preguntan, hasta que lo escribas otra vez. También puedes contestarlo cuando pregunta. Lo que puede hacer en este Mac sigue siendo lo que diga «Acceso a este Mac». {#local-models}

## 0.51.1 · 2026-12-30

- Las sesiones que estaban en «Te esperan» siguen ahí después de reiniciar Hypercoder, o cuando se reabren por un cambio de tema. Antes pasaban a «En reposo». {#restart}
- El panel derecho ya no enseña el código debajo de cada nombre. Está en la barra de la sesión y en el menú del clic derecho. {#codes}

## 0.51.0 · 2026-12-30

- Cada sesión tiene un código corto propio, como SH-k7m2pq, en la barra de la sesión y en el panel derecho. Con un clic se copia. Las sesiones antiguas también tienen el suyo. {#codes}
- El código de la tarea de Faena, como TF-ab12cd, está al lado del de su sesión, y con un clic se ve la tarea en Faena. {#codes}
- En «Abrir proyecto» puedes escribir un código para ir a esa sesión, o a las sesiones de esa tarea. {#codes}
- El enlace que guarda la tarea abre ahora la sesión en Hypercoder. Los enlaces antiguos siguen valiendo. {#faena}
- Las sesiones de Codex y Cursor, y las de un servidor, también se pueden enlazar con una tarea. {#faena}
- En una ventana estrecha, los botones de encima de la sesión pasan debajo de su nombre, y así el nombre se lee siempre. {#session-bar}

## 0.50.1 · 2026-12-30

- La lista de modelos locales dice cuándo se publicó cada uno, cuántas tarjetas gráficas del servidor usa y si funciona bien allí. Los más recientes van primero. {#local-models}

## 0.50.0 · 2026-12-30

- Hypercoder para iPhone y iPad: ves las sesiones de este Mac, las lees, escribes, contestas a lo que preguntan, las paras y empiezas otras. Cada aparato se añade en Ajustes escaneando un código. {#phone}
- Lo que viaja va cifrado desde el aparato hasta este Mac. Funciona en tu red y, a través de un servidor tuyo o con Tailscale, fuera de casa. Está apagado hasta que lo enciendas. {#phone}
- Un interruptor mantiene este Mac despierto mientras esté enchufado, para que puedas llegar a él. {#phone}

## 0.48.0 · 2026-12-30

- Sesiones con un modelo local: corre en tu servidor, en Ollama, llama.cpp, vLLM o parecidos, sin Claude Code, Codex ni ninguna cuenta. Lee y cambia ficheros, ejecuta órdenes y puede mirar este Mac con el permiso que le des. {#local-models}
- Al empezar una eliges entre los modelos instalados en ese servidor. La etiqueta sobre la sesión dice cuál es. {#local-models}

## 0.47.1 · 2026-12-30

- Una sesión de Objetivos o de Noche, una vez terminada, vuelve a funcionar como cualquier otra: puede cambiar ficheros, y te pregunta cuando toca. Conservaba los límites que tenía mientras trabajaba sola. {#goals}
- En un servidor, Cursor recibe su tarea nada más empezar. A veces se quedaba escrita en el cuadro, sin enviar. {#goals}
- Claude y Cursor pueden abrir páginas web cuando trabajan solos sin cambiar ficheros. Cursor se paraba a preguntar en cada una, y en Agentic Swarms y Workflows se les negaba. {#goals}

## 0.47.0 · 2026-12-30

- Un objetivo es ahora una sesión nueva de su proyecto. La ves trabajar, se queda en el proyecto y puedes seguir con ella. También eliges qué agente lo hace y dónde. {#goals}
- Las sesiones empezadas desde Objetivos y desde Noche llevan una etiqueta de su propio color junto al nombre, y la conservan. {#goals}
- «Tus objetivos», en Objetivos, enseña los últimos, con un botón para abrir la sesión de cada uno. {#goals}

## 0.46.1 · 2026-12-30

- Las tareas de Noche que acabaron en los dos últimos días, hechas por una versión anterior, se abren ahora como sesiones de sus proyectos, en «Te esperan». {#night}

## 0.46.0 · 2026-12-30

- Cada tarea de Noche es ahora una sesión nueva de su proyecto. La ves en «Trabajando» en el panel derecho, con una luna, y por la mañana puedes seguir con ella. {#night}
- Eliges quién hace las tareas: Claude, Codex o Cursor, en este Mac o en un servidor. Hay una elección para todas, y cada tarea puede tener la suya. «Añadir todas a la cola» mete todo lo encontrado. {#night}

## 0.45.3 · 2026-12-29

- Escribir en una sesión pospuesta la devuelve a normal: pasa a «Trabajando», en verde. Hasta ahora se quedaba en «Pospuestas» aunque estuviera trabajando. {#snooze}
- Una sesión pospuesta tiene un reloj junto a su nombre; haz clic en él y vuelve a normal. «Volver a normal» está también en su menú y en la franja sobre la sesión. {#snooze}

## 0.45.2 · 2026-12-29

- «Confiar en la carpeta de cada sesión de allí, sin preguntar», en Ajustes → Terminal, vale ahora también para Codex, que entonces trabaja en esa carpeta sin pedir aprobación. {#servers}

## 0.45.1 · 2026-12-29

- En Ajustes → Terminal puedes elegir confiar en la carpeta de cada sesión de un servidor: Claude y Cursor ya no preguntan al empezar. Viene apagado. {#servers}

## 0.45.0 · 2026-12-29

- El resumen del día cuenta también las sesiones de tus servidores, las de la nube de Cursor y todas las de Cursor en este Mac, cada mensaje en su día. Si un servidor no contesta, lo dice. {#daily}
- «Inicio» (⇧⌘H), el primer botón de la barra superior, te devuelve a tus sesiones desde cualquier otra pantalla. {#home}
- La campana de una sesión que vuelve hoy está a la derecha de su nombre. Haz clic en ella y la sesión vuelve a ser una más. {#snooze}
- El acceso a este Mac se lee mejor: letra y botones más grandes, con el principal en color. {#mac-access}

## 0.44.0 · 2026-12-29

- «Resumen del día» (⇧⌘Y, o su botón en la barra superior): lo que se hizo cada día en todos tus proyectos, como texto. El día en unas frases, y luego cada proyecto con sus resultados y lo que queda por hacer. {#daily}
- Se escribe cuando lo pides. Si lo prefieres, enciende «Escribir cada día por sí solo» y Claude lo escribe cuando el día termina. {#daily}
- El texto de un día se puede copiar o guardar como una nota de Markdown. {#daily}

## 0.43.3 · 2026-12-29

- Lo que una sesión de tu servidor necesita de este Mac sale sobre la conversación, con el permiso que basta para ello. Antes el aviso solo estaba en el panel derecho y, si era una orden, ofrecía dejarle leer, que no bastaba. {#mac-access}
- «Permitir una vez» deja que la sesión ejecute esa orden y ninguna otra, una sola vez. {#mac-access}
- «Seguir en este Mac», en el mismo aviso, trae la conversación a una sesión de aquí. {#mac-access}

## 0.43.2 · 2026-12-29

- El chat enseña más preguntas de Claude, como los permisos para controlar el ordenador, y si no puede enseñar alguna, lo dice. Antes la sesión parecía atascada. {#chat-terminal}
- Lo que envías mientras el agente trabaja sigue a la vista en el chat, y dice si aún no lo ha leído. Si el agente está preguntando algo, espera a que contestes. {#chat-terminal}
- «Usó 16 herramientas» se abre con un clic: para qué era cada una, qué se le pidió y qué devolvió. {#chat}

## 0.43.1 · 2026-12-29

- «Resumen» se llama ahora «Resumen de la sesión», para que el botón diga lo que es. {#summary}
- El chat, y con él el chat rápido, se lee con la letra, el tamaño y el interlineado de la terminal, y con aire entre los párrafos. Si prefieres la letra de antes, quítalo en Ajustes → Terminal. {#text-size}

## 0.43.0 · 2026-12-29

- Resumen (⌥⌘Y, o el botón sobre la sesión): lo que pediste y lo que se hizo, con cuatro niveles de detalle. Una línea, los puntos principales, cada petición con su resultado o la conversación entera. Haz clic en cualquier línea para bajar un nivel solo ahí. {#summary}
- Los resúmenes de todas las sesiones de un proyecto se pueden leer juntos, copiar o guardar como una sola nota de Markdown. {#summary}
- Claude escribe un resumen cuando se lo pides, y la vez siguiente solo lee lo nuevo. {#summary}

## 0.42.0 · 2026-12-29

- Plan (⌥⌘K): las tareas abiertas de un proyecto en árbol o en calendario, con lo que se puede hacer ya y lo que espera a otra cosa. Es el mismo plan en Faena y en Obsidian. {#plan}
- Un agente puede proponer el orden y cuánto dura cada tarea; tú quitas lo que no te convenza antes de que se escriba. {#plan}
- «Vuelven hoy» va debajo de «Trabajando» en el panel derecho, en un naranja más claro, para no confundirlas con «Te esperan». {#open-sessions}

## 0.41.3 · 2026-12-29

- Un chat rápido nuevo arranca enseguida: Claude ya no pregunta cada vez si confías en su carpeta. {#quick-chat}
- Cuando Claude pregunta algo antes de arrancar, como si confías en una carpeta, el chat enseña la pregunta con sus opciones, y la lista de sesiones abiertas lo dice. {#chat-terminal}

## 0.41.2 · 2026-12-29

- «Tus días» es ahora una parte de «Consumo», en el centro de la ventana, y ya no una tarjeta aparte con la mitad de las mismas cifras. Sus columnas, demasiado estrechas con el estilo Apple, tienen su ancho correcto. {#journal}

## 0.41.1 · 2026-12-29

- «Noche» está ahora al lado de «Objetivos», que muestra lo que espera en su cola y la lee antes de estimar, para no proponer dos veces el mismo trabajo. {#goals}

## 0.41.0 · 2026-12-29

- «Noche» (⌥⌘B, o su botón en la barra superior): una cola de tareas largas, ya estimadas y aprobadas por ti, que se hacen de una en una mientras duermes o cuando digas, con un freno en los límites de tus planes y los resultados esperándote por la mañana. {#night}
- Puede buscar tareas largas en las listas de pendientes de tus proyectos, y recordártelo al anochecer. {#night}
- En Objetivos, cada opción se puede dejar para la noche. {#goals}

## 0.40.0 · 2026-12-29

- Las novedades se abren dentro de la ventana, como el manual, y ya no en una propia. {#version}
- Lo que escribes en el chat mientras una sesión aún arranca ya no se pierde: espera a la vista y se envía en cuanto el agente está listo. Pasaba sobre todo con la primera pregunta de un chat rápido. {#chat-terminal}
- «Consumo» (⌥⌘U, o su botón en la barra superior): los tokens de cada agente por día, modelo, proyecto y sesión, separando lo nuevo de lo releído, y los límites de tus planes juntos. {#usage}

## 0.39.0 · 2026-12-29

- «Ayudantes» (⌥⌘A, o su botón en la barra superior): pon nombre a un proyecto y, desde cualquier otro, dile al agente «dile a ese nombre que lo haga». Los conocen Claude, Codex y Cursor. {#helpers}
- Con poco sitio, los botones de la barra superior muestran solo sus iconos. {#panels}

## 0.38.0 · 2026-12-29

- ⌘↑ va al principio de la respuesta del agente, en el chat y en la terminal; otra vez, a la anterior. ⌘↓ vuelve al final. {#answer-start}
- «Objetivos» (⌥⌘L, o su botón en la barra superior): dices lo que quieres conseguir, eliges una de tres maneras ya estimadas y los agentes lo hacen solos. {#goals}

## 0.37.0 · 2026-12-29

- Después de un reinicio, las sesiones que estaban trabajando siguen solas por donde iban, y llevan una flecha redonda hasta que escribes en ellas. Se puede quitar, o cambiar lo que se les dice, en Ajustes → Después de un reinicio. {#cut}

## 0.36.0 · 2026-12-29

- «Chat rápido» (⌥⌘C, o su botón en la barra superior): chats para preguntas que no son de ningún proyecto, todos juntos, con un agente que sabe dónde están tus proyectos y puede leerlos. {#quick-chat}
- «Consenso» (⌥⌘E), en la barra bajo el prompt: varios agentes contestan cada mensaje por su cuenta, y ves en qué coinciden y en qué difieren. {#consensus}

## 0.35.0 · 2026-12-29

- Las sesiones de un servidor vuelven a conectar al momento cuando el Mac despierta o vuelve la red, y una franja sobre el terminal dice cómo estaba cada una: ha seguido, se había parado, o aún no hay conexión y por qué. {#reconnection}
- Si la sesión se había parado, eliges: pedirle que siga, empezar de cero o dejarla. {#reconnection}
- Si el servidor se reinicia mientras estás conectado, la sesión se abre otra vez sola. {#reconnection}

## 0.34.0 · 2026-12-29

- La lista de cambios tiene un buscador y, a la izquierda, un índice para ir directo a una versión o a un tema, con los mismos apartados que el manual. {#version}
- Botón «Manual» en la barra superior, al lado de «Cambios». Sustituye al signo de interrogación. {#help}

## 0.33.0 · 2026-12-29

- «Proyecto nuevo…» (⌥⌘N, o al pie del buscador de ⌘O): crea la carpeta, git y, si quieres, un repositorio privado o público en GitHub, y abre la primera sesión con tu idea. {#new-project}

## 0.32.0 · 2026-12-29

- «Continuar en…» también lleva las sesiones de Cursor a tu servidor y las trae, con toda su conversación. {#continue-on}

## 0.31.1 · 2026-12-29

- Las tarjetas que explican un botón vuelven a tener su tamaño: con la norma «Tipografía» de Apariencia activada salían muy estrechas y muy altas. {#help}
- La lista de cambios tiene la letra más grande, y se regula con los botones A de arriba o con ⌘+ y ⌘−. {#version}

## 0.31.0 · 2026-12-29

- «Continuar en…» → «Este Mac» trae una sesión de Claude o Codex de tu servidor, con toda su conversación. {#continue-on}
- Antes de cambiar una sesión de sitio, un aviso dice qué está sin commit o sin subir. {#continue-on}

## 0.30.0 · 2026-12-29

- «Sugerir» (⌥⌘G), en la barra bajo el prompt: cuatro maneras de seguir lo que escribes, según la sesión, el proyecto y tus otros proyectos. Elige una del 1 al 4 y se escribe, sin enviarse. {#suggest}
- Aprende de lo que eliges, y lo guarda en un fichero de texto que puedes leer y corregir. {#suggest}
- Botón «Cambios» en la barra superior, junto a «Agentic Swarms», para ver lo que trajo cada versión. {#version}

## 0.29.0 · 2026-12-29

- Las sesiones nuevas en un servidor empiezan preparadas: el proyecto clonado desde su repositorio y, para Claude, tus reglas, tus skills y lo que recuerda del proyecto. Lo que aprende allí vuelve a este Mac. Las dos cosas se pueden apagar en Ajustes → Terminal. {#servers}

## 0.27.0 · 2026-12-29

- Acceso a este Mac: una sesión de un servidor puede leer los ficheros de este Mac, si la dejas. Una sección nueva del panel derecho compara lo que puede hacer con una sesión de aquí, y te avisa de lo que pidió y no se le dio, para permitirlo con un clic. Empieza apagado. {#mac-access}
- «Igual que en local» le da los mismos permisos que a una sesión de este Mac, hasta que lo apagues o la cierres. {#mac-access}
- Cada sesión nueva en un servidor tiene su propia carpeta, `~/Hypercoder-remote-mac/<proyecto>/<sesión>`. {#servers}

## 0.26.0 · 2026-12-29

- «Tus días» (⌥⌘J, o las barras de la barra superior): en cada uno de los últimos 14 días, los proyectos y sesiones en los que trabajaste, el tiempo en cada uno, cuántas veces cambiaste de proyecto y los tokens de cada modelo. {#journal}
- Dice lo que llama la atención, como las sesiones que gastan casi todos los tokens, y «Preguntar a Claude…» abre una sesión que propone qué cambiar. {#journal}
- Ahora se guarda el tiempo en cada proyecto y sesión, solo en este Mac. Cuenta con Hypercoder delante y tú usando el Mac. {#journal}

## 0.25.0 · 2026-12-29

- «Revisar con otro modelo» (⌥⌘R, o el botón encima de las sesiones abiertas) hace que otro agente compruebe el último trabajo de las sesiones que te esperan, o de las que elijas, y dice cuántos fallos ha encontrado en cada una. Luego llevas la revisión a la sesión con un clic. {#review-sessions}

## 0.24.0 · 2026-12-29

- Una barra bajo el prompt, en el chat y en la terminal, con lo que más haces y su atajo: dictar (⌃⌘V), adjuntar (⇧⌘A), tus frases (⌥⌘1 a ⌥⌘9), el modo y el modelo del agente, compactar y parar. {#prompt-bar}
- Las frases son textos que envías a menudo. Escribe las tuyas en Ajustes → Prompt; la que acaba en «…» solo se escribe, para que la termines. {#phrases}

## 0.23.0 · 2026-12-29

- Las sesiones enviadas desde Faena llevan una etiqueta morada, «Por revisar», en todas las listas, hasta que pulses «Revisada» encima de la sesión. Con un clic derecho se la puedes poner a cualquiera. {#to-review}

## 0.22.1 · 2026-12-29

- Las listas de proyectos de ⌘O dicen también cuántas tareas abiertas tiene cada uno, de su nota de Obsidian y de Faena, para ver cuáles están vivos. {#project-lists}

## 0.22.0 · 2026-12-29

- Cada proyecto tiene su nota de Obsidian: en «Proyecto», encima de las sesiones, un clic la abre y ves cuántas tareas hay abiertas. Hypercoder propone la nota que más se parece al proyecto, y tú la confirmas, eliges otra o la creas. {#project-note}
- Un proyecto sin nota, o con menos de 2 tareas abiertas en ella, sale marcado en rojo. Se puede quitar en Ajustes → Obsidian. {#project-note}

## 0.21.0 · 2026-12-29

- Sigue una sesión en otro agente: clic derecho → «Continuar con…» y elige Claude, Codex o Cursor. La sesión nueva recibe lo último que pediste, la última respuesta y dónde está la conversación entera, te dice qué falta y espera. La primera se queda como estaba. {#continue-with}

## 0.20.0 · 2026-12-28

- Si dejas el ratón quieto 4 segundos sobre un botón, una tarjeta explica lo que es. Haz clic en la tarjeta para leer más en el manual. El tiempo se cambia, o se quita, en Ajustes → Ayuda. {#help}
- La app tiene un manual: la interrogación de la barra superior, o el menú Ayuda. Tiene índice, buscador y su propio tamaño de letra (A− y A+, o ⌘+ y ⌘− mientras está abierto). {#help}

## 0.19.6 · 2026-12-28

- Al añadir un proyecto (⌘O) salen también, a la izquierda, los que más abres, con las veces que has abierto cada uno desde que Hypercoder lleva la cuenta. {#project-lists}

## 0.19.5 · 2026-12-28

- Las sesiones abiertas de Claude y Cursor cambian con el Mac entre claro y oscuro al momento, también mientras trabajan. Antes se quedaban con los colores con los que se abrieron. {#theme}
- Codex no puede cambiar abierto: se reabre solo cuando está parado y sin nada a medio escribir. {#theme}

## 0.19.4 · 2026-12-28

- Vuelve a poderse pegar imágenes en la vista de chat, con ⌘V o ⌃V, y arrastrarlas desde una web u otra app. Salen encima de lo que escribes, cada una con su ✕, y van con el mensaje. {#attach}
- Al abrir la vista de chat, el cursor ya está en el cuadro. {#chat}
- Los mensajes de Codex que llevan una imagen se ven en el chat. {#attach}

## 0.19.3 · 2026-12-28

- Los textos de dentro del código también están ya en inglés, y el español es la traducción. En pantalla no cambia nada, salvo que «Nuevo» en Workflows dice ahora «Nuevo workflow». {#settings}

## 0.19.2 · 2026-12-27

- Hypercoder sale ahora en inglés desde el primer arranque, esté el Mac en el idioma que esté. El español sigue en Ajustes → Idioma. {#settings}

## 0.19.1 · 2026-12-27

- Al añadir un proyecto (⌘O o «Añadir»), el cursor ya está en el buscador: escribe directamente. Igual al elegir una tarea. Al cerrar, el teclado vuelve a la sesión. {#add-project}

## 0.19.0 · 2026-12-27

- Desde Faena, el botón «Abrir en Hypercoder» abre aquí una sesión nueva de Claude en el proyecto elegido, con la tarea y su nota ya enviadas. La sesión queda enlazada con la tarea. {#faena}

## 0.18.0 · 2026-12-27

- Clic derecho en una sesión → «Posponer…»: un panel con lo que más usas, los momentos habituales y un calendario de tres meses. Con un clic queda hecho; también valen las flechas, Intro y Esc. {#snooze}
- Las sesiones pospuestas salen de la lista del proyecto y esperan plegadas al final, en «Pospuestas». {#snooze}
- Ese día, la sesión vuelve la primera de su lista y en «Vuelven hoy», con un aviso. Al abrirla ves lo último que pediste y lo último que hizo, y eliges: que te lo resuma y te pregunte, posponerla otra vez o archivarla. {#snooze}

## 0.17.2 · 2026-12-26

- Los nombres largos de las sesiones, sean del agente que sean, ya no se cortan en la segunda línea: usan todo el ancho y siguen debajo. El agente, el servidor y la memoria van bajo el nombre. {#open-sessions}
- Si el nombre sale de tu primer mensaje y es demasiado largo, termina en una palabra entera. {#open-sessions}

## 0.17.1 · 2026-12-26

- Las sesiones de Cursor siguen el tema claro u oscuro, también en un servidor. Antes salían siempre en negro. Si elegiste un tema en los ajustes de Cursor, se respeta. {#theme}
- «Aplicar a las abiertas», en el tema de la terminal, incluye ahora las que están en un servidor. {#theme}

## 0.17.0 · 2026-12-26

- En una sesión de tu servidor, un clic en la ruta de un archivo que escriba el agente lo baja a Descargas y lo enseña en el Finder. {#server-files}
- Botón de carpeta en esas sesiones: abre en el Finder la carpeta del proyecto en el servidor y monta el disco si hace falta. Se configura en Ajustes → Terminal. {#server-files}

## 0.16.1 · 2026-12-26

- Arreglado: una sesión de Claude en tu servidor salía como inactiva mientras trabajaba. Ahora se ve si trabaja o si te espera. {#states}
- Pegar una imagen o un archivo en una sesión de tu servidor funciona con ⌘V y con Ctrl+V: se copia allí y Claude recibe la imagen adjunta. {#server-files}
- Al pegar un archivo copiado en el Finder se escribe su ruta, no solo su nombre. {#attach}

## 0.16.0 · 2026-12-25

- Tras un corte de luz, un cuelgue o un cierre, el panel derecho recuerda arriba qué sesiones se quedaron a medias, hasta que escribas en ellas o las quites. {#cut}
- Un clic en el número de versión enseña las novedades de cada una; también en el menú Ayuda. {#version}
- Arreglado: tras reiniciar el Mac, una sesión ya cerrada podía salir como abierta. {#states}

## 0.15.2 · 2026-12-25

- El menú «Nueva» enseña cada agente en cada sitio, por ejemplo Cursor en tu servidor, y se elige con un clic. {#new-session}

## 0.15.1 · 2026-12-25

- Contexto, tokens y límites del plan de Codex cuando la sesión elegida es de Codex. {#tokens}

## 0.15.0 · 2026-12-25

- Al abrir un proyecto (⌘O) salen los usados hace poco y los que llevan más de 30 días sin abrir. {#project-lists}
- Un botón manda a la Papelera los que no usas, y se puede deshacer. {#project-lists}

## 0.14.0 · 2026-12-25

- Ajuste para ver solo el resultado de Claude, sin los pasos intermedios. {#only-results}
- Arreglado: algunas sesiones nuevas no se dormían. {#sleep}

## 0.13.0 · 2026-12-25

- Empezar una sesión desde una tarea o una nota de Faena (⇧⌘N). {#faena}
- El tiempo en reposo cuenta desde el último mensaje, también tras reiniciar. {#time}

## 0.12.4 · 2026-12-25

- Cada grupo de sesiones abiertas se pliega y conserva su título y su número. {#fold}

## 0.12.3 · 2026-12-25

- Las sesiones cerradas siguen en la lista 24 horas, también tras reiniciar. {#open-sessions}

## 0.12.2 · 2026-12-25

- Los nombres largos ocupan dos líneas en los paneles. {#panel-text}

## 0.12.1 · 2026-12-25

- Las sesiones paradas en una pregunta de arranque salen en «Te esperan». {#states}

## 0.12.0 · 2026-12-25

- El botón de sesión nueva dice en qué proyecto se abre. {#new-session}
- Registro de actividad en este Mac: proyectos visitados y sesiones abiertas. {#data}

## 0.11.0 · 2026-12-25

- Enlazar una sesión con una tarea de Faena. {#faena}
- Ponerle a un proyecto otro nombre visible. {#project-options}

## 0.10.0 · 2026-12-25

- Posponer sesiones y ponerles un tiempo máximo para hoy. {#snooze}

## 0.9.0 · 2026-12-25

- Hilos del proyecto (⌥⌘T) y sesiones hijas desde cualquier mensaje. {#threads}
- Se ve cuánto lleva dormida cada sesión. {#sleep}

## 0.8.0 · 2026-12-25

- Un botón (⌃⌘H) esconde los proyectos personales. {#work-view}

## 0.7.1 · 2026-12-25

- Abrir la carpeta del proyecto en el Finder (⌥⌘O). {#project-finder}
- Los textos largos de las sesiones, en dos líneas. {#panel-text}

## 0.7.0 · 2026-12-25

- Elegir agente y sitio para cada sesión nueva, con una tabla de lo instalado y sus versiones. {#installed}

## 0.6.0 · 2026-12-24

- Workflows dibujados con cajas y flechas, y Agentic Swarms. {#workflows}

## 0.5.5 · 2026-12-24

- Escribir en una sesión archivada la saca del archivo. {#session-actions}

## 0.5.4 · 2026-12-24

- Los proyectos se ordenan por último uso. {#project-lists}

## 0.5.3 · 2026-12-24

- Las sesiones archivadas salen en el panel derecho mientras están abiertas. {#open-sessions}

## 0.5.2 · 2026-12-24

- Memoria total encima de la lista de proyectos. {#memory}

## 0.5.1 · 2026-12-24

- Siempre a la vista qué agente usa cada sesión y dónde corre. {#agent-place}

## 0.5.0 · 2026-12-24

- Los proyectos, encima de sus sesiones en el panel izquierdo. {#window}

## 0.4.0 · 2026-12-23

- Elegir dónde corren las sesiones: este Mac, otra máquina o la nube. {#places}

## 0.3.0 · 2026-12-23

- Sesiones en otra máquina por SSH, con Claude, Codex y Cursor CLI. {#servers}

## 0.2.0 · 2026-12-23

- Proporción áurea en los paneles y versión en el panel derecho. {#panels}
- Avisos cuando Codex o Cursor piden permiso. {#notifications}

## 0.1.0 · 2026-12-22

- Primera versión: proyectos en pestañas, sus sesiones y la terminal de Claude Code. {#start}
