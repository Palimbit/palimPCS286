# palimPCS286 0.1.0

Primera versión, experimental. Recrea el Olivetti PCS 286 en placas SiDi y MiSTer.

## Qué incluye

El core reproduce el 80286 a 12 MHz, el juego de chips Headland y la VGA Paradise PVGA1A con 256 KB
de memoria de vídeo. Tiene una disquetera de 3,5 pulgadas (720 KB y 1,44 MB), un disco duro de 20 o
40 MB, teclado, ratón PS/2, reloj, puerto serie y altavoz.

También trae cosas que el PCS 286 no llevaba de fábrica y que puedes quitar en el menú: una tarjeta
compatible con Sound Blaster Pro 2 o AdLib, un CD-ROM con música, una tarjeta EMS de 2 MB, hasta
16 MB de memoria y el sonido de las unidades. El chip de música de la tarjeta es un OPL2, no el OPL3
de la Sound Blaster Pro 2 real. El 80287 solo está en MiSTer, siempre puesto. En la SiDi puedes
elegir en el menú entre los 12 MHz de la máquina original y 16 MHz, sin reiniciar.

## Qué hace falta

El core no lleva la BIOS, ni el programa de la tarjeta de sonido, ni DOS, ni controladores. Los
nombres y tamaños de los ficheros están en [SETUP.md](SETUP.md) para la SiDi y en
[SETUP-MiSTer.md](SETUP-MiSTer.md) para MiSTer, los dos en inglés.

Los discos vienen protegidos contra escritura en las dos placas. Antes de instalar DOS en el disco
duro, pon `Protect C` en `Off` en el menú.

## Si vienes de una compilación anterior en MiSTer

Los ajustes del menú vuelven una vez a los de serie, porque ahora se guardan en otro sitio. La
memoria queda en 1 MB. Si tenías otra cantidad, el arranque se para en una pantalla titulada
`BUILT-IN SET-UP`: la BIOS ha encontrado una memoria distinta de la que recordaba. Pulsa Intro y el
PC guarda el cambio y vuelve a arrancar. Si prefieres seguir con la memoria de antes, elígela en
Machine > RAM y usa `Reset`.

## Límites conocidos

- La contraseña de LAN de la BIOS no tiene efecto: el PC arranca con el teclado sin bloquear.
- Cambiar un disquete a mitad de una copia puede estropear el disco nuevo. Hazlo con la unidad en
  reposo; si ya lo has cambiado, vuelve a poner el anterior antes de contestar a DOS.
- Al cambiar la imagen de C: el PC se reinicia. Hazlo cuando DOS no esté leyendo ni escribiendo. En
  la SiDi, si también hay una imagen de CD puesta, quítala antes que la de C:. Con las dos puestas, el
  PC no se reinicia.
- La tarjeta de sonido no lleva los filtros de salida de la original y puede sonar más brillante.
- La opción 12/6 del Set-Up de la BIOS casi no se nota. En una simulación de la SiDi, un bucle de
  lecturas de puerto tarda un 14 % más que con 12/12. Las esperas que el juego de chips añade a los
  puertos están en MiSTer, pero no en la SiDi.
- El chip de vídeo no atiende algunas configuraciones raras de memoria, como chain-4 en B8000h.
- En la SiDi, la música del CD solo se ha simulado: en la placa se ha jugado desde un CD sin pistas
  de audio.
- Lo que elijas en el menú no se guarda solo. En la página principal del menú pulsa la flecha
  derecha, que abre la página `System` de la placa, y elige `Save settings`. En MiSTer queda en
  `config/PCS286.CFG`.
- En la SiDi, `Save settings` puede no guardar nada si falta `PCS286.CFG` en la raíz de la tarjeta, y
  no avisa. El paquete trae uno con los ajustes de fábrica en
  `blank-disks/PCS286_SiDi_menu_settings.zip`.
- En la SiDi, el disco duro vacío del paquete no se ha probado en una placa.
- En la SiDi, si la tarjeta SD tarda más de 1,4 segundos con un sector, el programa puede recibir un
  error de disco. El sector no se pierde, y el LED se queda encendido hasta que vuelvas a cargar el
  core.
- En MiSTer, el 80287 da 03FFh como palabra de control tras FNINIT, igual que un 8087. Los documentos de
  Intel no coinciden en el valor del 80287, y no se ha medido en un chip real.
- En MiSTer el core está ajustado para módulos SDRAM de grado -7. El margen de lectura no se ha
  medido en una placa.
- No se ha comparado con un PCS 286 real y no es exacto ciclo a ciclo.

## Bitstreams

Compilaciones del 30 de diciembre de 2026. SHA-256:

- SiDi: `87c9880aff669d7a95fabdfab1038e29b269c562df9c447adf6cca8b0a7fc621`
- MiSTer: `25c83e5b677aeecb7a79988b787d35dc46bb3f8cf64a6fc449b26abf180bf0c9`

Licencia: GPL-3.0-or-later; las partes de otros autores conservan la suya, que figura en
[NOTICE.md](../NOTICE.md). No tiene relación con Olivetti.
