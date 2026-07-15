String answerDisplayLabel(int index) {
  if (index < 0) return '';
  if (index < 26) return String.fromCharCode(65 + index);
  return '${index + 1}';
}
