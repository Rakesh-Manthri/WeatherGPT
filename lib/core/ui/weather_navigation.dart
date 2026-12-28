import 'package:flutter/material.dart';
import 'weather_style.dart';

const _shadow = BoxShadow(
  color: Color(0x0D193A35),
  blurRadius: 10,
  offset: Offset(0, 3),
);

class TopBarButton extends StatelessWidget {
  const TopBarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [_shadow],
      ),
      child: IconButton.filled(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: WeatherStyle.ink,
          fixedSize: const Size.square(44),
          side: const BorderSide(color: WeatherStyle.line),
        ),
        icon: Icon(icon, size: 21),
      ),
    );
  }
}

/// Constrain the middle control between the actions on smaller phones.
class WeatherTopBar extends StatelessWidget {
  const WeatherTopBar({
    super.key,
    required this.leading,
    required this.middle,
    required this.trailing,
  });

  final Widget leading;
  final Widget middle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SizedBox(
        height: 48,
        child: NavigationToolbar(
          leading: Center(widthFactor: 1, child: leading),
          middle: middle,
          trailing: trailing,
          middleSpacing: 8,
        ),
      ),
    );
  }
}

class WeatherModeSwitch extends StatelessWidget {
  const WeatherModeSwitch({
    super.key,
    this.search = false,
    this.mapSelected = false,
    required this.onConversation,
    required this.onMap,
  });

  final bool search;
  final bool mapSelected;
  final VoidCallback onConversation;
  final VoidCallback? onMap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 150,
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFFEBEFEB),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [_shadow],
        border: Border.all(color: WeatherStyle.line),
      ),
      child: Row(
        children: [
          _option(
            search ? Icons.search_rounded : Icons.chat_bubble_outline_rounded,
            search ? 'Search' : 'Chat',
            !mapSelected,
            onConversation,
          ),
          _option(
            Icons.landscape_rounded,
            'Open weather map',
            mapSelected,
            onMap,
          ),
        ],
      ),
    );
  }

  Widget _option(
    IconData icon,
    String label,
    bool selected,
    VoidCallback? onTap,
  ) {
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: label,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Container(
                margin: const EdgeInsets.all(4),
                alignment: Alignment.center,
                decoration: selected
                    ? const ShapeDecoration(
                        color: Colors.white,
                        shape: StadiumBorder(),
                        shadows: [_shadow],
                      )
                    : null,
                child: Icon(
                  icon,
                  size: 22,
                  color: selected ? WeatherStyle.teal : WeatherStyle.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared shell for the pages reached from either side of the home screen.
class WeatherSection extends StatelessWidget {
  const WeatherSection({
    super.key,
    required this.title,
    required this.action,
    required this.child,
    this.onBack,
  });

  final String title;
  final Widget action;
  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: WeatherStyle.theme(context),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  WeatherTopBar(
                    leading: TopBarButton(
                      tooltip: 'Back',
                      icon: Icons.arrow_back_ios_new_rounded,
                      onPressed: onBack ?? () => Navigator.maybePop(context),
                    ),
                    middle: Semantics(
                      header: true,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          title,
                          style: WeatherStyle.title.copyWith(
                            fontSize: 24,
                            letterSpacing: -.9,
                          ),
                        ),
                      ),
                    ),
                    trailing: action,
                  ),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
