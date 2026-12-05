import 'package:flutter/material.dart';
import '../servicios/servicio_nube_velia.dart';
import '../tema/colores.dart';
import 'pantalla_principal_nube.dart';
import 'pantalla_registro_familiar.dart';

class PantallaInicioSesion extends StatefulWidget {
  const PantallaInicioSesion({super.key});

  @override
  State<PantallaInicioSesion> createState() => _PantallaInicioSesionState();
}

class _PantallaInicioSesionState extends State<PantallaInicioSesion> {
  final _email = TextEditingController();
  final _contrasena = TextEditingController();
  final _pin = TextEditingController();
  bool _esAdulto = false;
  bool _ocultar = true;
  bool _cargando = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _contrasena.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _ingresar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final servicio = ServicioNubeVelia.instancia;
      if (_esAdulto) {
        await servicio.iniciarSesionAdulto(_pin.text.trim());
      } else {
        await servicio.iniciarSesionFamiliar(
            email: _email.text, contrasena: _contrasena.text);
      }
      if (!mounted) return;
      Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => const PantallaPrincipalNube()));
    } on VeliaAuthException catch (e) {
      if (mounted) setState(() => _error = _mensajeAuth(e));
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _olvidoContrasena() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error =
          'Escribe tu correo para enviarte el enlace de recuperación.');
      return;
    }
    try {
      await ServicioNubeVelia.instancia.enviarEnlaceCambioContrasena(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Si el correo está registrado, recibirás un enlace para cambiar la contraseña.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  /// Inicia sesión del familiar con la cuenta de Google vinculada.
  Future<void> _ingresarConGoogle() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await ServicioNubeVelia.instancia.iniciarSesionGoogle();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const PantallaPrincipalNube()),
      );
    } on VeliaAuthException catch (e) {
      if (mounted) setState(() => _error = _mensajeAuth(e));
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  String _mensajeAuth(VeliaAuthException e) => switch (e.code) {
        'invalid-email' => 'Revisa el correo electrónico.',
        'user-not-found' ||
        'wrong-password' ||
        'invalid-credential' =>
          'El correo, la contraseña o el PIN no coinciden.',
        'too-many-requests' =>
          'Hubo muchos intentos. Espera un momento e inténtalo de nuevo.',
        'network-request-failed' => 'Revisa la conexión a internet.',
        'google-sign-in-failed' => e.message,
        'invalid-pin' => e.message,
        _ => e.message,
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: colorNaranja,
                      child: Image.asset(
                        'assets/velia_icon_foreground.png',
                        width: 72,
                        height: 72,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('Velia',
                        style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: colorNaranja)),
                    const Text('Cuidado digital para nuestros mayores',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                            value: false,
                            icon: Icon(Icons.family_restroom),
                            label: Text('Familiar')),
                        ButtonSegment(
                            value: true,
                            icon: Icon(Icons.elderly),
                            label: Text('Adulto')),
                      ],
                      selected: {_esAdulto},
                      onSelectionChanged: (value) =>
                          setState(() => _esAdulto = value.first),
                    ),
                    const SizedBox(height: 20),
                    if (_esAdulto) ...[
                      TextField(
                        controller: _pin,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        obscureText: true,
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          labelText: 'PIN de 6 dígitos',
                          prefixIcon: Icon(Icons.lock_outline),
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                            labelText: 'Correo electrónico',
                            prefixIcon: Icon(Icons.alternate_email),
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _contrasena,
                        obscureText: _ocultar,
                        onSubmitted: (_) => _ingresar(),
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _ocultar
                                ? 'Mostrar contraseña'
                                : 'Ocultar contraseña',
                            onPressed: () =>
                                setState(() => _ocultar = !_ocultar),
                            icon: Icon(_ocultar
                                ? Icons.visibility
                                : Icons.visibility_off),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _cargando ? null : _olvidoContrasena,
                          child: const Text('Olvidé mi contraseña'),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error),
                          textAlign: TextAlign.center),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: FilledButton.icon(
                        onPressed: _cargando ? null : _ingresar,
                        icon: _cargando
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.login),
                        label: Text(_cargando ? 'Ingresando…' : 'Ingresar'),
                      ),
                    ),
                    if (!_esAdulto) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: OutlinedButton.icon(
                          onPressed: _cargando ? null : _ingresarConGoogle,
                          icon: const Icon(Icons.account_circle_outlined),
                          label: const Text('Continuar con Google'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    const PantallaRegistroFamiliar()),
                          ),
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('Crear cuenta familiar'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
