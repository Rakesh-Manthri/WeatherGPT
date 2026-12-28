import 'package:flutter/material.dart';
import '../../../core/ui/weather_style.dart';

typedef WeatherPrompt = ({IconData icon, Color color, String question});

const weatherPrompts = <WeatherPrompt>[
  (
    icon: Icons.umbrella_outlined,
    color: Color(0xFF4584C0),
    question: 'Will it rain this evening?',
  ),
  (
    icon: Icons.air_rounded,
    color: WeatherStyle.teal,
    question: 'How is the air quality today?',
  ),
  (
    icon: Icons.wb_sunny_outlined,
    color: Color(0xFFCE8322),
    question: 'What’s the weekend forecast?',
  ),
  (
    icon: Icons.radar_rounded,
    color: WeatherStyle.teal,
    question: 'Show the rain radar and wind map',
  ),
  (
    icon: Icons.directions_run_rounded,
    color: Color(0xFF9672AE),
    question: 'When is the best time for a run?',
  ),
  (
    icon: Icons.checkroom_outlined,
    color: Color(0xFFC37759),
    question: 'What should I wear today?',
  ),
  (
    icon: Icons.commute_outlined,
    color: Color(0xFF4584C0),
    question: 'Will the weather affect my commute?',
  ),
  (
    icon: Icons.wb_sunny_outlined,
    color: Color(0xFFCE8322),
    question: 'What is the UV index today?',
  ),
  (
    icon: Icons.calendar_month_outlined,
    color: Color(0xFF9672AE),
    question: 'Show today’s Panchangam and Muhurtham',
  ),
  (
    icon: Icons.eco_outlined,
    color: WeatherStyle.teal,
    question:
        'Is today good for sowing crops according to the weather and Panchangam?',
  ),
];

class PromptRow extends StatelessWidget {
  const PromptRow({super.key, required this.prompt, required this.onTap});

  final WeatherPrompt prompt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
        child: Row(
          children: [
            Icon(prompt.icon, color: prompt.color, size: 21),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                prompt.question,
                style: const TextStyle(fontSize: 15, letterSpacing: -.3),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.north_east_rounded,
              color: WeatherStyle.muted,
              size: 17,
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> choosePrompt(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: WeatherStyle.paper,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 6, bottom: 12),
            child: Text(
              'Explore questions',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
          for (final prompt in weatherPrompts)
            PromptRow(
              prompt: prompt,
              onTap: () => Navigator.pop(context, prompt.question),
            ),
        ],
      ),
    ),
  );
}
