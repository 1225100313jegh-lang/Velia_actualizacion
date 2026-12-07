import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_options.dart';
import '../datos/frases_bonitas.dart';
import '../modelos/modelos_velia.dart';

class CuentaVelia {
  const CuentaVelia({
    required this.uid,
    required this.email,
    required this.rol,
    required this.nombre,
    this.telefono = '',
    this.parentesco = '',
    this.adultoId,
  });

  final String uid;
  final String email;
  final String rol;
  final String nombre;
  final String telefono;
  final String parentesco;
  final String? adultoId;

  factory CuentaVelia.fromMap(Map<String, dynamic> data) => CuentaVelia(
        uid: data['id'] as String? ?? '',
        email: data['email'] as String? ?? '',
        rol: data['role'] as String? ?? 'family',
        nombre: data['nombre'] as String? ?? '',
        telefono: data['telefono'] as String? ?? '',
        parentesco: data['parentesco'] as String? ?? '',
        adultoId: data['adult_id'] as String?,
      );
}

class VeliaAuthException implements Exception {
  const VeliaAuthException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class ServicioNubeVelia extends ChangeNotifier {
  ServicioNubeVelia._();
  static final ServicioNubeVelia instancia = ServicioNubeVelia._();

  final _google = GoogleSignIn.instance;
  Future<void>? _inicioGoogle;
  SupabaseClient get _db => Supabase.instance.client;
  User? get usuarioAuth => _db.auth.currentUser;
  CuentaVelia? _cuenta;
  PerfilAdulto? _adultoSeleccionado;
  bool _inicializado = false;
  bool _recuperandoContrasena = false;
  double _escalaTexto = 1.2;
  bool _altoContraste = true;

  bool get inicializado => _inicializado;
  bool get recuperandoContrasena => _recuperandoContrasena;
  double get escalaTexto => _escalaTexto;
  bool get altoContraste => _altoContraste;
  CuentaVelia? get cuenta => _cuenta;
  PerfilAdulto? get adultoSeleccionado => _adultoSeleccionado;
  bool get esAdmin => _cuenta?.rol == 'admin';
  bool get tieneGoogleVinculado =>
      usuarioAuth?.identities
          ?.any((identity) => identity.provider == 'google') ??
      false;
  bool get esFamiliarPrincipal =>
      _cuenta?.rol == 'family' && _adultoSeleccionado?.ownerUid == _cuenta?.uid;

  Future<bool> puedeEditarAdulto(String id) async {
    if (esAdmin) return true;
    final adulto = await obtenerAdulto(id);
    return _cuenta?.rol == 'family' && adulto?.ownerUid == _cuenta?.uid;
  }

  Future<void> inicializar() async {
    _inicializado = true;
    _db.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        _recuperandoContrasena = true;
        notifyListeners();
      }
    });
    await cargarCuentaActual();
  }

  Future<void> enviarEnlaceCambioContrasena(String email) async {
    await _db.auth.resetPasswordForEmail(
      email.trim().toLowerCase(),
      redirectTo: 'velia://reset-password',
    );
  }

  Future<void> actualizarContrasena(String password) async {
    await _db.auth.updateUser(UserAttributes(password: password));
    _recuperandoContrasena = false;
    await cargarCuentaActual();
    notifyListeners();
  }

  Future<CuentaVelia?> cargarCuentaActual() async {
    final uid = usuarioAuth?.id;
    if (uid == null) {
      _cuenta = null;
      _adultoSeleccionado = null;
      notifyListeners();
      return null;
    }
    final data =
        await _db.from('profiles').select().eq('id', uid).maybeSingle();
    if (data == null) {
      _cuenta = null;
      _adultoSeleccionado = null;
      notifyListeners();
      return null;
    }
    _cuenta = CuentaVelia.fromMap(data);
    if (_cuenta!.rol == 'adult') {
      final id = _cuenta!.adultoId;
      _adultoSeleccionado = id == null ? null : await obtenerAdulto(id);
    } else {
      final adultos = await listarAdultosDeCuenta(uid);
      _adultoSeleccionado = adultos.isEmpty ? null : adultos.first;
    }
    if (_adultoSeleccionado != null) {
      await _cargarAccesibilidadLocal(_adultoSeleccionado!.id);
    }
    notifyListeners();
    return _cuenta;
  }

  Future<CuentaVelia> registrarFamiliar({
    required String email,
    required String contrasena,
    required String nombre,
    String telefono = '',
    String parentesco = '',
    String? codigoInvitacion,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final response = await _db.auth.signUp(
      email: normalizedEmail,
      password: contrasena,
      data: {'nombre': nombre.trim()},
    );
    final user = response.user;
    if (user == null) {
      throw const VeliaAuthException(
          'signup-failed', 'No se pudo crear la cuenta.');
    }
    if (response.session == null) {
      throw const VeliaAuthException(
        'email-confirmation-required',
        'Supabase envió un correo de confirmación. Confírmalo y vuelve a iniciar sesión.',
      );
    }
    final row = {
      'id': user.id,
      'email': normalizedEmail,
      'role': 'family',
      'nombre': nombre.trim(),
      'telefono': telefono.trim(),
      'parentesco': parentesco.trim(),
    };
    await _db.from('profiles').upsert(row);
    _cuenta = CuentaVelia.fromMap(row);
    _adultoSeleccionado = null;
    if (codigoInvitacion != null && codigoInvitacion.trim().isNotEmpty) {
      await aceptarInvitacion(codigoInvitacion.trim());
    }
    notifyListeners();
    return _cuenta!;
  }

  Future<CuentaVelia> registrarFamiliarConGoogle({
    String telefono = '',
    String parentesco = '',
    String? codigoInvitacion,
  }) async {
    final user = await _autenticarConGoogle();
    final existing =
        await _db.from('profiles').select('id').eq('id', user.id).maybeSingle();
    if (existing != null) {
      throw const VeliaAuthException('account-exists',
          'Esta cuenta de Google ya está registrada. Inicia sesión.');
    }
    final row = {
      'id': user.id,
      'email': user.email ?? '',
      'role': 'family',
      'nombre':
          user.userMetadata?['full_name'] ?? user.userMetadata?['name'] ?? '',
      'telefono': telefono.trim(),
      'parentesco': parentesco.trim(),
    };
    await _db.from('profiles').insert(row);
    _cuenta = CuentaVelia.fromMap(row);
    _adultoSeleccionado = null;
    if (codigoInvitacion != null && codigoInvitacion.trim().isNotEmpty) {
      await aceptarInvitacion(codigoInvitacion.trim());
    }
    notifyListeners();
    return _cuenta!;
  }

  Future<CuentaVelia> iniciarSesionGoogle() async {
    await _autenticarConGoogle();
    final account = await cargarCuentaActual();
    if (account == null ||
        (account.rol != 'family' && account.rol != 'admin')) {
      await _db.auth.signOut();
      throw const VeliaAuthException('unknown-account',
          'No hay una cuenta familiar de Velia registrada con este Google.');
    }
    return account;
  }

  Future<void> vincularGoogleActual() async {
    if (_cuenta?.rol != 'family') {
      throw const VeliaAuthException(
          'wrong-role', 'Inicia sesión con una cuenta familiar primero.');
    }
    final (idToken, accessToken) = await _googleTokens();
    await _db.auth.linkIdentityWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );
    notifyListeners();
  }

  Future<User> _autenticarConGoogle() async {
    final (idToken, accessToken) = await _googleTokens();
    await _db.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );
    final user = usuarioAuth;
    if (user == null)
      throw const VeliaAuthException(
          'google-failed', 'Google no inició la sesión.');
    return user;
  }

  Future<(String, String)> _googleTokens() async {
    const webClientId = SupabaseOptionsVelia.googleWebClientId;
    if (webClientId.isEmpty && !kIsWeb) {
      throw const VeliaAuthException('missing-google-client',
          'Falta configurar GOOGLE_WEB_CLIENT_ID al compilar la app.');
    }
    if (kIsWeb) {
      await _db.auth.signInWithOAuth(OAuthProvider.google);
      throw const VeliaAuthException(
          'oauth-redirect', 'Completa el acceso desde la ventana de Google.');
    }
    try {
      _inicioGoogle ??= _google.initialize(serverClientId: webClientId);
      await _inicioGoogle;
      final account = await _google.authenticate();
      const scopes = ['email', 'profile'];
      final authorization =
          await account.authorizationClient.authorizationForScopes(scopes) ??
              await account.authorizationClient.authorizeScopes(scopes);
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const VeliaAuthException(
            'missing-id-token', 'Google no devolvió el token de acceso.');
      }
      return (idToken, authorization.accessToken);
    } on GoogleSignInException catch (error) {
      throw VeliaAuthException(
        'google-sign-in-failed',
        'Google no pudo completar el acceso. Si elegiste una cuenta, verifica '
            'que OAuth tenga registrado mx.velia.app, la SHA-1 de firma actual '
            'y el Client ID web de Velia. (${error.code})',
      );
    }
  }

  Future<CuentaVelia> iniciarSesionFamiliar({
    required String email,
    required String contrasena,
  }) async {
    await _db.auth.signInWithPassword(
      email: email.trim().toLowerCase(),
      password: contrasena,
    );
    final account = await cargarCuentaActual();
    if (account == null ||
        (account.rol != 'family' && account.rol != 'admin')) {
      await _db.auth.signOut();
      throw const VeliaAuthException(
          'wrong-role', 'Esta cuenta no corresponde al familiar.');
    }
    return account;
  }

  Future<CuentaVelia> iniciarSesionAdulto(String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const VeliaAuthException(
          'invalid-pin', 'El PIN debe tener 6 dígitos.');
    }
    await _db.auth
        .signInWithPassword(email: _correoInternoAdulto(pin), password: pin);
    final account = await cargarCuentaActual();
    if (account == null ||
        account.rol != 'adult' ||
        _adultoSeleccionado == null) {
      await _db.auth.signOut();
      throw const VeliaAuthException(
          'invalid-pin', 'No se encontró el perfil de adulto.');
    }
    if (_adultoSeleccionado!.adultUid != account.uid ||
        _adultoSeleccionado!.estado != 'active') {
      await _db.auth.signOut();
      _cuenta = null;
      _adultoSeleccionado = null;
      throw const VeliaAuthException(
          'invalid-pin', 'El PIN ya no está activo.');
    }
    return account;
  }

  Future<PerfilAdulto> crearAdulto({
    required String nombre,
    required Map<String, dynamic> consentimientoDatosSalud,
    DateTime? fechaNacimiento,
    List<String> padecimientos = const [],
    List<String> alergias = const [],
    List<ContactoEmergencia> contactos = const [],
  }) async {
    final principal = _cuenta;
    if (principal == null || (principal.rol != 'family' && !esAdmin)) {
      throw StateError(
          'Inicia sesión con una cuenta familiar para agregar un adulto.');
    }
    final result = await _db.functions.invoke('provision-adult', body: {
      'action': 'create',
      'nombre': nombre.trim(),
      'consentimientoDatosSalud': consentimientoDatosSalud,
      'fechaNacimiento': fechaNacimiento?.toIso8601String(),
      'padecimientos': padecimientos,
      'alergias': alergias,
      'contactos': contactos.map((c) => c.toMap()).toList(),
      'phrases': frasesBonitasVelia,
    });
    final data = Map<String, dynamic>.from(result.data as Map);
    final recibido = PerfilAdulto.fromMap(
        data['id'] as String, data['profile'] as Map<String, dynamic>);
    final perfil = PerfilAdulto(
      id: recibido.id,
      nombre: recibido.nombre,
      fechaNacimiento: recibido.fechaNacimiento,
      padecimientos: recibido.padecimientos,
      alergias: recibido.alergias,
      contactos: recibido.contactos,
      estado: recibido.estado,
      ownerUid: recibido.ownerUid,
      adultUid: recibido.adultUid,
      consentimientoDatosSalud:
          recibido.consentimientoDatosSalud ?? consentimientoDatosSalud,
    );
    if (!perfil.tieneConsentimientoDatosSalud) {
      throw StateError(
          'No se pudo guardar el consentimiento del perfil. Inténtalo de nuevo.');
    }
    await _db.from('adults').update({
      'profile':
          perfil.toMap(ownerUid: perfil.ownerUid, adultUid: perfil.adultUid),
    }).eq('id', perfil.id);
    _adultoSeleccionado = perfil;
    notifyListeners();
    return perfil;
  }

  Future<String> consultarPin(String adultoId) async {
    final data = await _getData(adultoId, 'private', 'credentials');
    final pin = data?['pin'] as String?;
    if (pin == null) throw StateError('El PIN no está disponible.');
    return pin;
  }

  Future<String> restablecerPin(String adultoId) async {
    final result = await _db.functions.invoke('provision-adult', body: {
      'action': 'reset-pin',
      'adultId': adultoId,
    });
    final data = Map<String, dynamic>.from(result.data as Map);
    return data['pin'] as String;
  }

  Future<List<PerfilAdulto>> listarAdultosDeCuenta(String uid) async {
    final links =
        await _db.from('adult_links').select('adult_id').eq('user_id', uid);
    final results = <PerfilAdulto>[];
    for (final row in links) {
      final adult = await obtenerAdulto(row['adult_id'] as String);
      if (adult != null && adult.estado == 'active') results.add(adult);
    }
    results.sort((a, b) => a.nombre.compareTo(b.nombre));
    return results;
  }

  Future<List<PerfilAdulto>> listarTodosLosAdultos() async {
    if (!esAdmin) throw StateError('Acceso solo para administración.');
    final rows = await _db.from('adults').select();
    return rows.map((row) => _adultFromRow(row)).toList();
  }

  Future<PerfilAdulto?> obtenerAdulto(String id) async {
    final row = await _db.from('adults').select().eq('id', id).maybeSingle();
    return row == null ? null : _adultFromRow(row);
  }

  PerfilAdulto _adultFromRow(Map<String, dynamic> row) {
    final data = Map<String, dynamic>.from(row['profile'] as Map? ?? const {});
    data.addAll({
      'ownerUid': row['owner_uid'],
      'adultUid': row['adult_uid'],
      'status': row['status'],
    });
    return PerfilAdulto.fromMap(row['id'] as String, data);
  }

  Future<void> seleccionarAdulto(String id) async {
    final profile = await obtenerAdulto(id);
    if (profile == null) throw StateError('No se encontró el perfil.');
    _adultoSeleccionado = profile;
    await _cargarAccesibilidadLocal(id);
    notifyListeners();
  }

  Future<String> crearInvitacion(String adultoId) async {
    if (!await puedeEditarAdulto(adultoId)) {
      throw StateError('Solo el familiar principal puede invitar a otros.');
    }
    final code = _generarToken();
    await _db.from('invitations').insert({
      'code': code,
      'adult_id': adultoId,
      'owner_uid': _cuenta!.uid,
      'expires_at': DateTime.now()
          .add(const Duration(hours: 24))
          .toUtc()
          .toIso8601String(),
    });
    return code;
  }

  Future<void> aceptarInvitacion(String code) async {
    if (usuarioAuth == null || _cuenta?.rol != 'family') {
      throw StateError(
          'Inicia sesión con la cuenta familiar que recibirá la invitación.');
    }
    await _db.rpc('redeem_velia_invitation', params: {'p_code': code});
    await cargarCuentaActual();
  }

  Future<void> desvincularFamiliar(String adultoId, String familiarUid) async {
    final adult = await obtenerAdulto(adultoId);
    if (!esAdmin && (adult == null || adult.ownerUid != _cuenta?.uid)) {
      throw StateError('Solo el familiar principal puede quitar accesos.');
    }
    await _db
        .from('adult_links')
        .delete()
        .eq('user_id', familiarUid)
        .eq('adult_id', adultoId);
    await _deleteData(adultoId, 'members', familiarUid);
  }

  Future<List<Map<String, dynamic>>> listarFamiliaresVinculados(
      String adultoId) async {
    final adult = await obtenerAdulto(adultoId);
    if (!esAdmin && (adult == null || adult.ownerUid != _cuenta?.uid)) {
      throw StateError('Solo el familiar principal puede administrar accesos.');
    }
    final rows = await _readData(adultoId, 'members');
    return rows
        .map(
            (row) => {'uid': row['id'], ...row['data'] as Map<String, dynamic>})
        .toList();
  }

  Future<void> guardarAdulto(PerfilAdulto perfil) async {
    if (!await puedeEditarAdulto(perfil.id)) {
      throw StateError('Solo el familiar principal puede editar este perfil.');
    }
    await _db.from('adults').update({
      'profile':
          perfil.toMap(ownerUid: perfil.ownerUid, adultUid: perfil.adultUid)
    }).eq('id', perfil.id);
    _adultoSeleccionado = perfil;
    notifyListeners();
  }

  Future<void> archivarAdulto(String adultoId) async {
    if (!esAdmin) throw StateError('Acceso solo para administración.');
    await _db.from('adults').update({
      'status': 'archived',
      'archived_at': DateTime.now().toUtc().toIso8601String()
    }).eq('id', adultoId);
  }

  Future<void> _exigirConsentimientoDatosSalud(String adultoId) async {
    final perfil = await obtenerAdulto(adultoId);
    if (perfil == null || !perfil.tieneConsentimientoDatosSalud) {
      throw StateError(
        'Antes de registrar datos de salud, el familiar responsable debe editar el perfil del adulto y aceptar el consentimiento expreso.',
      );
    }
  }

  Future<void> restaurarAdulto(String adultoId) async {
    if (!esAdmin) throw StateError('Acceso solo para administración.');
    await _db
        .from('adults')
        .update({'status': 'active', 'archived_at': null}).eq('id', adultoId);
  }

  Future<List<Map<String, dynamic>>> _readData(
      String adultId, String collection) async {
    final rows = await _db
        .from('adult_data')
        .select('item_id,data')
        .eq('adult_id', adultId)
        .eq('collection', collection);
    return rows
        .map((row) => {
              'id': row['item_id'],
              'data': Map<String, dynamic>.from(row['data'] as Map? ?? const {})
            })
        .toList();
  }

  Future<Map<String, dynamic>?> _getData(
      String adultId, String collection, String id) async {
    final row = await _db
        .from('adult_data')
        .select('data')
        .eq('adult_id', adultId)
        .eq('collection', collection)
        .eq('item_id', id)
        .maybeSingle();
    return row == null
        ? null
        : Map<String, dynamic>.from(row['data'] as Map? ?? const {});
  }

  Future<void> _putData(String adultId, String collection, String id,
      Map<String, dynamic> data) async {
    await _db.from('adult_data').upsert({
      'adult_id': adultId,
      'collection': collection,
      'item_id': id,
      'data': data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'adult_id,collection,item_id');
  }

  Future<void> _insertData(String adultId, String collection, String id,
      Map<String, dynamic> data) async {
    await _db.from('adult_data').insert({
      'adult_id': adultId,
      'collection': collection,
      'item_id': id,
      'data': data
    });
  }

  Future<void> _deleteData(String adultId, String collection, String id) async {
    await _db
        .from('adult_data')
        .delete()
        .eq('adult_id', adultId)
        .eq('collection', collection)
        .eq('item_id', id);
  }

  Stream<List<Map<String, dynamic>>> _watchData(
      String adultId, String collection) {
    late StreamController<List<Map<String, dynamic>>> controller;
    late RealtimeChannel channel;
    Future<void> reload() async {
      try {
        controller.add(await _readData(adultId, collection));
      } catch (error, stack) {
        controller.addError(error, stack);
      }
    }

    controller = StreamController<List<Map<String, dynamic>>>(onListen: () {
      channel = _db.channel(
          'adult-data-$adultId-$collection-${_generarToken().substring(0, 6)}')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'adult_data',
          filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'adult_id',
              value: adultId),
          callback: (_) => reload(),
        )
        ..subscribe();
      reload();
    }, onCancel: () async {
      await channel.unsubscribe();
      await _db.removeChannel(channel);
    });
    return controller.stream;
  }

  Future<List<ElementoRutina>> listarRutina(String adultoId) async =>
      (await _readData(adultoId, 'routine'))
          .map((row) => ElementoRutina.fromMap(
              row['id'] as String, row['data'] as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.nombre.compareTo(b.nombre));

  Stream<List<ElementoRutina>> escucharRutina(String adultoId) =>
      _watchData(adultoId, 'routine').map((rows) => rows
          .map((row) => ElementoRutina.fromMap(
              row['id'] as String, row['data'] as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.nombre.compareTo(b.nombre)));

  Future<void> guardarRutina(String adultoId, ElementoRutina item) async {
    if (!await puedeEditarAdulto(adultoId))
      throw StateError('Sin permiso de edición.');
    await _putData(adultoId, 'routine', item.id, item.toMap());
    try {
      await registrarHistorial(adultoId, 'rutina', 'Se guardó ${item.nombre}');
    } catch (error) {
      debugPrint('Rutina guardada; no se pudo registrar el historial: $error');
    }
  }

  Future<void> eliminarRutina(String adultoId, String id) async {
    if (!await puedeEditarAdulto(adultoId))
      throw StateError('Sin permiso de edición.');
    await _deleteData(adultoId, 'routine', id);
  }

  Future<List<CitaVelia>> listarCitas(String adultoId) async =>
      (await _readData(adultoId, 'appointments'))
          .map((row) => CitaVelia.fromMap(
              row['id'] as String, row['data'] as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.fecha.compareTo(b.fecha));

  Stream<List<CitaVelia>> escucharCitas(String adultoId) =>
      _watchData(adultoId, 'appointments').map((rows) => rows
          .map((row) => CitaVelia.fromMap(
              row['id'] as String, row['data'] as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.fecha.compareTo(b.fecha)));

  Future<void> guardarCita(String adultoId, CitaVelia cita) async {
    if (!await puedeEditarAdulto(adultoId))
      throw StateError('Sin permiso de edición.');
    await _putData(adultoId, 'appointments', cita.id, cita.toMap());
    try {
      await registrarHistorial(adultoId, 'cita', 'Se guardó ${cita.asunto}');
    } catch (error) {
      debugPrint('Cita guardada; no se pudo registrar el historial: $error');
    }
  }

  Future<void> eliminarCita(String adultoId, String id) async {
    if (!await puedeEditarAdulto(adultoId))
      throw StateError('Sin permiso de edición.');
    await _deleteData(adultoId, 'appointments', id);
  }

  Future<List<HorarioBienestar>> listarHorariosBienestar(
          String adultoId) async =>
      (await _readData(adultoId, 'checkInSchedules'))
          .map((row) => HorarioBienestar.fromMap(
              row['id'] as String, row['data'] as Map<String, dynamic>))
          .toList();

  Future<void> guardarHorarioBienestar(
      String adultoId, HorarioBienestar horario) async {
    await _exigirConsentimientoDatosSalud(adultoId);
    if (!await puedeEditarAdulto(adultoId))
      throw StateError('Sin permiso de edición.');
    await _putData(adultoId, 'checkInSchedules', horario.id, horario.toMap());
  }

  Future<Map<String, dynamic>> registrarEstoyBien(
      String adultoId, String horarioId) async {
    if (_cuenta?.rol != 'adult')
      throw StateError('Solo el adulto puede confirmar su bienestar.');
    await _exigirConsentimientoDatosSalud(adultoId);
    final result = await _db.rpc('register_velia_checkin', params: {
      'p_adult_id': adultoId,
      'p_schedule_id': horarioId,
      'p_date_key': _dateKey(DateTime.now()),
      'p_weekday': DateTime.now().weekday,
      'p_now': DateTime.now().toUtc().toIso8601String(),
    });
    return Map<String, dynamic>.from(result as Map);
  }

  Future<int> consultarRacha(String adultoId) async {
    final data = await _getData(adultoId, 'checkInState', 'progress');
    return (data?['streak'] as num?)?.toInt() ?? 0;
  }

  Future<String> obtenerFraseBonitaDelDia(String adultoId) async {
    final dateKey = _dateKey(DateTime.now());
    final existing = await _getData(adultoId, 'rewards', 'dailyPhrase');
    if (existing?['dateKey'] == dateKey && existing?['phrase'] is String)
      return existing!['phrase'] as String;
    final phrases = await _readData(adultoId, 'phrases');
    if (phrases.isEmpty)
      return 'Me alegra que hoy hayas avisado que estás bien.';
    final used = List<String>.from(existing?['usedIds'] ?? const <String>[]);
    var available = phrases.where((row) => !used.contains(row['id'])).toList();
    final nextUsed = available.isEmpty ? <String>[] : used;
    if (available.isEmpty) available = phrases;
    final selected = available[Random.secure().nextInt(available.length)];
    nextUsed.add(selected['id'] as String);
    final text =
        (selected['data'] as Map<String, dynamic>)['texto'] as String? ??
            'Gracias por compartir este momento.';
    await _putData(adultoId, 'rewards', 'dailyPhrase', {
      'dateKey': dateKey,
      'phraseId': selected['id'],
      'phrase': text,
      'usedIds': nextUsed
    });
    return text;
  }

  Future<void> sincronizarAlertasBienestar(String adultoId) async {
    if (_cuenta?.rol != 'family' && !esAdmin) return;
    await _exigirConsentimientoDatosSalud(adultoId);
    final now = DateTime.now();
    final dateKey = _dateKey(now);
    final schedules = await listarHorariosBienestar(adultoId);
    for (final schedule
        in schedules.where((s) => s.activo && s.dias.contains(now.weekday))) {
      final parts = schedule.horaEsperada.split(':');
      final expected = DateTime(now.year, now.month, now.day,
          int.parse(parts[0]), int.parse(parts[1]));
      if (await _getData(adultoId, 'checkIns', '${schedule.id}_$dateKey') !=
          null) continue;
      for (final minutes in [5, 10]) {
        final due = expected.add(Duration(minutes: minutes));
        if (now.isBefore(due)) continue;
        final id = '${schedule.id}_${dateKey}_$minutes';
        await _putData(adultoId, 'history', 'retraso_$id', {
          'tipo': minutes == 5 ? 'alerta_media' : 'alerta_grave',
          'detalle': minutes == 5
              ? 'Aviso Estoy bien pendiente desde hace 5 minutos.'
              : 'Aviso Estoy bien pendiente desde hace 10 minutos. Verifica personalmente cómo se encuentra.',
          'fecha': due.toUtc().toIso8601String(),
          'createdBy': usuarioAuth?.id,
        });
      }
    }
  }

  Future<void> registrarEventoEmergencia(String adultoId) => registrarHistorial(
      adultoId, 'emergencia', 'Se activó el botón de emergencia');

  Future<void> registrarHistorial(
      String adultoId, String tipo, String detalle) async {
    await _insertData(adultoId, 'history', _generarId(), {
      'tipo': tipo,
      'detalle': detalle,
      'fecha': DateTime.now().toUtc().toIso8601String(),
      'createdBy': usuarioAuth?.id,
    });
  }

  Future<List<Map<String, dynamic>>> listarHistorial(String adultoId) async {
    final rows = await _readData(adultoId, 'history');
    rows.sort((a, b) => (b['data']['fecha'] as String? ?? '')
        .compareTo(a['data']['fecha'] as String? ?? ''));
    return rows
        .take(500)
        .map((row) => {'id': row['id'], ...row['data'] as Map<String, dynamic>})
        .toList();
  }

  Stream<List<Map<String, dynamic>>> escucharHistorial(String adultoId) =>
      _watchData(adultoId, 'history').map((rows) {
        rows.sort((a, b) => ((b['data'] as Map)['fecha'] as String? ?? '')
            .compareTo(((a['data'] as Map)['fecha'] as String? ?? '')));
        return rows
            .take(500)
            .map((row) =>
                {'id': row['id'], ...row['data'] as Map<String, dynamic>})
            .toList();
      });

  Stream<(List<ElementoRutina>, List<CitaVelia>, List<Map<String, dynamic>>)>
      escucharResumen(String adultoId) {
    late final StreamController<
            (List<ElementoRutina>, List<CitaVelia>, List<Map<String, dynamic>>)>
        controller;
    StreamSubscription<List<ElementoRutina>>? routineSub;
    StreamSubscription<List<CitaVelia>>? appointmentSub;
    StreamSubscription<List<Map<String, dynamic>>>? historySub;
    List<ElementoRutina>? routine;
    List<CitaVelia>? appointments;
    List<Map<String, dynamic>>? history;
    void publish() {
      if (routine != null && appointments != null && history != null)
        controller.add((routine!, appointments!, history!));
    }

    controller = StreamController(onListen: () {
      routineSub = escucharRutina(adultoId).listen((v) {
        routine = v;
        publish();
      }, onError: controller.addError);
      appointmentSub = escucharCitas(adultoId).listen((v) {
        appointments = v;
        publish();
      }, onError: controller.addError);
      historySub = escucharHistorial(adultoId).listen((v) {
        history = v;
        publish();
      }, onError: controller.addError);
    }, onCancel: () async {
      await routineSub?.cancel();
      await appointmentSub?.cancel();
      await historySub?.cancel();
    });
    return controller.stream;
  }

  Stream<(List<HorarioBienestar>, List<ElementoRutina>, List<CitaVelia>)>
      escucharDatosAdulto(String adultoId) {
    late final StreamController<
            (List<HorarioBienestar>, List<ElementoRutina>, List<CitaVelia>)>
        controller;
    StreamSubscription<List<Map<String, dynamic>>>? scheduleSub;
    StreamSubscription<List<ElementoRutina>>? routineSub;
    StreamSubscription<List<CitaVelia>>? appointmentSub;
    List<HorarioBienestar>? schedules;
    List<ElementoRutina>? routine;
    List<CitaVelia>? appointments;
    void publish() {
      if (schedules != null && routine != null && appointments != null)
        controller.add((schedules!, routine!, appointments!));
    }

    controller = StreamController(onListen: () {
      scheduleSub = _watchData(adultoId, 'checkInSchedules').listen((rows) {
        schedules = rows
            .map((r) => HorarioBienestar.fromMap(
                r['id'] as String, r['data'] as Map<String, dynamic>))
            .toList();
        publish();
      }, onError: controller.addError);
      routineSub = escucharRutina(adultoId).listen((v) {
        routine = v;
        publish();
      }, onError: controller.addError);
      appointmentSub = escucharCitas(adultoId).listen((v) {
        appointments = v;
        publish();
      }, onError: controller.addError);
    }, onCancel: () async {
      await scheduleSub?.cancel();
      await routineSub?.cancel();
      await appointmentSub?.cancel();
    });
    return controller.stream;
  }

  Future<void> guardarAccesibilidad(String adultoId,
      {double? escala, bool? altoContraste}) async {
    if (!await puedeEditarAdulto(adultoId) && _cuenta?.rol != 'adult')
      throw StateError('La cuenta invitada solo puede consultar.');
    final data = await _getData(adultoId, 'accessibility', 'settings') ??
        <String, dynamic>{};
    if (escala != null) data['escalaTexto'] = escala;
    if (altoContraste != null) data['altoContraste'] = altoContraste;
    data['updatedBy'] = usuarioAuth?.id;
    await _putData(adultoId, 'accessibility', 'settings', data);
    if (escala != null) _escalaTexto = escala;
    if (altoContraste != null) _altoContraste = altoContraste;
    notifyListeners();
  }

  Future<Map<String, dynamic>> cargarAccesibilidad(String adultoId) async {
    final data = await _getData(adultoId, 'accessibility', 'settings') ??
        {'escalaTexto': 1.2, 'altoContraste': true};
    _escalaTexto = (data['escalaTexto'] as num?)?.toDouble() ?? 1.2;
    _altoContraste = data['altoContraste'] as bool? ?? true;
    notifyListeners();
    return data;
  }

  Future<void> _cargarAccesibilidadLocal(String adultoId) async {
    final data = await _getData(adultoId, 'accessibility', 'settings') ??
        const <String, dynamic>{};
    _escalaTexto = (data['escalaTexto'] as num?)?.toDouble() ?? 1.2;
    _altoContraste = data['altoContraste'] as bool? ?? true;
  }

  Future<void> cerrarSesion() async {
    await _db.auth.signOut();
    _cuenta = null;
    _adultoSeleccionado = null;
    notifyListeners();
  }

  String _correoInternoAdulto(String pin) => 'adulto.$pin@velia.app';
  String _dateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  String _generarToken() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return List.generate(24, (_) => chars[random.nextInt(chars.length)]).join();
  }

  String _generarId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_generarToken().substring(0, 8)}';
}
