# Survive (Beta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · **🇪🇸 Español** · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Traducción al español de la documentación inglesa. Los comandos, rutas y nombres de archivo no se traducen.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Descargar para Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Descargar para Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Descargar_para_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Descargar para Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Descargar_para_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Descargar para Windows"></a>
</p>

> [!NOTE]
> **Plataformas compatibles: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> y <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** Los paquetes portables ya incluyen el motor Rust precompilado (la versión de Windows también trae un entorno Ruby 3.3 portátil). Pulsa un botón de arriba para descargar el archivo de tu sistema.

## Índice

- [Inicio rápido](#inicio-rápido)
- [Paquetes portátiles](#paquetes-portátiles)
- [Controles](#controles)
- [Jugabilidad](#jugabilidad)
- [Guardado y persistencia](#guardado-y-persistencia)
- [Renderizado y rendimiento](#renderizado-y-rendimiento)
- [Ajustes y localización](#ajustes-y-localización)
- [Soporte de plataformas](#soporte-de-plataformas)
- [Desarrollo](#desarrollo)
- [Variables de entorno](#variables-de-entorno)

## Inicio rápido

**Requisitos**

- **CRuby 3.3** (MRI), sin JRuby ni Java.
- **Motor Rust**: incluido para Linux x86_64 en `vendor/linux-x86_64/survive_engine.so` o compilado localmente.
- **Python 3** (opcional): entrena en segundo plano el modelo de navegación de mobs.
- **Vulkan** (opcional): renderizado del mundo en GPU.
- **GTK3 + Cairo** (Linux/BSD): ruta nativa de dibujo Cairo.

**Ejecutar**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

El lanzador busca CRuby, usa el motor de `rust_engine/target/release/` o uno precompilado de `vendor/<os>-<arch>/` e instala las gemas que falten con Bundler. Biblioteca: `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**Compilar el motor**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Requiere Rust (`cargo`), compilador/enlazador C (`build-essential` en Ubuntu/Debian, Xcode CLI tools en macOS, Visual Studio C++ tools en Windows), cabeceras de CRuby y `libclang` (`LIBCLANG_PATH` si está fuera de la ruta estándar). El script elige CRuby explícitamente, usa otro enlazador si falta `cc`, reasigna rutas de compilación a `/build` (sin rutas personales en el binario) y muestra instrucciones si falta un compilador.

**Instalar gemas Ruby**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Paquetes portátiles

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Resultado:

- `dist/SurviveGame-<os>-<arch>/` — carpeta lista para copiar;
- `dist/SurviveGame-<os>-<arch>.tar.gz` y `.zip` (Linux/macOS);
- `dist/SurviveGame-windows-<arch>/` y `.zip` (Windows).
- **Aplicaciones de escritorio**: `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (paquete macOS con `Info.plist`, `AppIcon.icns` y `Contents/MacOS/SurviveGame`).
- **Motores vendorizados**: `vendor/<os>-<arch>/` guarda los motores precompilados para Linux, Windows y macOS; `bin/build-vendor` (`bin\build-vendor.bat` en Windows) actualiza el motor del sistema actual y la CI `.github/workflows/vendor.yml` compila motores y aplicaciones para todas las plataformas.
- **Versión Windows en Linux**: `bash bin/package-release-windows` compila `dist/SurviveGame-windows-x86_64/` (motor precompilado `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, Ruby 3.3 portátil para Windows y gems de Windows), y `bash bin/run-wine` lo ejecuta mediante Wine. `bash bin/build-rust-engine-windows` reconstruye `vendor/windows-x86_64/survive_engine.dll` en Linux con MinGW-w64 (UCRT).

El paquete incluye la aplicación (`lib`, `assets`, `locales`, `bin`, tests, README, Gemfile), fuentes Rust, motor precompilado en `vendor/<os>-<arch>/` y gemas Ruby en `vendor/gems/`. Se excluyen carpetas de IDE (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) y `rust_engine/target`; el script limpia las extensiones nativas y falla si queda alguna ruta del directorio personal del desarrollador. Descomprímelo en cualquier lugar y ejecuta `bash bin/run` (o `bin\run.bat`).

Los paquetes son específicos de plataforma (motor y gemas nativas se compilan para el SO/arquitectura y ABI de Ruby de destino): en Linux/macOS ejecuta `bash bin/package-release`; en Windows, `bin\package-release.bat` reúne `vendor\windows-<arch>\survive_engine.dll` y las gemas de Windows y crea el ZIP con PowerShell.

## Controles

| Acción | Tecla |
| --- | --- |
| Moverse (incluye diagonales) | `WASD` o flechas |
| Correr | Mantener `Alt` |
| Recolectar / atacar / usar objeto | Clic izquierdo en objeto o mob cercano |
| Colocar / encender / cocinar / embarcar / comer | Clic derecho (mantener sobre el jugador para comer) |
| Abrir inventario | `E` |
| Seleccionar hotbar | Clic o `1`–`9` |
| Comer la comida seleccionada | `F` |
| Recolectar arbusto / minar piedra cercana | `I` |
| Crear un hacha con los recursos disponibles | `C` |
| Contador FPS (esquina superior izquierda) | siempre activo |
| Zoom de cámara (vista ×2 como máximo) | `Z` o rueda del ratón |
| Pausa / controles / lista de mundos | `Escape` |

Las teclas se reasignan en el menú de pausa (elige una acción y pulsa una letra latina o dígito; `Escape` cancela). Si la tecla ya está asignada, se intercambian. Las flechas siempre sirven para moverse. Archivo: `$XDG_CONFIG_HOME/survive/controls.json` (o `~/.config/survive/controls.json`).

## Jugabilidad

### Mundos y modos

- **Creación**: estación, mes, hora, duraciones de día/estación, tipo de mundo, densidad de recursos y mobs, modo, dificultad, estructuras iniciales (fogatas apagadas), cofre extra, conservar inventario al morir y nombre del mundo.
- **Modos**: Supervivencia, Creativo y Aventura. En Creativo salud y hambre siempre llenas, sin inanición ni ahogamiento ni daño climático, barras ocultas (aún sin inventario infinito). En Aventura no se recolecta ni caza, pero se permite autodefensa.
- **Semilla y generación**: la semilla determina terreno y recursos; mundos con la misma semilla tienen ID distintos. Rust genera chunks 8×8 en paralelo, mantiene una ventana activa 5×5 (hasta 256 chunks en caché); coordenadas ±1 000 000 000. El mapa jugable aún no coincide con la vista previa PNG.
- **Lista de mundos**: SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3` (o `~/.local/share/survive/worlds.sqlite3`). Borrar un mundo elimina estado, subchunks y vistas previas y compacta la base.

### Recolección, animales y comida

- Arbusto: 1 clic da bayas; árbol: 5 clics dan madera y manzana; piedra: 5 clics (2 con pico). El progreso se guarda.
- El mineral de hierro da 2 piedras y 1 hierro; el pico de hierro mina en 1 golpe. Hacha y pico también aumentan el daño contra animales.
- Los animales pacíficos se mueven una vez por segundo, pastan y huyen al ser atacados. 3 clics dan carne cruda; las tijeras dan lana. Carne cruda: 8 de hambre; cocida: 25.
- Comer también cura proporcionalmente al hambre restaurada. Con hambre ≥ 50 y temperatura corporal segura, la salud se regenera lentamente.
- El hambre baja 1 cada 40 acciones exitosas (incluido caminar); la inanición reduce la salud.

### Inventario y creación

`E` abre un panel triple: libro de recetas, rejilla 3×3 + inventario, panel de personaje (sprite, mano secundaria «ВТОРАЯ РУКА», cuatro ranuras de armadura «БРОНЯ»: casco, peto, pantalones, botas).

- Clic izquierdo: coger, colocar, combinar o intercambiar; clic derecho: mitad de pila o un objeto; arrastrar con el izquierdo pulsado.
- Mantener clic derecho y moverse coloca un objeto en cada ranura elegible.
- El resultado se mueve como una pila normal (requiere cursor vacío); las recetas se pueden desplazar e invertir.
- Objetos únicos (herramientas, mechero, tijeras, piezas de armadura): solo una unidad. Cada ranura de armadura acepta solo su pieza.
- Inventario, mano secundaria, rejilla, selección y cursor se guardan. Los diseños antiguos migran (`wool_armor` antiguo → peto).

Recetas básicas (rejilla 3×3; cada símbolo consume un objeto):

```text
Stone axe (1 axe)      Stone pickaxe (1 pickaxe)    Iron versions
stone stone .          stone stone stone            replace stone with iron
wood  wood  .          .     wood  .                 in the same pattern
.     wood  .          .     wood  .
```

```text
Planks (4)      Campfire (1)          Lighter (1)    Oar (1)          Boat (1)
wood  .  .      stone . stone         stone  .  .    .  planks .      oar    .  .
.     .  .      .     .     .         planks .  .    .  planks .      planks .  planks
.     .  .      planks planks planks  .      .  .    .  .      .      planks planks planks
```

Aún no hay mesa de trabajo separada. Crear el bote consume el remo: fabrique otro para dirigirlo.

El mineral de carbón se parece al de hierro: al picarlo con pico da carbón y piedra. Un carbón y una tabla fabrican cuatro antorchas en la rejilla de artesanía.

### Tijeras, lana y armadura

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Selecciona las tijeras en la hotbar y haz clic izquierdo en una oveja adyacente: da 1–3 lana, asusta al animal sin matarlo, lo marca como esquilado y cambia su sprite (piel rosada, cuerpo más fino, sin lana). Al minuto (60 ticks) la lana vuelve a crecer; el temporizador se guarda con el animal y la caché del chunk.

La armadura de lana es un conjunto de 4 piezas (patrones estilo Minecraft):

| Pieza | Coste | Patrón |
| --- | --- | --- |
| Casco | 5 lana | `XXX / X.X` |
| Peto | 8 lana | `X.X / XXX / XXX` |
| Pantalones | 7 lana | `XXX / X.X / X.X` |
| Botas | 4 lana | `X.X / X.X` |

Conjunto completo: 24 lana. Cada pieza es única, solo cabe en su ranura y se guarda.

### Fogatas, botes y viaje

- Coloca una fogata con clic derecho en una casilla libre adyacente. El mechero la enciende; la carne cruda inicia la cocción, lista a los 5 s y se recoge con clic derecho. La cocción avanza solo en un chunk activo cercano al jugador.
- La exploración genera ríos, lagos y océanos de forma determinista. Los ríos se cruzan a pie; en lagos/océanos se pierden 5 de salud por segundo sin bote. La pausa detiene el daño.
- Coloca el bote con clic derecho en agua adyacente, clic derecho sobre él para embarcar, teclas de movimiento para remar y clic derecho sobre el jugador para desembarcar en una orilla libre. El agua congelada evita ahogarse y ralentiza la marcha un 80 %; el bote mantiene sus controles.
- Una antorcha seleccionada en la barra rápida (o en la mano secundaria) arde en la mano del jugador: ilumina el camino como una hoguera con menor radio, calienta solo un poco (mucho menos que una hoguera) y mantiene alejados a los mobs hostiles. El mechero apaga una hoguera encendida.
- La tienda se fabrica con lana en triángulo (tres lanas en la fila superior, una en el centro y una debajo) y se coloca con clic derecho en una casilla vecina libre; el clic izquierdo la recoge. El clic derecho sobre una tienda mete al jugador dentro y empieza el sueño: la pantalla se vuelve completamente negra (sobre el negro solo quedan visibles el reloj y las barras de estado de arriba), las agujas del reloj giran rápido exactamente 8 horas de juego y el jugador despierta (solo se puede dormir después de las 20:00). La temperatura corporal se guarda en el momento de entrar en la tienda y se mantiene durante el sueño. Durante el sueño no aparecen mobs nuevos; los animales y hostiles existentes son teletransportados por la política C de sueño a donde habrían llegado (una sola simulación C, sin caídas de FPS); los hostiles desaparecen al amanecer según las reglas habituales.

### Mobs y navegación

- Zombis, esqueletos, arañas y vampiros aparecen de noche, persiguen y atacan cuerpo a cuerpo. Los vampiros son los más fuertes; zombis y esqueletos los más débiles. La dificultad cambia el daño; la dificultad pacífica impide hostiles. Desaparecen al amanecer o si se alejan.
- Solo aparecen en casillas de tierra visibles y libres en chunks activos, a 3 casillas o más del jugador. Animales: como mucho uno cada 10 s (límite 8/12/16); hostiles: límite 4/6/8, intervalo 8/5/3 s.
- Las decisiones de mobs vienen de un pequeño módulo C11 (esquiva local, sin pathfinding global), validado por Rust. Sprites 2D direccionales originales (andar, atacar, dañado, muerte).
- Un proceso Python 3 en segundo plano entrena un modelo de navegación compartido (mapas 5×5, etiquetas Dijkstra, perceptrón promediado). Pesos en `$XDG_CACHE_HOME/survive/navigation` (o `~/.cache/survive/navigation`) con bloqueo exclusivo, reemplazo atómico y SHA-256 del entrenador y `mob_learning.py`. Rust da una vista 9×9, C busca celdas alcanzables y el clasificador elige rutas de igual coste. Sin modelo se mantiene la política anterior. Ver `rust_engine/native/NAVIGATION.md`. Un segundo script Python entrena el modelo de evitación del fuego para los mobs hostiles (salir de la luz de hogueras y de la antorcha del jugador): `rust_engine/native/train_fire_avoidance.py` guarda los pesos en `$XDG_CACHE_HOME/survive/fire_avoidance`, y la política C aplica los pesos entrenados y suaviza la elección con histéresis para que los mobs huyan de la luz sin saltos caóticos.
- Los mobs hostiles temen al fuego: huyen de las hogueras encendidas y del jugador con antorcha y nunca entran en la zona iluminada; los animales también evitan las hogueras encendidas. Los fotogramas izquierdos de los mobs son espejos horizontales reales, así que nunca aparecen boca abajo.

### Estaciones, clima y temperatura

- **Reloj**: un día dura 4 minutos; estación por defecto 30 días (3 meses); las duraciones de las partes del día son pesos que cambian suavemente con la estación (mañana en primavera, día en verano, tarde en otoño, noche en invierno). Reloj, calendario y año (avanza el 1 de enero) se guardan. La pausa detiene el mundo; animales y cocina siguen con el inventario abierto.
- **Follaje y precipitación**: cada árbol tiene un color otoñal fijo (amarillo, naranja o rojo). A comienzos de septiembre el follaje sigue verde, se vuelve amarillo y rojo hacia octubre y cae poco a poco durante octubre; en abril vuelve igual de gradualmente y recupera su volumen completo en mayo. El invierno sigue siendo moderado (tipo Vorónezh: inviernos fríos y nevados, primaveras lluviosas y floridas, otoños ventosos y secos), pero el verano se vuelve extremo como en Arabia Saudí: de junio a agosto no cae ni una gota y solo hay sol abrasador (+40…+50 °C). El clima es determinista según semilla y día.
- **Nieve en copas y hojas caídas**: durante las nevadas la nieve también se posa en las copas de árboles y arbustos (se derrite cuando la temperatura del aire es positiva, más rápido cuanto más calor hace, y desaparece al instante a +10 °C o más). La caída de hojas está ligada a los árboles del mundo, no a la pantalla; las hojas que caen al suelo permanecen 4 días, luego 4 días más marchitas y marrones y desaparecen.
- **Nieve**: la nieve solo aparece durante las nevadas (con temperatura bajo cero) y se acumula poco a poco, tick a tick; sin nevadas el suelo queda despejado (un mundo iniciado en la temporada de nieve — noviembre–abril — ya tiene nieve); se derrite con temperatura del aire positiva, más rápido cuanto más calor hace (la lluvia acelera aún más) y a +10 °C o más desaparece al instante; en mayo desaparece. La nieve es una capa geométrica aparte (losetas azul claro, montículos sombreados, huellas del jugador, animales y hostiles); las huellas se desvanecen y desaparecen con el deshielo.
- **Temperatura**: en invierno el aire cae rápidamente a -20 °C a mediados de enero (el 1 de diciembre y el final de febrero siguen alrededor de -5 °C); mayo y septiembre siguen siendo clásicos (+22 °C el último día de mayo y el 1 de septiembre). El 1 de junio el aire ya está a +25 °C y sube suave pero rápidamente hasta +45 °C a principios de julio, alcanza +50 °C a mediados de julio, vuelve a +25 °C el 10 de agosto y a +22 °C el 1 de septiembre. El sobrecalentamiento ahora empieza a +25 °C (antes +35 °C): tras 15 s por debajo de 0 °C o a +25 °C o más, el jugador recibe 2 de daño cada 5 s; Creativo es inmune.
- **Armadura de lana**: cada pieza siempre añade calor (casco +5 °C, peto +10 °C, pantalones +7 °C, botas +3 °C). Conjunto completo: +25 °C y suelo de confort +5 °C; la velocidad de calentamiento crece con el conjunto. El bono se aplica a cualquier temperatura: fuera de heladas la armadura sobrecalienta por encima de +25 °C y causa daño; al quitarla el cuerpo se enfría. No hay refugios.
- **Partículas**: lluvia en densas franjas diagonales multicapa con longitud, velocidad y opacidad variables; nieve en copos superpuestos de distintos tamaños con vaivén y núcleo brillante en los cercanos. La densidad escala con el área de la ventana y el ajuste «Частицы» y se dibuja en unos pocos rellenos de trazado Cairo.
- **Sombras del sol**: salida al este, arco por el sur, puesta al oeste; más altas en verano (≈60° en julio) y más bajas en invierno (≈30° en enero). Se desvanecen cerca del horizonte, no se superponen y desaparecen de noche. Las sombras repiten la silueta de su objeto: un mob proyecta una sombra con su forma y un árbol la de su copa y tronco.
- **Noche y luz de hoguera**: la mañana y la tarde son crepúsculo, la noche es la parte más oscura. Una hoguera encendida recorta un radio de luminosidad en la oscuridad nocturna: alrededor del fuego hay luz de día y la oscuridad vuelve suavemente con la distancia (el radio es el doble que antes y no hay mancha de color sobre la escena). En la ruta Vulkan la oscuridad nocturna y los círculos de luz de las hogueras los calcula el shader de fragmentos, así que encender una hoguera no añade trabajo Cairo.

## Guardado y persistencia

- **Escritura en segundo plano**: cada cambio encola una instantánea a SQLite; las pendientes se fusionan. «Сохранить и выйти» y cerrar la ventana esperan la última instantánea. Si falla el guardado, el juego pausa y ofrece reintentar.
- **Chunks**: un chunk 8×8 se guarda como cuatro filas de subchunks 4×4; solo las filas cambiadas se escriben en una transacción. Campos (entities, hostiles, mining, fires, boats, drops, water, shoreline, huellas de nieve activas) se dividen por subchunk, se ordenan con un marcador y se comprimen con zlib.
- **Caché Rust**: entidades/minería/huellas activas viven en el motor; al salir de la ventana 5×5 el chunk se empaqueta en caché comprimida (con `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). La caché también se divide en subchunks, por lo que solo se reescriben las partes cambiadas.
- **Migraciones**: las partidas antiguas migran al cargar (mano secundaria y armadura, antiguo `wool_armor`, capa de nieve y huellas); `world.json`/`game-state.json` antiguos se importan a SQLite y se conservan como respaldo.
- **Muerte**: «Возродиться» devuelve cerca del spawn con salud y hambre llenas. Por defecto el inventario cae en el lugar y se recoge desde la misma casilla o una adyacente (hace falta espacio para todo el lote, los objetos únicos no se duplican). La casilla «Сохранять инвентарь» desactiva la caída; se ajusta al crear o con «Редактировать».

## Renderizado y rendimiento

- **Ruta Vulkan** (Linux/BSD con GTK+Cairo y Vulkan): suelo, agua/orilla/hielo y sprites se envían como quads instanciados, se renderizan fuera de pantalla y se vuelcan con una sola llamada Cairo. Las gotas de lluvia, los copos y las hojas caídas también son instancias GPU, y la oscuridad nocturna y los círculos de luz de las hogueras son uniformes del mismo shader: ni la nieve ni una hoguera encendida cambian el coste por fotograma. UV del atlas y capas estáticas en caché, memoria de frame reutilizada, capa de nieve en caché por estado/viewport.
- **Alternativa**: Cairo/Glimmer en macOS/Windows o sin Vulkan; la jugabilidad no cambia.
- **Culling**: Rust devuelve índices conservadores de entidades/objetos visibles; en GTK/Cairo una segunda pasada omite objetos totalmente cubiertos por píxeles opacos (caché alfa PNG, orden de dibujo y animaciones; el jugador siempre se conserva). Solo se filtra el dibujo.
- **Mediciones**: rendimiento CPU ≈5× la base (`bin/bench-cpu`); frame GPU ≈2,5× más rápido que la ruta Cairo (`bin/bench-frame`: Vulkan 0,77 ms + 1,00 ms volcado frente a Cairo 2,48 ms).
- **Estadísticas**: el contador de FPS se muestra siempre en la esquina superior izquierda con un único valor FPS: la velocidad real de render (la lógica del juego sigue a 30 Hz).
- **Animación**: la lógica del juego avanza a 30 Hz, pero dentro de un mundo la imagen se redibuja tan rápido como permite el coste del fotograma: los FPS de la esquina superior izquierda son la velocidad real de render, así que las optimizaciones se ven ahí; las pantallas estáticas o en pausa no se redibujan continuamente; clima y hojas hasta 15 Hz; la capa de nieve con huellas se vectoriza con Numo::NArray si el gem está instalado (`SURVIVE_NO_NUMO=1` lo desactiva). El JIT se activa de forma perezosa tras abrir un mundo (`SURVIVE_JIT=0` para desactivar).
- **Recursos**: texturas, superficies Cairo y sprites se liberan al salir de un mundo; los procesos de sonido se separan y detienen al cerrar el juego.

## Ajustes y localización

La ventana de ajustes (`lib/settings_window.rb`) incluye General, Gráficos, Audio, Controles, Idioma y Accesibilidad. `lib/settings_manager.rb` guarda los valores en `$XDG_CONFIG_HOME/survive/settings.json` (o el directorio de plataforma) y los aplica al instante: pantalla completa, consejos, pausa al perder foco, distancia de dibujado, partículas («Минимум»/«Уменьшено»/«Все»), iluminación suave, volúmenes, sensibilidad, invertir ratón, salto automático, subtítulos, alto contraste, vibración de pantalla e idioma.

- **41 idiomas** en `locales/*-language.json`, con los nombres siempre en su propia escritura.
- El idioma por defecto es el ruso; el juego nunca cambia solo a español ni a otro idioma.
- Los archivos contienen solo traducciones nativas; las claves faltantes recurren al diccionario ruso (el inglés tiene su diccionario completo), así que el inglés no se filtra a otros idiomas. Validación: `ruby bin/check-locales`.
- Efectos y ambientes reproducidos por `lib/sound_player.rb` mediante el backend de audio de la plataforma.

## Soporte de plataformas

`lib/platform.rb` aísla la detección de SO, búsqueda de bibliotecas (`.so`/`.dylib`/`.dll`, Homebrew), carpetas de configuración/datos/caché, búsqueda de ejecutables, backends de audio y nombre del motor.

- **Linux/BSD**: ruta nativa GTK/Cairo si hay Cairo; icono `Game.png` y entrada de escritorio Wayland registrados automáticamente.
- **macOS/Windows**: ruta Glimmer/LibUI. Lanzadores `bin/run` / `bin/run.bat`; compilación `bin/build-rust-engine` / `.bat`; empaquetado `bin/package-release` / `.bat`.
- Iconos: PNG emoji transparentes dibujados por Cairo en GTK o con `image` de Glimmer en otras plataformas.

## Desarrollo

```text
lib/          código Ruby del juego (sesión, inventario, render, menús, ajustes)
locales/      diccionarios JSON de localización
assets/       sprites, iconos, sonidos, texturas de suelo
rust_engine/  motor Rust (lógica, chunks, visibilidad, renderizador Vulkan)
bin/          lanzadores, compilación/empaquetado, benchmarks, generadores
test/         suites Minitest (Ruby) y pruebas Python de navegación
```

**Fronteras entre lenguajes**

Cada lenguaje tiene una única tarea; las reglas del juego nunca viven en las capas de C ni de Python.

| Lenguaje | Responsabilidad | Dónde |
| --- | --- | --- |
| **Ruby** | Flujo de juego e interfaz: estado de la sesión, inventario y objetos, recetas, menús, ajustes y localización, orquestación del guardado, entrada, dibujo del HUD (Cairo/Glimmer), reproducción de sonido | `lib/`, `bin/` (scripts Ruby) |
| **Rust** | Motor del juego: estado y reglas (`game/mod.rs`), generación del mundo (`game/world.rs`), clima, nieve y hojas (`game/weather.rs`), empaquetado de chunks (`game/storage.rs`), simulación de mobs, aparición y avance del sueño (`game/ai.rs`), acciones del jugador (`game/actions.rs`), pruebas del motor (`game/tests.rs`), renderizador Vulkan (`renderer.rs`), descarte por visibilidad (`visibility.rs`), puntos de entrada FFI para Ruby (`lib.rs`) | `rust_engine/src/` |
| **C** | Solo IA de mobs de bajo nivel: decisiones de deambular/huir/pastar, navegación local con Dijkstra y evitación del fuego con los pesos entrenados en Python, y la estabilización de ese modelo (clases de luz, histéresis). Sin reglas de juego, sin renderizado, sin bucles de simulación | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Solo entrenamiento offline: calcula los pesos de navegación y de evitación del fuego y los guarda en `$XDG_CACHE_HOME/survive/<model>/model.json`. El perceptrón compartido, el bloqueo, el reemplazo atómico y la invalidación de caché están en `mob_learning.py`; el digest cubre el entrenador y ese módulo, así que solo se reentrena cuando cambia el código Python. Con una caché válida, el worker de Ruby instala los pesos sin iniciar Python (≈0,3 ms en lugar de lanzar el entrenador) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` es el punto de entrada nativo de Windows (`SurviveGame.exe` lanza `bin\run.bat`); es infraestructura de empaquetado, no lógica del juego.

**Compilación y pruebas**

```sh
bash bin/build-rust-engine
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby \
  cargo test --release --manifest-path rust_engine/Cargo.toml

bash bin/check-locales
GEM_PATH="$HOME/.local/share/gem/ruby/3.3.0:$HOME/.local/share/gem/bundle/ruby/3.3.0" \
  /usr/bin/ruby test/shearing_armor_test.rb

/usr/bin/ruby bin/bench-cpu
/usr/bin/ruby bin/bench-frame
python3 test/mob_navigation_test.py
```

Cada `test/*_test.rb` es una suite Minitest independiente. En CRuby sin YJIT/RJIT las utilidades JIT usan el intérprete y todas las pruebas pasan.

**Regenerar recursos**

- `ruby bin/build-animation-frames` — fotogramas de jugador, animales y ovejas esquiladas `animal_sheared_*` (ImageMagick).
- `ruby bin/build-leaf-sprites` — hojas (ImageMagick).
- `ruby bin/build-season-sprites` — árboles estacionales (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — fotogramas de hostiles (ChunkyPNG).

Los sprites de personaje, animales, objetos e ítems son ilustraciones 2D originales. El suelo usa la textura redimensionada [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) de Poly Haven ([CC0](https://polyhaven.com/license)).

## Variables de entorno

| Variable | Uso |
| --- | --- |
| `SURVIVE_JIT=0` | Desactivar la activación perezosa de YJIT/RJIT |
| `SURVIVE_STARTUP_TIMING=1` | Imprimir tiempos de carga Ruby / ventana / primer frame |
| `LIBCLANG_PATH` | Ruta de `libclang` al compilar el motor |
| `RUBY`, `CARGO`, `CC`, `CXX` | Sobrescribir herramientas de los scripts |
| `BUNDLE_PATH` | Sobrescribir la carpeta de gemas de Bundler |
| `RAYON_NUM_THREADS` | Limitar hilos de Rayon |
| `WAYLAND_DISPLAY` | Detectado en Linux para la ruta de ventana/icono Wayland |
| `GDK_BACKEND` | En Wayland el juego elige X11 (XWayland) para evitar un renderizado lento con escalado fraccionario; `GDK_BACKEND=wayland` lo anula |
| `SURVIVE_NO_NUMO` | Desactivar la aceleración Numo::NArray de la capa de nieve (vuelve a Ruby puro) |
