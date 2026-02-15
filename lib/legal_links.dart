import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const termsUrl = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';

class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw 'Could not open $url';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Divider(),
        ListTile(
          title: const Text('Privacy Policy'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => _open(
            'https://orrisonline-eng.github.io/myexpensetrail-privacy/',
          ),
        ),
        ListTile(
          title: const Text('Terms of Use'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => _open(
            'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
          ),
        ),
      ],
    );
  }
}
