import 'package:material_ui/material_ui.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.repository});
  final EcoLoopRepository repository;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _area = TextEditingController();
  late Future<Map<String, dynamic>> _future;
  bool _busy = false;
  String? _message;
  @override
  void initState() {
    super.initState();
    _future = widget.repository.profile();
  }

  @override
  void dispose() {
    _name.dispose();
    _area.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.repository.updateProfile(
        _name.text.trim(),
        _area.text.trim(),
      );
      if (mounted) setState(() => _message = 'Profile updated.');
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LoadingState(label: 'Loading profile…');
      }
      if (snapshot.hasError) {
        return ErrorState(
          message: '${snapshot.error}',
          onRetry: () => setState(() => _future = widget.repository.profile()),
        );
      }
      if (!_name.text.isNotEmpty && !_area.text.isNotEmpty) {
        _name.text = '${snapshot.data?['display_name'] ?? ''}';
        _area.text = '${snapshot.data?['community_area'] ?? ''}';
      }
      final user = widget.repository.supabase?.auth.currentUser;
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const PageHeading(
            kicker: 'Your EcoLoop space',
            title: 'Profile & preferences.',
            subtitle: 'Manage your profile and account data.',
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: Color(0xffe5eee4),
                            child: Icon(Icons.person, color: forest),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _name.text.isEmpty
                                      ? 'EcoLoop member'
                                      : _name.text,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: forest,
                                  ),
                                ),
                                Text(
                                  user?.email ?? 'Local demo account',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _name,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 11),
                      TextField(
                        controller: _area,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Community area (optional)',
                          prefixIcon: Icon(Icons.location_on_outlined),
                          helperText: 'Used only in privacy-safe rankings after five households contribute.',
                        ),
                      ),
                      const SizedBox(height: 9),
                      if (_message != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 9),
                          child: Text(
                            _message!,
                            style: const TextStyle(color: forest, fontSize: 12),
                          ),
                        ),
                      FilledButton.icon(
                        onPressed: _busy || widget.repository.supabase == null
                            ? null
                            : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_busy ? 'Saving…' : 'Save profile'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const DemoEstimateNote(),
          if (user != null)
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.verified_user_outlined,
                  color: forest,
                ),
                title: const Text('Authenticated with Supabase'),
                subtitle: const Text(
                  'Private records are filtered by database row-level security.',
                ),
              ),
            ),
        ],
      );
    },
  );
}
