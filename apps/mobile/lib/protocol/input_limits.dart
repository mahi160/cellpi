const maxTextUnits = 20000;

String? textLimitError(String text) => text.length > maxTextUnits
    ? 'Use at most 20,000 UTF-16 units (${text.length} entered).'
    : null;
