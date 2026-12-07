# Lectura en voz alta propia de Velia

## Paso 1: Velia abre la pantalla de la persona adulta mayor

`PantallaPrincipalNube` revisa el rol de la cuenta. Cuando el rol es `adult`, obtiene el perfil activo y crea `PantallaInicioAdulto`:

```dart
if (cuenta.rol == 'adult') {
  final perfil = _servicio.adultoSeleccionado;
  if (perfil == null) {
    return const Scaffold(
      body: Center(
        child: Text('No se encontró el perfil vinculado.'),
      ),
    );
  }

  return Scaffold(
    appBar: AppBar(
      // Título y controles de la pantalla.
    ),
    body: PantallaInicioAdulto(adulto: perfil),
  );
}
```


## Paso 2: La pantalla carga los datos que puede leer

Al iniciarse, `PantallaInicioAdulto` pide al servicio de nube que observe los datos del perfil:

```dart
void initState() {
  super.initState();
  _load();
  // También inicia otras actualizaciones de la pantalla.
}

void _load() {
  _data = _service.escucharDatosAdulto(widget.adulto.id);
}
```

La pantalla recibe ese flujo con `StreamBuilder`. Cuando llegan los datos, los separa en horarios, rutina y citas:

```dart
Widget build(BuildContext context) => StreamBuilder<
      (List<HorarioBienestar>, List<ElementoRutina>, List<CitaVelia>)>(
  stream: _data,
  builder: (context, snapshot) {
    // Muestra carga o error mientras llegan los datos.
    final (schedules, routine, appointments) = snapshot.data!;

    // A partir de estos datos construye el botón,
    // las tarjetas de rutina y las tarjetas de citas.
    return ListView(children: [
      // Elementos de la pantalla...
    ]);
  },
);
```


## Paso 3: La pantalla arma la frase de cada rutina

Antes de leer una tarjeta, Velia convierte sus datos en una frase. El método `_descripcionRutina()` de `pantalla_inicio_adulto.dart` forma la oración según el tipo de rutina, la dosis, el horario, los días y el periodo:

```dart
String _descripcionRutina(ElementoRutina item) {
  final esMedicamento = item.tipo == TipoRutina.medicamento;
  final partes = <String>[
    esMedicamento
        ? 'Medicamento: ${item.nombre}.'
        : 'Actividad: ${item.nombre}.',
  ];

  if (esMedicamento && item.dosis.trim().isNotEmpty) {
    partes.add('Toma ${item.dosis}.');
  }

  if (item.modo == ModoHorario.intervalo) {
    partes.add(
      'Cada ${item.intervaloHoras ?? 8} horas, empezando a las '
      '${_horaHablada(item.horaInicio ?? '08:00')}.',
    );
  } else if (item.horas.isNotEmpty) {
    partes.add('A las ${item.horas.map(_horaHablada).join(' y a las ')}.');
  } else {
    partes.add('Horario pendiente.');
  }

  partes.add('${_diasHablados(item.dias)}.');
  partes.add(_periodoHablado(item));
  return partes.join(' ');
}
```

Para que los datos se entiendan al escucharlos, se convierten horas, días y fechas a palabras. Este es el método que convierte la hora:

```dart
String _horaHablada(String valor) {
  final partes = valor.split(':');
  if (partes.length != 2) return valor;
  final hora = int.tryParse(partes[0]);
  final minuto = int.tryParse(partes[1]);
  if (hora == null || minuto == null) return valor;

  final hora12 = hora % 12 == 0 ? 12 : hora % 12;
  final periodo = hora == 0 || hora >= 19
      ? 'de la noche'
      : hora < 6
          ? 'de la madrugada'
          : hora < 12
              ? 'de la mañana'
              : 'de la tarde';

  return minuto == 0
      ? '$hora12 $periodo'
      : '$hora12 con ${minuto.toString().padLeft(2, '0')} $periodo';
}
```

Y estos son los métodos que convierten los días y el periodo:

```dart
String _diasHablados(List<int> dias) {
  const nombres = [
    'lunes', 'martes', 'miércoles', 'jueves',
    'viernes', 'sábado', 'domingo',
  ];
  if (dias.length == 7) return 'Todos los días';

  final seleccionados = dias
      .where((dia) => dia >= 1 && dia <= 7)
      .map((dia) => nombres[dia - 1])
      .toList();

  if (seleccionados.isEmpty) return 'En los días programados';
  return 'Los ${seleccionados.join(', ')}';
}

String _periodoHablado(ElementoRutina item) {
  if (item.periodoIndeterminado) return 'Por tiempo indeterminado.';
  final inicio = item.fechaInicio;
  final fin = item.fechaFin;

  if (inicio == null && fin == null) {
    return 'Sin fecha de término definida.';
  }
  if (inicio == null) return 'Hasta el ${_fechaHablada(fin!)}.';
  if (fin == null) return 'Desde el ${_fechaHablada(inicio)}.';

  final dias = fin.difference(inicio).inDays.abs() + 1;
  final duracion = dias % 7 == 0
      ? '${dias ~/ 7} ${dias ~/ 7 == 1 ? 'semana' : 'semanas'}'
      : '$dias ${dias == 1 ? 'día' : 'días'}';
  return 'Por $duracion, del ${_fechaHablada(inicio)} '
      'al ${_fechaHablada(fin)}.';
}
```

Por ejemplo, si la tarjeta describe un medicamento llamado “vitamina”, con dosis “una tableta”, a las `08:00` de lunes a viernes y sin fecha de término definida, la frase resultante se parece a: “Medicamento: vitamina. Toma una tableta. A las 8 ocoho de la mañana. Los lunes, martes, miércoles, jueves, viernes. Sin fecha de término definida.”

## Paso 4: La frase se conecta con su tarjeta

La pantalla envuelve cada tarjeta de rutina con `GestoAccesible` y le pasa la frase que acaba de construir:

```dart
...todaysRoutine.map((r) => GestoAccesible(
  texto: _descripcionRutina(r),
  child: Card(
    child: ListTile(
      leading: Icon(
        r.tipo == TipoRutina.medicamento
            ? Icons.medication
            : Icons.directions_walk,
      ),
      title: Text(r.nombre),
      subtitle: Text(
        [
          if (r.dosis.isNotEmpty) r.dosis,
          if (r.modo == ModoHorario.horasFijas)
            r.horas.join(', ')
          else
            'Cada ${r.intervaloHoras} horas',
        ].join(' · '),
      ),
    ),
  ),
))
```

Para las citas, la pantalla prepara asunto, fecha y hora y los pasa de la misma manera:

```dart
...upcoming.take(5).map((c) => GestoAccesible(
  texto:
      'Próxima cita: ${c.asunto}. El ${_fechaHablada(c.fecha)} '
      'a las ${_horaHablada(_clock(c.fecha))}.',
  child: Card(
    child: ListTile(
      leading: const Icon(Icons.calendar_month),
      title: Text(c.asunto),
      subtitle: Text(
        '${c.fecha.day}/${c.fecha.month}/${c.fecha.year} · ${_clock(c.fecha)}',
      ),
    ),
  ),
))
```

`texto` es el guion para el lector; `child` es la tarjeta que ve la persona. El widget no crea el contenido de la frase: la pantalla se lo entrega listo.

## Paso 5: `GestoAccesible` detecta la cantidad de toques

Cada tarjeta tiene su propio contador. Al crearse, el widget solicita preparar el servicio de lectura. Luego `Listener` llama a `_up()` cada vez que se levanta el dedo:

```dart
@override
void initState() {
  super.initState();
  ServicioLecturaVelia.instancia.preparar();
}

void _up(PointerEvent event) {
  _taps++;
  _timer?.cancel();

  if (_taps == 3) {
    _taps = 0;
    ServicioLecturaVelia.instancia.detener();
    return;
  }

  if (_taps == 2) {
    ServicioLecturaVelia.instancia.leer(widget.texto);
    _timer = Timer(const Duration(milliseconds: 700), () => _taps = 0);
    return;
  }

  _timer = Timer(const Duration(milliseconds: 700), () {
    _taps = 0;
    widget.onSingleTap?.call();
  });
}
```

El primer toque pone en marcha un reloj de 700 ms. Si llega el segundo toque a tiempo, el detector cancela el reloj anterior y pide leer. Si llega un tercero antes de que venza la nueva espera, pide detener. Si el primer toque queda solo, ejecuta `onSingleTap`, cuando se haya proporcionado.

En el `build()` del widget, el detector recibe los eventos mediante `Listener`; el contenido visual hijo ignora esos eventos para evitar procesar el mismo toque dos veces:

```dart
Listener(
  behavior: HitTestBehavior.opaque,
  onPointerUp: _up,
  child: IgnorePointer(child: widget.child),
)
```

Como cada tarjeta tiene su propio contador, los dos o tres toques deben hacerse en la misma tarjeta o botón. Al destruirse el widget, se cancela el reloj que estuviera esperando:

```dart
@override
void dispose() {
  _timer?.cancel();
  super.dispose();
}
```

## Paso 6: El servicio convierte la frase en voz

El método `_up()` llama a `ServicioLecturaVelia.instancia.leer(widget.texto)`. El servicio de `lib/servicios/servicio_lectura_velia.dart` prepara y controla el motor `FlutterTts`:

```dart
class ServicioLecturaVelia {
  ServicioLecturaVelia._();
  static final instancia = ServicioLecturaVelia._();
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;

  Future<void> preparar() => _prepare();

  Future<void> _prepare() async {
    if (_ready) return;
    await _tts.setLanguage('es-MX');
    await _tts.setSpeechRate(0.43);
    await _tts.setPitch(1.0);
    _ready = true;
  }

  Future<void> leer(String texto) async {
    await _prepare();
    await _tts.stop();
    await _tts.speak(texto);
  }

  Future<void> detener() => _tts.stop();
}
```

`instancia` es un servicio compartido por todas las tarjetas, como un solo altavoz para toda Velia. `_prepare()` configura español de México, velocidad `0.43` y tono `1.0`; `_ready` recuerda que la configuración ya se hizo. `leer()` se asegura de que el motor esté listo, detiene una frase anterior y solicita pronunciar la nueva. `detener()` solicita parar la voz.

El audio lo genera el servicio de texto a voz disponible en el teléfono. Velia aporta la frase y los parámetros de voz; el motor instalado produce el sonido.

## Paso 7: Qué pasa con el botón “Estoy bien”

El botón activo también usa `GestoAccesible`, pero incluye una acción para el toque sencillo:

```dart
GestoAccesible(
  texto: 'Estoy bien. Toca para avisar a tu familia.',
  onSingleTap: () => _checkin(active.first),
  child: SizedBox(
    // Contenido visual del botón...
  ),
)
```

Dos toques rápidos leen “Estoy bien. Toca para avisar a tu familia.” Un toque seguido de la espera de 700 ms ejecuta `_checkin()`. Esa función confirma el bienestar y no forma parte de la voz:

```dart
Future<void> _checkin(HorarioBienestar h) async {
  setState(() => _sending = true);
  try {
    final premio = await _service.registrarEstoyBien(widget.adulto.id, h.id);
    _streak = (premio['racha'] as int?) ?? _streak;
    final frase = await _service.obtenerFraseBonitaDelDia(widget.adulto.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _DialogoPremio(
        nombre: widget.adulto.nombre,
        frase: frase,
        racha: (premio['racha'] as int?) ?? 0,
        mostrarRacha: premio['rachaAumento'] == true &&
            (premio['racha'] as int? ?? 0) >= 3,
      ),
    );
    if (mounted) setState(_load);
  } catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar el aviso: $e')),
      );
    }
  } finally {
    if (mounted) setState(() => _sending = false);
  }
}
```

Las tarjetas de rutina y citas no reciben `onSingleTap`, así que un toque sencillo en ellas no realiza una acción. Su uso de lectura es con dos toques rápidos.
