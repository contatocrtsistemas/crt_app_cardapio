import 'package:flutter/material.dart';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:async';

import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock/wakelock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

InAppLocalhostServer localhostServer = InAppLocalhostServer();
late WebViewController _controller;
String urlStart = "http://localhost:8080/assets_player/index.html";
dynamic serverIp;
late Timer _timer;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Wakelock.enable(); // always wake up

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(kDebugMode);
  }

  if (!kIsWeb) {
    await localhostServer.start();
  }

  // Permissions
  PermissionStatus status = await Permission.storage.status;
  if (status.isDenied) {
    await Permission.storage.request();
  }

  SharedPreferences prefs = await SharedPreferences.getInstance();
  serverIp = prefs.getString('server_ip');

  // Força o modo retrato e inicia APP
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp])
      .then((_) {
    runApp(MaterialApp(
      home: serverIp == null ? ServerIpScreen() : MyWebView(),
      debugShowCheckedModeBanner: false,
    ));
  });
}

class ServerIpScreen extends StatefulWidget {
  @override
  _ServerIpScreenState createState() => _ServerIpScreenState();
}

class _ServerIpScreenState extends State<ServerIpScreen> {
  final TextEditingController _controller = TextEditingController();

  void _saveIp() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_ip', _controller.text);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => MyWebView()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text("Digite o IP ou Hostname do servidor"),
              TextField(controller: _controller, keyboardType: TextInputType.url),
              SizedBox(height: 20),
              ElevatedButton(onPressed: _saveIp, child: Text("Salvar"))
            ],
          ),
        ),
      ),
    );
  }
}

class MyWebView extends StatefulWidget {

  const MyWebView({super.key});

  @override
  State<MyWebView> createState() => _MyWebViewState();
}

class _MyWebViewState extends State<MyWebView> {
  bool showIpDialog = false;
  TextEditingController ipController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadServerIp();
    _startDomainCheckTimer();
    _initializeWebView();
  }

  // Função que faz a requisição GET
  Future<void> _checkDomainAvailability(String url) async {
    try {

      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        // 'Domínio acessível: ${response.statusCode}';
        setState(() { showIpDialog = false; });
      } else {
        // 'Erro ao acessar o domínio: ${response.statusCode}';
        setState(() { showIpDialog = true; });
      }
    } catch (e) {
      // 'Erro de rede: $e';
      setState(() { showIpDialog = true; });
      // _timer.cancel();
    }
  }

  // Função que inicia o Timer
  Future<void> _startDomainCheckTimer() async {
    _timer = Timer.periodic(const Duration(seconds: 6), (timer) {
      if(serverIp != null && !showIpDialog){
        _checkDomainAvailability('http://$serverIp:58080');
      }
    });
  }

  Future<void> _loadServerIp() async {
    final prefs = await SharedPreferences.getInstance();
    String? savedIp = prefs.getString('server_ip');

      setState(() {
        ipController.text = savedIp!;
        serverIp = ipController.text;
        _initializeWebView();
      });

  }

  Future<void> _saveServerIp() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_ip', ipController.text);
    setState(() {
      showIpDialog = false;
      serverIp = ipController.text;
      // Para a navegação atual antes de reinicializar
      _controller.loadRequest(Uri.parse("about:blank"));
      _initializeWebView();
    });
  }

  void _initializeWebView() {
    final WebViewController controller = WebViewController();

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(

          onProgress: (int progress) {
            debugPrint('WebView is loading (progress : $progress%)');
          },

          onPageStarted: (String url) {
            debugPrint('Page started loading: $url');
            setState(() { showIpDialog = false; });
          },

          onPageFinished: (String url) {
            debugPrint('Page finished loading: $url');
            setState(() { showIpDialog = false; });
          },

          // onWebResourceError: (WebResourceError error) {
          //   debugPrint('''
          //     Page resource error:
          //       code: ${error.errorCode}
          //       description: ${error.description}
          //       errorType: ${error.errorType}
          //       isForMainFrame: ${error.isForMainFrame}
          //   ''');
          // },

          onNavigationRequest: (NavigationRequest request) {

            if (request.url.startsWith('http://localhost')) {
              debugPrint('blocking navigation to ${request.url}');
              return NavigationDecision.prevent;
            }
            debugPrint('allowing navigation to ${request.url}');

            Uri uri = Uri.parse(request.url);
            if (!uri.queryParameters.containsKey('flutter_app')) {
              uri = uri.replace(queryParameters: {
                ...uri.queryParameters,
                'flutter_app': 'true'
              });
              controller.loadRequest(uri);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },

          onUrlChange: (UrlChange change) {
            debugPrint('url change to ${change.url}');
          },
        ),
      )
      // ..loadRequest(Uri.parse("http://${widget.serverIp}:58080/?flutter_app=true&forceLoginVen=true"));
      ..loadRequest(Uri.parse('$urlStart?serverIp=$serverIp'));

    AndroidWebViewController.enableDebugging(true);
    (controller.platform as AndroidWebViewController)
        .setMediaPlaybackRequiresUserGesture(false);

    _controller = controller;
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (await _controller.canGoBack()) {
          _controller.goBack();
          return false; // Evita que o app feche diretamente
        } else {
          return await _showExitConfirmationDialog(context); // Exibe o diálogo de saída
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black12,
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (showIpDialog) _buildIpDialog(),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _showExitConfirmationDialog(BuildContext context) async {
    return await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        // title: const Text('Fechar o App'),
        content: const Text('Deseja fechar o aplicativo?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar usando'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Fechar o App'),
          ),
        ],
      ),
    ) ??
        false;
  }

  Widget _buildIpDialog() {
    return Positioned(
      top: 0, // Posiciona no topo
      left: 0, // Alinha à esquerda
      right: 0, // Alinha à direita
      child: Container(
        margin: const EdgeInsets.only(top: 0.0), // Margem para dar um espaçamento do topo
        color: Colors.black54,
        child: Center(
          child: Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text.rich(
                    TextSpan(
                      children: <TextSpan>[
                        TextSpan(text: 'Erro de Conexão', style: TextStyle(fontStyle: FontStyle.normal)),
                        TextSpan(text: ' - Verifique os dados abaixo.\n', style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const Text.rich(
                    TextSpan(
                      children: <TextSpan>[
                        TextSpan(text: 'Certifique-se de estar dentro da área de cobertura do Wi-Fi\n\n', style: TextStyle(fontStyle: FontStyle.normal, fontSize: 12.0)),
                      ],
                    ),
                  ),
                  TextField(
                    controller: ipController,
                    decoration: const InputDecoration(
                      labelText: 'Digite o IP do Servidor',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ElevatedButton(
                        onPressed: _saveServerIp,
                        child: const Text('Salvar'),
                      ),
                      ElevatedButton(
                        onPressed: () => setState(() => showIpDialog = false),
                        child: const Text('Cancelar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }


  @override
  void dispose() {
    super.dispose();
  }
}
