        );
      },
    );
  }

  String _formatListeningTime(int totalMinutes) {
    final safeMinutes = totalMinutes < 0 ? 0 : totalMinutes;
    return '${safeMinutes}m';
  }

  Widget _usageStats() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final hPad = isDesktop ? 32.0 : 20.0;