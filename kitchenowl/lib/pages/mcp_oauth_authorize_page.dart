import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart' as ul;

enum _AuthorizeStatus {
  loading,
  ready,
  invalid,
  redirecting,
}

class McpOAuthAuthorizePage extends StatefulWidget {
  final Map<String, String> queryParams;
  final Future<McpOAuthRequestInfo?> Function(Map<String, String> queryParams)?
      loadRequest;
  final Future<String?> Function({
    required Map<String, String> queryParams,
    required bool approve,
  })? submitDecision;
  final Future<void> Function(String url)? onRedirect;

  const McpOAuthAuthorizePage({
    super.key,
    required this.queryParams,
    this.loadRequest,
    this.submitDecision,
    this.onRedirect,
  });

  @override
  State<McpOAuthAuthorizePage> createState() => _McpOAuthAuthorizePageState();
}

class _McpOAuthAuthorizePageState extends State<McpOAuthAuthorizePage> {
  _AuthorizeStatus _status = _AuthorizeStatus.loading;
  McpOAuthRequestInfo? _requestInfo;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadRequest();
  }

  Future<void> _loadRequest() async {
    final customLoader = widget.loadRequest;
    try {
      final info = customLoader != null
          ? await customLoader(widget.queryParams)
          : await ApiService.getInstance().getMcpOAuthRequest(
              widget.queryParams,
            );
      if (!mounted) return;
      if (info == null) {
        setState(() {
          _status = _AuthorizeStatus.invalid;
        });
      } else {
        setState(() {
          _requestInfo = info;
          _status = _AuthorizeStatus.ready;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = _AuthorizeStatus.invalid;
      });
    }
  }

  Future<void> _defaultRedirect(String url) async {
    final launched = await ul.launchUrl(
      Uri.parse(url),
      webOnlyWindowName: '_self',
    );
    if (!launched) {
      throw StateError('Could not launch redirect URI');
    }
  }

  Future<void> _handleDecision(bool approve) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
    });

    final customSubmitter = widget.submitDecision;
    final customRedirecter = widget.onRedirect;

    String? redirectUrl;
    try {
      redirectUrl = customSubmitter != null
          ? await customSubmitter(
              queryParams: widget.queryParams,
              approve: approve,
            )
          : await ApiService.getInstance().submitMcpOAuthDecision(
              queryParams: widget.queryParams,
              approve: approve,
            );
    } catch (_) {
      redirectUrl = null;
    }

    if (!mounted) return;

    if (redirectUrl == null || redirectUrl.isEmpty) {
      setState(() {
        _submitting = false;
      });
      showSnackbar(
        context: context,
        content: Text(AppLocalizations.of(context)!.error),
        width: null,
      );

      return;
    }

    setState(() {
      _status = _AuthorizeStatus.redirecting;
    });

    try {
      if (customRedirecter != null) {
        await customRedirecter(redirectUrl);
      } else {
        await _defaultRedirect(redirectUrl);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = _AuthorizeStatus.ready;
        _submitting = false;
      });
      showSnackbar(
        context: context,
        content: Text(AppLocalizations.of(context)!.error),
        width: null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _buildCardContent(context, l10n, theme),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardContent(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    switch (_status) {
      case _AuthorizeStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(
            child: CircularProgressIndicator(),
          ),
        );
      case _AuthorizeStatus.invalid:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.mcpOAuthTitle,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.mcpOAuthInvalidRequest,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        );
      case _AuthorizeStatus.redirecting:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                l10n.mcpOAuthRedirecting,
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );
      case _AuthorizeStatus.ready:
        final info = _requestInfo!;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.verified_user_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.mcpOAuthTitle,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.mcpOAuthRequestMessage(info.clientName),
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.link_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      info.redirectUri,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.mcpOAuthPermissionsSummary,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _submitting ? null : () => _handleDecision(false),
                  child: Text(l10n.mcpOAuthDeny),
                ),
                const SizedBox(width: 12),
                LoadingFilledButton(
                  onPressed: _submitting ? null : () => _handleDecision(true),
                  child: Text(l10n.mcpOAuthApprove),
                ),
              ],
            ),
          ],
        );
    }
  }
}
