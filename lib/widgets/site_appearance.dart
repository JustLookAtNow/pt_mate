import 'package:material_ui/material_ui.dart';

import '../models/app_models.dart';
import '../services/theme/app_tokens.dart';

enum SiteConnectionState {
  unknown,
  offline,
  error,
  warning,
  healthy;

  factory SiteConnectionState.fromHealth(HealthStatus? health) {
    if (health == null) return unknown;
    if (!health.ok) {
      return health.message?.contains('超时') == true ? offline : error;
    }
    if (!health.notApplicable &&
        HealthStatus.isLastAccessOverMonth(health.profile?.lastAccess)) {
      return warning;
    }
    return healthy;
  }

  String get label => switch (this) {
    unknown => '未知',
    offline => '离线',
    error => '异常',
    warning => '警告',
    healthy => '正常',
  };

  Color foreground(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return switch (this) {
      unknown || offline => colors.onSurfaceVariant,
      error => colors.error,
      warning => context.semanticColors.discountPercent,
      healthy => context.semanticColors.seeders,
    };
  }
}

Color siteTint(Color surface, Color accent, double alpha) =>
    Color.alphaBlend(accent.withValues(alpha: alpha), surface);
