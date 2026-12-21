import 'package:material_ui/material_ui.dart';

class TorrentCoverCaption extends StatelessWidget {
  const TorrentCoverCaption({
    super.key,
    required this.title,
    required this.subtitle,
    this.page = '',
  });

  final String title;
  final String subtitle;
  final String page;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Container(
      constraints: BoxConstraints(
        maxWidth: (size.width - 24).clamp(0, 760),
        maxHeight: size.height * .32,
      ),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              '$title$page',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle.trim().isNotEmpty && subtitle.trim() != title.trim())
              Text(
                subtitle,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
          ],
        ),
      ),
    );
  }
}
