import 'package:flutter/material.dart';
import '../ui/weather_style.dart';
import 'locale_service.dart';

class LanguagePickerSheet extends StatelessWidget {
  const LanguagePickerSheet({super.key});

  static Future<void> show(BuildContext context) {
    FocusScope.of(context).unfocus();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: WeatherStyle.paper,
      builder: (_) => const LanguagePickerSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: WeatherStyle.theme(context),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: .7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.translate_rounded,
                      color: WeatherStyle.teal,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Choose language',
                        style: WeatherStyle.title.copyWith(
                          fontSize: 24,
                          letterSpacing: -.8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  itemCount: LocaleService.supportedLanguages.length,
                  itemBuilder: (context, index) {
                    final lang = LocaleService.supportedLanguages[index];
                    final selected =
                        lang.code == LocaleService.currentLanguage.code;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: selected,
                      selectedTileColor: WeatherStyle.soft,
                      selectedColor: WeatherStyle.teal,
                      title: Text(
                        lang.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: lang.englishName == lang.name
                          ? null
                          : Text(lang.englishName),
                      trailing: selected
                          ? const Icon(Icons.check_circle_rounded)
                          : null,
                      onTap: () async {
                        await LocaleService.setLanguage(lang);
                        if (context.mounted) Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
