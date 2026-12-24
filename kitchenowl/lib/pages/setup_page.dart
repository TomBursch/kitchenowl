import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kitchenowl/config.dart';
import 'package:kitchenowl/cubits/auth_cubit.dart';
import 'package:kitchenowl/kitchenowl.dart';
import 'package:kitchenowl/services/storage/recent_servers.dart';

/// Server selection: the official server, an own address, or a recently used one.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key});

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final TextEditingController urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  List<String> recentServers = [];

  @override
  void initState() {
    super.initState();
    _loadRecentServers();
  }

  @override
  void dispose() {
    urlController.dispose();
    super.dispose();
  }

  Future<void> _loadRecentServers() async {
    final servers = await RecentServers.load();
    if (mounted) setState(() => recentServers = servers);
  }

  @override
  Widget build(BuildContext context) {
    final headline = Theme.of(context).textTheme.titleSmall;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: _back,
        ),
        title: Text(AppLocalizations.of(context)!.serverSelect),
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(AppLocalizations.of(context)!.serverOfficial),
                  subtitle: Text(Uri.parse(Config.defaultServer).authority),
                  onTap: _setupDefault,
                ),
                const Divider(),
                Text(
                  AppLocalizations.of(context)!.serverOwn,
                  style: headline,
                ),
                Form(
                  key: _formKey,
                  child: TextFormField(
                    controller: urlController,
                    autofillHints: const [AutofillHints.url],
                    textInputAction: TextInputAction.go,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    onFieldSubmitted: (text) => _setup(),
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)!.address,
                      hintText: 'https://localhost',
                    ),
                    validator: (s) => s == null || s.isEmpty
                        ? AppLocalizations.of(context)!.fieldCannotBeEmpty(
                            AppLocalizations.of(context)!.address,
                          )
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Center(
                    child: ElevatedButton(
                      onPressed: _setup,
                      child: Text(AppLocalizations.of(context)!.go),
                    ),
                  ),
                ),
                if (recentServers.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    AppLocalizations.of(context)!.serverRecent,
                    style: headline,
                  ),
                  for (final server in recentServers)
                    ListTile(
                      leading: const Icon(Icons.history_rounded),
                      title: Text(server),
                      onTap: () => _connect(server),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded),
                        tooltip: AppLocalizations.of(context)!.delete,
                        onPressed: () => _remove(server),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setup() {
    if (_formKey.currentState!.validate()) {
      _connect(urlController.text);
    }
  }

  void _connect(String url) {
    BlocProvider.of<AuthCubit>(context).setupServer(url);
  }

  void _setupDefault() {
    BlocProvider.of<AuthCubit>(context).setupDefaultServer();
  }

  void _back() {
    BlocProvider.of<AuthCubit>(context).setupPreviousServer();
  }

  Future<void> _remove(String url) async {
    await RecentServers.remove(url);
    await _loadRecentServers();
  }
}
