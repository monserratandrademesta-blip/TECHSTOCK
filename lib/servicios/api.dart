import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class Api {
  /// Dirección del backend.
  ///
  /// Por defecto es `10.0.2.2:3001`, que en el emulador de Android apunta al
  /// localhost de la PC (así sigue funcionando para quien corre la API en su
  /// propia computadora). Si la API está en otra máquina (por ejemplo la VM),
  /// NO edites este archivo: pásala al ejecutar la app:
  ///
  ///   flutter run --dart-define=API_BASE_URL=http://10.0.0.96:3001
  ///
  /// `inventario.dart` ya lee esta misma variable, así que ambos quedan
  /// apuntando al mismo servidor con un solo parámetro.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:3001',
  );

  static const Duration _tiempoEspera = Duration(seconds: 15);

  static int? usuarioId;

  static Map<String, String> headers({int? usuarioId}) {
    return {
      'Content-Type': 'application/json',
      if (usuarioId != null) 'x-usuario-id': usuarioId.toString(),
    };
  }

  static Uri _uri(String ruta) => Uri.parse('$baseUrl$ruta');

  /// Ejecuta una petición y convierte las fallas de red en mensajes claros.
  static Future<http.Response> _enviar(
    Future<http.Response> Function() peticion,
  ) async {
    try {
      return await peticion().timeout(_tiempoEspera);
    } on TimeoutException {
      throw Exception(
        'El servidor tardó demasiado en responder. Revisa la conexión con $baseUrl.',
      );
    } on http.ClientException {
      throw Exception(
        'No se pudo conectar con el servidor ($baseUrl). '
        'Verifica que la API esté encendida y que la dirección sea correcta.',
      );
    }
  }

  static dynamic _decodificar(http.Response respuesta) {
    if (respuesta.body.isEmpty) return <String, dynamic>{};

    try {
      return jsonDecode(respuesta.body);
    } on FormatException {
      throw Exception(
        'El servidor devolvió una respuesta no válida (${respuesta.statusCode}).',
      );
    }
  }

  static String _mensaje(dynamic datos, String predeterminado) {
    if (datos is Map && datos['mensaje'] != null) {
      return datos['mensaje'].toString();
    }
    return predeterminado;
  }

  static Future<bool> comprobarConexion() async {
    try {
      final respuesta = await _enviar(() => http.get(_uri('/api/salud')));
      return respuesta.statusCode == 200;
    } catch (e) {
      debugPrint('ERROR DE CONEXION: $e');
      return false;
    }
  }

  static Future<Map<String, dynamic>> login({
    required String correo,
    required String password,
    required String rol,
  }) async {
    final respuesta = await _enviar(
      () => http.post(
        _uri('/api/login'),
        headers: headers(),
        body: jsonEncode({
          'correo': correo,
          'password': password,
          'rol': rol,
        }),
      ),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode == 200) {
      final usuario = Map<String, dynamic>.from(datos['usuario']);
      usuarioId = int.tryParse(usuario['id'].toString());
      return usuario;
    }

    throw Exception(_mensaje(datos, 'No se pudo iniciar sesión'));
  }

  static Future<void> registrar({
    required String nombre,
    required String correo,
    required String password,
  }) async {
    final respuesta = await _enviar(
      () => http.post(
        _uri('/api/registro'),
        headers: headers(),
        body: jsonEncode({
          'nombre': nombre,
          'correo': correo,
          'password': password,
        }),
      ),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode != 201) {
      throw Exception(_mensaje(datos, 'No se pudo crear la cuenta'));
    }
  }

  // --------------------------------------------------------------
  // MÓDULO CLIENTE
  // --------------------------------------------------------------

  static Future<List<Map<String, dynamic>>> obtenerProductosCliente() async {
    final respuesta = await _enviar(
      () => http.get(_uri('/api/cliente/productos'), headers: headers()),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode == 200 && datos is List) {
      return datos.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }

    throw Exception(_mensaje(datos, 'No se pudieron cargar los productos'));
  }

  static Future<Map<String, dynamic>> obtenerCuentaCliente({
    required int usuarioId,
  }) async {
    final respuesta = await _enviar(
      () => http.get(
        _uri('/api/cliente/cuenta'),
        headers: headers(usuarioId: usuarioId),
      ),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode == 200 && datos is Map) {
      return Map<String, dynamic>.from(datos);
    }

    throw Exception(_mensaje(datos, 'No se pudo cargar la cuenta'));
  }

  static Future<List<Map<String, dynamic>>> obtenerPedidosCliente({
    required int usuarioId,
  }) async {
    final respuesta = await _enviar(
      () => http.get(
        _uri('/api/cliente/pedidos'),
        headers: headers(usuarioId: usuarioId),
      ),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode == 200 && datos is List) {
      return datos.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }

    throw Exception(_mensaje(datos, 'No se pudieron cargar los pedidos'));
  }

  /// `productos`: lista de `{ 'producto_id': int, 'cantidad': int }`.
  /// El precio lo calcula el servidor desde MySQL.
  static Future<Map<String, dynamic>> crearPedidoCliente({
    required int usuarioId,
    required String metodoPago,
    required List<Map<String, dynamic>> productos,
  }) async {
    final respuesta = await _enviar(
      () => http.post(
        _uri('/api/cliente/pedidos'),
        headers: headers(usuarioId: usuarioId),
        body: jsonEncode({
          'metodo_pago': metodoPago,
          'productos': productos,
        }),
      ),
    );

    final datos = _decodificar(respuesta);

    if ((respuesta.statusCode == 201 || respuesta.statusCode == 200) &&
        datos is Map) {
      return Map<String, dynamic>.from(datos);
    }

    throw Exception(_mensaje(datos, 'No se pudo registrar el pedido'));
  }

  // --------------------------------------------------------------
  // ADMINISTRACIÓN (sin cambios de comportamiento)
  // --------------------------------------------------------------

  static Future<List<dynamic>> obtenerMovimientos(int usuarioId) async {
    final respuesta = await _enviar(
      () => http.get(
        _uri('/api/movimientos?limite=500'),
        headers: headers(usuarioId: usuarioId),
      ),
    );

    final datos = _decodificar(respuesta);

    if (respuesta.statusCode == 200 && datos is List) {
      return List<dynamic>.from(datos);
    }

    throw Exception('No se pudieron cargar los movimientos');
  }
}
