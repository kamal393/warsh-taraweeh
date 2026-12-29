String plain(String s) => s
    .replaceAll(RegExp('[\u0610-\u061A\u064B-\u065F\u06D6-\u06ED\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ\u0670]'), 'ا')
    .replaceAll('ى', 'ي').replaceAll('ة', 'ه');

/// يحوّل الأرقام المكتوبة أو المنطوقة إلى أرقام
String digits(String s) {
  s = plain(s);
  for (var i = 0; i < 10; i++) { s = s.replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i'); }
  const units = ['واحد','اثنين','ثلاثه','اربعه','خمسه','سته','سبعه','ثمانيه','تسعه','عشره'];
  const tens = ['عشرين','ثلاثين','اربعين','خمسين','ستين'];
  const ord = ['الاول','الثاني','الثالث','الرابع','الخامس','السادس','السابع','الثامن'];
  for (var t = 0; t < tens.length; t++) {
    for (var u = 8; u >= 0; u--) {
      s = s.replaceAll('${units[u]} و${tens[t]}', '${(t + 2) * 10 + u + 1}');
    }
    s = s.replaceAll(tens[t], '${(t + 2) * 10}');
  }
  for (var u = 9; u >= 0; u--) { s = s.replaceAll(units[u], '${u + 1}'); }
  for (var u = 0; u < 8; u++) { s = s.replaceAll(ord[u], '${u + 1}'); }
  return s;
}

int? after(String s, String word) {
  final m = RegExp('$word\\s*(?:رقم\\s*)?(\\d+)').firstMatch(s);
  return m == null ? null : int.parse(m[1]!);
}
