import 'package:flutter/material.dart';

import 'login.dart';
import 'servicios/api.dart';

const Color azulCliente = Color(0xFF00288E);
const Color fondoCliente = Color(0xFFFAF8FF);

// --------------------------------------------------
// UTILIDADES (privadas de este archivo)
// --------------------------------------------------

int _aEntero(dynamic valor) {
  if (valor is int) return valor;
  if (valor is num) return valor.toInt();
  return int.tryParse(valor?.toString() ?? '') ?? 0;
}

// mysql2 devuelve los DECIMAL como texto ("100.50"), por eso se convierte aquí.
double _aDecimal(dynamic valor) {
  if (valor is num) return valor.toDouble();
  return double.tryParse(valor?.toString() ?? '') ?? 0;
}

String _mensajeError(Object error) =>
    error.toString().replaceFirst('Exception: ', '');

String _dinero(double valor) => '\$${valor.toStringAsFixed(2)}';

String _fechaTexto(DateTime fecha) {
  return '${fecha.day.toString().padLeft(2, '0')}/'
      '${fecha.month.toString().padLeft(2, '0')}/'
      '${fecha.year} '
      '${fecha.hour.toString().padLeft(2, '0')}:'
      '${fecha.minute.toString().padLeft(2, '0')}';
}

// --------------------------------------------------
// MODELOS (se construyen desde el JSON de la API)
// --------------------------------------------------

class ProductoCliente {
  final int id;
  final String sku;
  final String nombre;
  final String detalle;
  final double precio;
  final int stock;
  final String categoria;

  const ProductoCliente({
    required this.id,
    required this.sku,
    required this.nombre,
    required this.detalle,
    required this.precio,
    required this.stock,
    required this.categoria,
  });

  factory ProductoCliente.fromJson(Map<String, dynamic> json) {
    return ProductoCliente(
      id: _aEntero(json['id']),
      sku: json['sku']?.toString() ?? '',
      nombre: json['nombre']?.toString() ?? '',
      detalle: json['detalle']?.toString() ?? '',
      precio: _aDecimal(json['precio']),
      stock: _aEntero(json['existencias']),
      categoria: json['categoria']?.toString() ?? 'Sin categoría',
    );
  }
}

class DetallePedido {
  final int productoId;
  final String sku;
  final String nombre;
  final double precio;
  final int cantidad;

  const DetallePedido({
    required this.productoId,
    required this.sku,
    required this.nombre,
    required this.precio,
    required this.cantidad,
  });

  double get subtotal => precio * cantidad;

  factory DetallePedido.fromJson(Map<String, dynamic> json) {
    return DetallePedido(
      productoId: _aEntero(json['producto_id']),
      sku: json['sku']?.toString() ?? '',
      nombre: json['nombre']?.toString() ?? '',
      precio: _aDecimal(json['precio_unitario']),
      cantidad: _aEntero(json['cantidad']),
    );
  }
}

class PedidoCliente {
  final int id;
  final String folio;
  final List<DetallePedido> productos;
  final String metodoPago;
  final DateTime fecha;
  final String estado;
  final double total;

  const PedidoCliente({
    required this.id,
    required this.folio,
    required this.productos,
    required this.metodoPago,
    required this.fecha,
    required this.estado,
    required this.total,
  });

  factory PedidoCliente.fromJson(Map<String, dynamic> json) {
    final lista = json['productos'];

    return PedidoCliente(
      id: _aEntero(json['id']),
      folio: json['folio']?.toString() ?? '',
      productos: lista is List
          ? lista
              .map((e) => DetallePedido.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList()
          : <DetallePedido>[],
      metodoPago: json['metodo_pago']?.toString() ?? '',
      fecha: DateTime.tryParse(json['fecha']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      estado: json['estado']?.toString() ?? '',
      total: _aDecimal(json['total']),
    );
  }
}

// --------------------------------------------------
// ESTADO COMPARTIDO: CATÁLOGO + CARRITO
// --------------------------------------------------

class ClienteControlador extends ChangeNotifier {
  ClienteControlador({required this.usuarioId});

  final int usuarioId;

  List<ProductoCliente> productos = [];
  bool cargandoCatalogo = false;
  String? errorCatalogo;

  /// producto_id -> cantidad
  final Map<int, int> carrito = {};

  bool _liberado = false;

  @override
  void dispose() {
    _liberado = true;
    super.dispose();
  }

  void _notificar() {
    if (!_liberado) notifyListeners();
  }

  int get cantidadCarrito =>
      carrito.values.fold(0, (suma, cantidad) => suma + cantidad);

  ProductoCliente? buscar(int id) {
    for (final producto in productos) {
      if (producto.id == id) return producto;
    }
    return null;
  }

  double get totalCarrito {
    double suma = 0;

    for (final entrada in carrito.entries) {
      final producto = buscar(entrada.key);
      if (producto != null) suma += producto.precio * entrada.value;
    }

    return suma;
  }

  /// Lee el catálogo real desde MySQL (a través de la API).
  Future<void> cargarCatalogo() async {
    cargandoCatalogo = true;
    errorCatalogo = null;
    _notificar();

    try {
      final datos = await Api.obtenerProductosCliente();
      productos = datos.map(ProductoCliente.fromJson).toList();
      _ajustarCarritoAlCatalogo();
    } catch (e) {
      errorCatalogo = _mensajeError(e);
    }

    cargandoCatalogo = false;
    _notificar();
  }

  // Si las existencias cambiaron, el carrito no debe pasarse de lo disponible.
  void _ajustarCarritoAlCatalogo() {
    for (final id in carrito.keys.toList()) {
      final producto = buscar(id);

      if (producto == null || producto.stock <= 0) {
        carrito.remove(id);
      } else if (carrito[id]! > producto.stock) {
        carrito[id] = producto.stock;
      }
    }
  }

  /// Devuelve un mensaje de error, o null si se pudo agregar.
  String? agregar(ProductoCliente producto) {
    if (producto.stock <= 0) return 'Este producto no tiene existencias.';

    final actual = carrito[producto.id] ?? 0;

    if (actual >= producto.stock) {
      return 'No puedes agregar más unidades que las disponibles.';
    }

    carrito[producto.id] = actual + 1;
    _notificar();
    return null;
  }

  /// Devuelve un mensaje de error, o null si se pudo cambiar.
  String? cambiarCantidad(int productoId, int nuevaCantidad) {
    final producto = buscar(productoId);

    if (producto == null || nuevaCantidad <= 0) {
      carrito.remove(productoId);
    } else if (nuevaCantidad <= producto.stock) {
      carrito[productoId] = nuevaCantidad;
    } else {
      return 'No hay suficientes existencias.';
    }

    _notificar();
    return null;
  }

  void vaciarCarrito() {
    carrito.clear();
    _notificar();
  }
}

// --------------------------------------------------
// WIDGETS AUXILIARES
// --------------------------------------------------

class _Cargando extends StatelessWidget {
  const _Cargando();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _ErrorReintentar extends StatelessWidget {
  final String mensaje;
  final VoidCallback alReintentar;

  const _ErrorReintentar({
    required this.mensaje,
    required this.alReintentar,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 55, color: Colors.black38),
            const SizedBox(height: 12),
            Text(
              mensaje,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: alReintentar,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
              style: FilledButton.styleFrom(backgroundColor: azulCliente),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// INICIO DEL CLIENTE
// --------------------------------------------------

class ClienteScreen extends StatefulWidget {
  final int usuarioId;
  final String nombreCliente;

  const ClienteScreen({
    super.key,
    required this.usuarioId,
    required this.nombreCliente,
  });

  @override
  State<ClienteScreen> createState() => _ClienteScreenState();
}

class _ClienteScreenState extends State<ClienteScreen> {
  late final ClienteControlador controlador;

  @override
  void initState() {
    super.initState();
    Api.usuarioId = widget.usuarioId;
    controlador = ClienteControlador(usuarioId: widget.usuarioId);
    controlador.cargarCatalogo();
  }

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  void cerrarSesion() {
    Api.usuarioId = null;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  void abrirCatalogo() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CatalogoClienteScreen(controlador: controlador),
      ),
    );
  }

  void abrirCarrito() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CarritoClienteScreen(controlador: controlador),
      ),
    );
  }

  void abrirPedidos() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            MisPedidosClienteScreen(usuarioId: widget.usuarioId),
      ),
    );
  }

  void abrirCuenta() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CuentaClienteScreen(
          usuarioId: widget.usuarioId,
          nombreCliente: widget.nombreCliente,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text(
          'TechStock',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          ListenableBuilder(
            listenable: controlador,
            builder: (context, _) {
              final cantidad = controlador.cantidadCarrito;

              return Stack(
                alignment: Alignment.topRight,
                children: [
                  IconButton(
                    tooltip: 'Mi carrito',
                    onPressed: abrirCarrito,
                    icon: const Icon(Icons.shopping_cart_outlined),
                  ),
                  if (cantidad > 0)
                    Positioned(
                      right: 5,
                      top: 5,
                      child: CircleAvatar(
                        radius: 9,
                        backgroundColor: Colors.red,
                        child: Text(
                          '$cantidad',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: cerrarSesion,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¡Hola, ${widget.nombreCliente}!',
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                  color: azulCliente,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Encuentra los productos que necesitas.',
                style: TextStyle(color: Colors.black54, fontSize: 15),
              ),
              const SizedBox(height: 25),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: azulCliente,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.devices_other, color: Colors.white, size: 35),
                    SizedBox(height: 12),
                    Text(
                      'Tecnología para ti',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Explora nuestro catálogo y realiza tu pedido.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 25),
              const Text(
                '¿Qué deseas hacer?',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 15),
              _OpcionCliente(
                icono: Icons.storefront_outlined,
                titulo: 'Ver catálogo',
                descripcion: 'Consulta los productos y existencias.',
                alPresionar: abrirCatalogo,
              ),
              ListenableBuilder(
                listenable: controlador,
                builder: (context, _) {
                  final cantidad = controlador.cantidadCarrito;

                  return _OpcionCliente(
                    icono: Icons.shopping_cart_outlined,
                    titulo: 'Mi carrito',
                    descripcion: 'Consulta los productos que deseas comprar.',
                    alPresionar: abrirCarrito,
                    indicador: cantidad > 0 ? '$cantidad' : null,
                  );
                },
              ),
              _OpcionCliente(
                icono: Icons.receipt_long_outlined,
                titulo: 'Mis pedidos',
                descripcion: 'Consulta el estado de tus compras.',
                alPresionar: abrirPedidos,
              ),
              _OpcionCliente(
                icono: Icons.person_outline,
                titulo: 'Mi cuenta',
                descripcion: 'Consulta tu información de cliente.',
                alPresionar: abrirCuenta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// OPCIONES DEL INICIO
// --------------------------------------------------

class _OpcionCliente extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final String descripcion;
  final VoidCallback alPresionar;
  final String? indicador;

  const _OpcionCliente({
    required this.icono,
    required this.titulo,
    required this.descripcion,
    required this.alPresionar,
    this.indicador,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(14),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFE8F0FF),
          child: Icon(icono, color: azulCliente),
        ),
        title: Text(
          titulo,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(descripcion),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (indicador != null)
              CircleAvatar(
                radius: 11,
                backgroundColor: azulCliente,
                child: Text(
                  indicador!,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward_ios, size: 16),
          ],
        ),
        onTap: alPresionar,
      ),
    );
  }
}

// --------------------------------------------------
// CATÁLOGO
// --------------------------------------------------

class CatalogoClienteScreen extends StatefulWidget {
  final ClienteControlador controlador;

  const CatalogoClienteScreen({super.key, required this.controlador});

  @override
  State<CatalogoClienteScreen> createState() => _CatalogoClienteScreenState();
}

class _CatalogoClienteScreenState extends State<CatalogoClienteScreen> {
  final TextEditingController buscador = TextEditingController();
  String categoria = 'Todos';

  @override
  void dispose() {
    buscador.dispose();
    super.dispose();
  }

  void agregar(ProductoCliente producto) {
    final error = widget.controlador.agregar(producto);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(error ?? '${producto.nombre} agregado al carrito.'),
          duration: const Duration(seconds: 1),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text('Catálogo'),
      ),
      body: ListenableBuilder(
        listenable: widget.controlador,
        builder: (context, _) {
          final c = widget.controlador;

          if (c.cargandoCatalogo && c.productos.isEmpty) {
            return const _Cargando();
          }

          if (c.errorCatalogo != null && c.productos.isEmpty) {
            return _ErrorReintentar(
              mensaje: c.errorCatalogo!,
              alReintentar: c.cargarCatalogo,
            );
          }

          final categorias = <String>[
            'Todos',
            ...c.productos.map((p) => p.categoria).toSet(),
          ];
          final categoriaActiva =
              categorias.contains(categoria) ? categoria : 'Todos';
          final texto = buscador.text.toLowerCase();

          final filtrados = c.productos.where((producto) {
            final coincideTexto = producto.nombre.toLowerCase().contains(texto) ||
                producto.sku.toLowerCase().contains(texto);
            final coincideCategoria =
                categoriaActiva == 'Todos' ||
                producto.categoria == categoriaActiva;

            return coincideTexto && coincideCategoria;
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  controller: buscador,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Buscar producto o SKU',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 45,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: categorias.map((nombre) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(nombre),
                        selected: categoriaActiva == nombre,
                        onSelected: (_) => setState(() => categoria = nombre),
                        selectedColor: const Color(0xFFDCE7FF),
                      ),
                    );
                  }).toList(),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: c.cargarCatalogo,
                  child: filtrados.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 80),
                            Center(child: Text('No se encontraron productos.')),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: filtrados.length,
                          itemBuilder: (context, index) {
                            return _TarjetaProducto(
                              producto: filtrados[index],
                              alAgregar: () => agregar(filtrados[index]),
                            );
                          },
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TarjetaProducto extends StatelessWidget {
  final ProductoCliente producto;
  final VoidCallback alAgregar;

  const _TarjetaProducto({required this.producto, required this.alAgregar});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFE8F0FF),
                  child: Icon(Icons.devices, color: azulCliente),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        producto.nombre,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        producto.sku,
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _dinero(producto.precio),
                  style: const TextStyle(
                    color: azulCliente,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            if (producto.detalle.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                producto.detalle,
                style: const TextStyle(color: Colors.black54),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  producto.stock > 0
                      ? 'Disponibles: ${producto.stock}'
                      : 'Agotado',
                  style: TextStyle(
                    color: producto.stock > 0 ? Colors.green : Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FilledButton.icon(
                  onPressed: producto.stock > 0 ? alAgregar : null,
                  icon: const Icon(Icons.add_shopping_cart, size: 18),
                  label: const Text('Agregar'),
                  style: FilledButton.styleFrom(backgroundColor: azulCliente),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// CARRITO Y CONFIRMACIÓN DE PEDIDO
// --------------------------------------------------

class CarritoClienteScreen extends StatefulWidget {
  final ClienteControlador controlador;

  const CarritoClienteScreen({super.key, required this.controlador});

  @override
  State<CarritoClienteScreen> createState() => _CarritoClienteScreenState();
}

class _CarritoClienteScreenState extends State<CarritoClienteScreen> {
  String metodoPago = 'Pago al recoger';
  bool enviando = false;

  void mostrarMensaje(String mensaje) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  void cambiarCantidad(int productoId, int nuevaCantidad) {
    final error = widget.controlador.cambiarCantidad(productoId, nuevaCantidad);
    if (error != null) mostrarMensaje(error);
  }

  Future<void> confirmarPedido() async {
    final c = widget.controlador;

    if (c.carrito.isEmpty || enviando) return;

    setState(() => enviando = true);

    try {
      // El servidor valida existencias, calcula el total con los precios de
      // MySQL y guarda pedidos + detalle_pedido en una sola transacción.
      final respuesta = await Api.crearPedidoCliente(
        usuarioId: c.usuarioId,
        metodoPago: metodoPago,
        productos: c.carrito.entries
            .map<Map<String, dynamic>>(
              (e) => {'producto_id': e.key, 'cantidad': e.value},
            )
            .toList(),
      );

      final pedido = PedidoCliente.fromJson(
        Map<String, dynamic>.from(respuesta['pedido'] as Map),
      );

      c.vaciarCarrito();
      c.cargarCatalogo(); // las existencias cambiaron en MySQL

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => TicketClienteScreen(pedido: pedido),
        ),
      );
    } catch (e) {
      c.cargarCatalogo(); // por si el rechazo fue por existencias

      if (!mounted) return;

      setState(() => enviando = false);
      mostrarMensaje(_mensajeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text('Mi carrito'),
      ),
      body: ListenableBuilder(
        listenable: widget.controlador,
        builder: (context, _) {
          final c = widget.controlador;
          final entradas = c.carrito.entries.toList();

          if (entradas.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.shopping_cart_outlined,
                    size: 65,
                    color: Colors.black26,
                  ),
                  SizedBox(height: 12),
                  Text('Tu carrito está vacío.', style: TextStyle(fontSize: 17)),
                  SizedBox(height: 5),
                  Text('Agrega productos desde el catálogo.'),
                ],
              ),
            );
          }

          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: entradas.length,
                  itemBuilder: (context, index) {
                    final entrada = entradas[index];
                    final producto = c.buscar(entrada.key);

                    if (producto == null) return const SizedBox.shrink();

                    return Card(
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              producto.nombre,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${_dinero(producto.precio)} por unidad',
                              style: const TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: enviando
                                      ? null
                                      : () => cambiarCantidad(
                                            entrada.key,
                                            entrada.value - 1,
                                          ),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                Text(
                                  '${entrada.value}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                IconButton(
                                  onPressed: enviando
                                      ? null
                                      : () => cambiarCantidad(
                                            entrada.key,
                                            entrada.value + 1,
                                          ),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                                const Spacer(),
                                Text(
                                  _dinero(producto.precio * entrada.value),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: azulCliente,
                                  ),
                                ),
                                IconButton(
                                  onPressed: enviando
                                      ? null
                                      : () => cambiarCantidad(entrada.key, 0),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'Existencias actuales: ${producto.stock}',
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.all(18),
                color: Colors.white,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Método de pago',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Pagar al recoger'),
                      value: 'Pago al recoger',
                      groupValue: metodoPago,
                      onChanged: enviando
                          ? null
                          : (valor) {
                              if (valor != null) {
                                setState(() => metodoPago = valor);
                              }
                            },
                    ),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Pago en línea'),
                      subtitle: const Text(
                        'La pasarela de pago se integrará posteriormente.',
                      ),
                      value: 'Pago en línea',
                      groupValue: metodoPago,
                      onChanged: enviando
                          ? null
                          : (valor) {
                              if (valor != null) {
                                setState(() => metodoPago = valor);
                              }
                            },
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total del pedido',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _dinero(c.totalCarrito),
                          style: const TextStyle(
                            fontSize: 21,
                            color: azulCliente,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: enviando ? null : confirmarPedido,
                        style: FilledButton.styleFrom(
                          backgroundColor: azulCliente,
                          padding: const EdgeInsets.all(15),
                        ),
                        child: enviando
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Confirmar pedido'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// --------------------------------------------------
// TICKET
// --------------------------------------------------

class TicketClienteScreen extends StatelessWidget {
  final PedidoCliente pedido;

  const TicketClienteScreen({super.key, required this.pedido});

  @override
  Widget build(BuildContext context) {
    final pendiente = pedido.estado.toLowerCase().startsWith('pendiente');

    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text('Ticket de pedido'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Icon(
                    Icons.check_circle_outline,
                    color: Colors.green,
                    size: 55,
                  ),
                ),
                const SizedBox(height: 10),
                const Center(
                  child: Text(
                    '¡Pedido registrado!',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: azulCliente,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text('Folio: ${pedido.folio}'),
                Text('Fecha: ${_fechaTexto(pedido.fecha)}'),
                Text('Método de pago: ${pedido.metodoPago}'),
                const SizedBox(height: 10),
                const Divider(),
                const Text(
                  'Productos',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                ...pedido.productos.map(
                  (producto) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '${producto.cantidad} x ${producto.nombre}',
                          ),
                        ),
                        Text(
                          _dinero(producto.subtotal),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      _dinero(pedido.total),
                      style: const TextStyle(
                        color: azulCliente,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F0FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Estado: ${pedido.estado}',
                    style: const TextStyle(
                      color: azulCliente,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (pendiente) ...[
                  const SizedBox(height: 15),
                  const Text(
                    'Este comprobante confirma el registro de tu pedido. '
                    'La compra todavía debe ser confirmada por el administrador.',
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.popUntil(context, (route) => route.isFirst);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: azulCliente,
                    ),
                    child: const Text('Volver al inicio'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// MIS PEDIDOS (lee pedidos + detalle_pedido de MySQL)
// --------------------------------------------------

class MisPedidosClienteScreen extends StatefulWidget {
  final int usuarioId;

  const MisPedidosClienteScreen({super.key, required this.usuarioId});

  @override
  State<MisPedidosClienteScreen> createState() =>
      _MisPedidosClienteScreenState();
}

class _MisPedidosClienteScreenState extends State<MisPedidosClienteScreen> {
  List<PedidoCliente> pedidos = [];
  bool cargando = true;
  String? error;

  @override
  void initState() {
    super.initState();
    cargarPedidos();
  }

  Future<void> cargarPedidos() async {
    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final datos =
          await Api.obtenerPedidosCliente(usuarioId: widget.usuarioId);

      if (!mounted) return;

      setState(() {
        pedidos = datos.map(PedidoCliente.fromJson).toList();
        cargando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = _mensajeError(e);
        cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget contenido;

    if (cargando) {
      contenido = const _Cargando();
    } else if (error != null) {
      contenido = _ErrorReintentar(
        mensaje: error!,
        alReintentar: cargarPedidos,
      );
    } else if (pedidos.isEmpty) {
      contenido = RefreshIndicator(
        onRefresh: cargarPedidos,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Icon(Icons.receipt_long_outlined, size: 60, color: Colors.black26),
            SizedBox(height: 12),
            Center(child: Text('Todavía no tienes pedidos.')),
          ],
        ),
      );
    } else {
      contenido = RefreshIndicator(
        onRefresh: cargarPedidos,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: pedidos.length,
          itemBuilder: (context, index) {
            final pedido = pedidos[index];

            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                contentPadding: const EdgeInsets.all(15),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8F0FF),
                  child: Icon(Icons.receipt_long, color: azulCliente),
                ),
                title: Text(
                  pedido.folio,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${pedido.productos.length} productos\n'
                  '${pedido.estado}',
                ),
                isThreeLine: true,
                trailing: Text(
                  _dinero(pedido.total),
                  style: const TextStyle(
                    color: azulCliente,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => TicketClienteScreen(pedido: pedido),
                    ),
                  );
                },
              ),
            );
          },
        ),
      );
    }

    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text('Mis pedidos'),
      ),
      body: contenido,
    );
  }
}

// --------------------------------------------------
// MI CUENTA (lee usuarios + clientes de MySQL)
// --------------------------------------------------

class CuentaClienteScreen extends StatefulWidget {
  final int usuarioId;
  final String nombreCliente;

  const CuentaClienteScreen({
    super.key,
    required this.usuarioId,
    required this.nombreCliente,
  });

  @override
  State<CuentaClienteScreen> createState() => _CuentaClienteScreenState();
}

class _CuentaClienteScreenState extends State<CuentaClienteScreen> {
  Map<String, dynamic>? cuenta;
  bool cargando = true;
  String? error;

  @override
  void initState() {
    super.initState();
    cargarCuenta();
  }

  Future<void> cargarCuenta() async {
    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final datos = await Api.obtenerCuentaCliente(usuarioId: widget.usuarioId);

      if (!mounted) return;

      setState(() {
        cuenta = datos;
        cargando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = _mensajeError(e);
        cargando = false;
      });
    }
  }

  String _valor(dynamic dato) {
    final texto = dato?.toString().trim() ?? '';
    return texto.isEmpty ? 'Sin registrar' : texto;
  }

  Widget _fila(IconData icono, String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: azulCliente, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  etiqueta,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
                Text(
                  valor,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget contenido;

    if (cargando) {
      contenido = const _Cargando();
    } else if (error != null) {
      contenido = _ErrorReintentar(mensaje: error!, alReintentar: cargarCuenta);
    } else {
      final datos = cuenta ?? <String, dynamic>{};

      contenido = Padding(
        padding: const EdgeInsets.all(20),
        child: Card(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: CircleAvatar(
                    radius: 38,
                    backgroundColor: Color(0xFFE8F0FF),
                    child: Icon(Icons.person, color: azulCliente, size: 42),
                  ),
                ),
                const SizedBox(height: 15),
                Center(
                  child: Text(
                    _valor(datos['nombre'] ?? widget.nombreCliente),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 19,
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                const Divider(),
                _fila(Icons.email_outlined, 'Correo', _valor(datos['correo'])),
                _fila(Icons.phone_outlined, 'Teléfono', _valor(datos['telefono'])),
                _fila(
                  Icons.location_on_outlined,
                  'Dirección',
                  _valor(datos['direccion']),
                ),
                _fila(
                  Icons.receipt_long_outlined,
                  'Pedidos realizados',
                  '${_aEntero(datos['total_pedidos'])}',
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: fondoCliente,
      appBar: AppBar(
        backgroundColor: azulCliente,
        foregroundColor: Colors.white,
        title: const Text('Mi cuenta'),
      ),
      body: contenido,
    );
  }
}
