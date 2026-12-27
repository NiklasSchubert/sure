import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';

/// A page that needs an answer from the server before it can show anything. It
/// loads, says what went wrong and offers to try again.
class ServerPage<T extends Object> extends StatefulWidget {
  final String title;

  /// May throw [ForkApiException].
  final Future<T> Function(String accessToken) load;
  final String Function(ForkApiException error) failure;
  final Widget Function(BuildContext context, T loaded, Future<void> Function() reload) builder;

  const ServerPage({
    super.key,
    required this.title,
    required this.load,
    required this.failure,
    required this.builder,
  });

  @override
  State<ServerPage<T>> createState() => _ServerPageState<T>();
}

class _ServerPageState<T extends Object> extends State<ServerPage<T>> {
  T? _loaded;
  ForkApiException? _error;
  int _latestLoad = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final load = ++_latestLoad;
    try {
      final accessToken = await context.read<AuthProvider>().getValidAccessToken();
      if (accessToken == null) throw const ForkApiException(401);
      final loaded = await widget.load(accessToken);
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _loaded = loaded;
        _error = null;
      });
    } on ForkApiException catch (e) {
      if (mounted && load == _latestLoad) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    final error = _error;
    // What was loaded may have changed since, so it gives way to the error
    if (loaded != null && error == null) return widget.builder(context, loaded, _load);

    return CollapsingPage(
      title: widget.title,
      slivers: [
        PageFill(
          child: error == null
              ? const CircularProgressIndicator()
              : PageMessage.failed(
                  isOffline: error.isNetworkError,
                  message: widget.failure(error),
                  onRetry: _load,
                ),
        ),
      ],
    );
  }
}
