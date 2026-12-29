/// Multi-script On-Device Lyric Romanizer (ABC Pronunciation).
///
/// Converts non-Latin scripts (Korean Hangul, Japanese Hiragana/Katakana,
/// Russian/Cyrillic, Arabic) into readable ABC Latin pronunciation while
/// preserving word boundaries so word-by-word karaoke timestamps stay 100% synced.
class LyricRomanizer {
  static final RegExp _nonLatinRe = RegExp(
    r'[\uAC00-\uD7A3\u3040-\u30FF\u4E00-\u9FFF\u0400-\u04FF\u0600-\u06FF\u0E00-\u0E7F]',
  );

  /// Returns true if [text] contains non-Latin script characters (Korean, Japanese,
  /// Chinese, Cyrillic, Arabic, Thai) that benefit from ABC pronunciation.
  static bool needsRomanization(String text) => _nonLatinRe.hasMatch(text);

  static const List<String> _hangulInitials = [
    'g', 'kk', 'n', 'd', 'tt', 'r', 'm', 'b', 'pp', 's',
    'ss', '', 'j', 'jj', 'ch', 'k', 't', 'p', 'h',
  ];

  static const List<String> _hangulMedials = [
    'a', 'ae', 'ya', 'yae', 'eo', 'e', 'yeo', 'ye', 'o', 'wa',
    'wae', 'oe', 'yo', 'u', 'wo', 'we', 'wi', 'yu', 'eu', 'ui', 'i',
  ];

  static const List<String> _hangulFinals = [
    '', 'k', 'k', 'k', 'n', 'n', 'n', 't', 'l', 'l', 'l', 'l',
    'l', 'l', 'l', 'l', 'm', 'p', 'p', 't', 't', 'ng', 't', 't',
    'k', 't', 'p', 't',
  ];

  static const Map<String, String> _kanaMap = {
    // Hiragana digrams
    'きゃ': 'kya', 'きゅ': 'kyu', 'きょ': 'kyo',
    'しゃ': 'sha', 'しゅ': 'shu', 'しょ': 'sho',
    'ちゃ': 'cha', 'ちゅ': 'chu', 'ちょ': 'cho',
    'にゃ': 'nya', 'にゅ': 'nyu', 'にょ': 'nyo',
    'ひゃ': 'hya', 'ひゅ': 'hyu', 'ひょ': 'hyo',
    'みゃ': 'mya', 'みゅ': 'myu', 'みょ': 'myo',
    'りゃ': 'rya', 'りゅ': 'ryu', 'りょ': 'ryo',
    'ぎゃ': 'gya', 'ぎゅ': 'gyu', 'ぎょ': 'gyo',
    'じゃ': 'ja', 'じゅ': 'ju', 'じょ': 'jo',
    'びゃ': 'bya', 'びゅ': 'byu', 'びょ': 'byo',
    'ぴゃ': 'pya', 'ぴゅ': 'pyu', 'ぴょ': 'pyo',
    // Hiragana singles
    'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o',
    'か': 'ka', 'き': 'ki', 'く': 'ku', 'け': 'ke', 'こ': 'ko',
    'さ': 'sa', 'し': 'shi', 'す': 'su', 'せ': 'se', 'そ': 'so',
    'た': 'ta', 'ち': 'chi', 'つ': 'tsu', 'て': 'te', 'と': 'to',
    'な': 'na', 'に': 'ni', 'ぬ': 'nu', 'ね': 'ne', 'の': 'no',
    'は': 'ha', 'ひ': 'hi', 'ふ': 'fu', 'へ': 'he', 'ほ': 'ho',
    'ま': 'ma', 'み': 'mi', 'む': 'mu', 'め': 'me', 'も': 'mo',
    'や': 'ya', 'ゆ': 'yu', 'よ': 'yo',
    'ら': 'ra', 'り': 'ri', 'る': 'ru', 'れ': 're', 'ろ': 'ro',
    'わ': 'wa', 'を': 'o', 'ん': 'n',
    'が': 'ga', 'ぎ': 'gi', 'ぐ': 'gu', 'げ': 'ge', 'ご': 'go',
    'ざ': 'za', 'じ': 'ji', 'ず': 'zu', 'ぜ': 'ze', 'ぞ': 'zo',
    'だ': 'da', 'ぢ': 'ji', 'づ': 'zu', 'で': 'de', 'ど': 'do',
    'ば': 'ba', 'び': 'bi', 'ぶ': 'bu', 'べ': 'be', 'ぼ': 'bo',
    'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pu', 'ぺ': 'pe', 'ぽ': 'po',
    'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o',
    // Katakana digrams
    'キャ': 'kya', 'キュ': 'kyu', 'キョ': 'kyo',
    'シャ': 'sha', 'シュ': 'shu', 'ショ': 'sho',
    'チャ': 'cha', 'チュ': 'chu', 'チョ': 'cho',
    'ニャ': 'nya', 'ニュ': 'nyu', 'ニョ': 'nyo',
    'ヒャ': 'hya', 'ヒュ': 'hyu', 'ヒョ': 'hyo',
    'ミャ': 'mya', 'ミュ': 'myu', 'ミョ': 'myo',
    'リャ': 'rya', 'リュ': 'ryu', 'リョ': 'ryo',
    'ギャ': 'gya', 'ギュ': 'gyu', 'ギョ': 'gyo',
    'ジャ': 'ja', 'ジュ': 'ju', 'ジョ': 'jo',
    'ビャ': 'bya', 'ビュ': 'byu', 'ビョ': 'byo',
    'ピャ': 'pya', 'ピュ': 'pyu', 'ピョ': 'pyo',
    // Katakana singles
    'ア': 'a', 'イ': 'i', 'ウ': 'u', 'エ': 'e', 'オ': 'o',
    'カ': 'ka', 'キ': 'ki', 'ク': 'ku', 'ケ': 'ke', 'コ': 'ko',
    'サ': 'sa', 'シ': 'shi', 'ス': 'su', 'セ': 'se', 'ソ': 'so',
    'タ': 'ta', 'チ': 'chi', 'ツ': 'tsu', 'テ': 'te', 'ト': 'to',
    'ナ': 'na', 'ニ': 'ni', 'ヌ': 'nu', 'ネ': 'ne', 'ノ': 'no',
    'ハ': 'ha', 'ヒ': 'hi', 'フ': 'fu', 'ヘ': 'he', 'ホ': 'ho',
    'マ': 'ma', 'ミ': 'mi', 'ム': 'mu', 'メ': 'me', 'モ': 'mo',
    'ヤ': 'ya', 'ユ': 'yu', 'ヨ': 'yo',
    'ラ': 'ra', 'リ': 'ri', 'ル': 'ru', 'レ': 're', 'ロ': 'ro',
    'ワ': 'wa', 'ヲ': 'o', 'ン': 'n',
    'ガ': 'ga', 'ギ': 'gi', 'グ': 'gu', 'ゲ': 'ge', 'ゴ': 'go',
    'ザ': 'za', 'ジ': 'ji', 'ズ': 'zu', 'ゼ': 'ze', 'ゾ': 'zo',
    'ダ': 'da', 'ヂ': 'ji', 'ヅ': 'zu', 'デ': 'de', 'ド': 'do',
    'バ': 'ba', 'ビ': 'bi', 'ブ': 'bu', 'ベ': 'be', 'ボ': 'bo',
    'パ': 'pa', 'ピ': 'pi', 'プ': 'pu', 'ペ': 'pe', 'ポ': 'po',
    'ァ': 'a', 'ィ': 'i', 'ゥ': 'u', 'ェ': 'e', 'ォ': 'o',
    'ヴ': 'vu',
  };

  static const Map<String, String> _cyrillicMap = {
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo',
    'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
    'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
    'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'shch',
    'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
  };

  static const Map<String, String> _arabicMap = {
    'ا': 'a', 'أ': 'a', 'إ': 'i', 'آ': 'aa', 'ب': 'b', 'ت': 't', 'ث': 'th',
    'ج': 'j', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ذ': 'dh', 'ر': 'r', 'ز': 'z',
    'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z', 'ع': 'a',
    'غ': 'gh', 'ف': 'f', 'ق': 'q', 'ك': 'k', 'ل': 'l', 'م': 'm', 'ن': 'n',
    'ه': 'h', 'و': 'w', 'ي': 'y', 'ى': 'a', 'ة': 'a', 'َ': 'a', 'ِ': 'i',
    'ُ': 'u',
  };

  static const Map<String, String> _thaiMap = {
    'ก': 'k', 'ข': 'kh', 'ค': 'kh', 'ฆ': 'kh', 'ง': 'ng', 'จ': 'ch',
    'ฉ': 'ch', 'ช': 'ch', 'ซ': 's', 'ฌ': 'ch', 'ญ': 'y', 'ฎ': 'd',
    'ฏ': 't', 'ฐ': 'th', 'ฑ': 'th', 'ฒ': 'th', 'ณ': 'n', 'ด': 'd',
    'ต': 't', 'ถ': 'th', 'ท': 'th', 'ธ': 'th', 'น': 'n', 'บ': 'b',
    'ป': 'p', 'ผ': 'ph', 'ฝ': 'f', 'พ': 'ph', 'ฟ': 'f', 'ภ': 'ph',
    'ม': 'm', 'ย': 'y', 'ร': 'r', 'ล': 'l', 'ว': 'w', 'ศ': 's',
    'ษ': 's', 'ส': 's', 'ห': 'h', 'ฬ': 'l', 'อ': 'o', 'ฮ': 'h',
    'ะ': 'a', 'ั': 'a', 'า': 'a', 'ำ': 'am', 'ิ': 'i', 'ี': 'i',
    'ึ': 'ue', 'ื': 'ue', 'ุ': 'u', 'ู': 'u', 'เ': 'e', 'แ': 'ae',
    'โ': 'o', 'ใ': 'ai', 'ไ': 'ai', '่': '', '้': '', '๊': '', '๋': '', '์': '',
  };

  static const Map<String, String> _cjkPinyinMap = {
    '我': 'wo', '你': 'ni', '他': 'ta', '她': 'ta', '它': 'ta', '们': 'men',
    '的': 'de', '了': 'le', '是': 'shi', '在': 'zai', '不': 'bu', '有': 'you',
    '和': 'he', '就': 'jiu', '人': 'ren', '都': 'dou', '一': 'yi', '个': 'ge',
    '上': 'shang', '也': 'ye', '很': 'hen', '到': 'dao', '说': 'shuo', '要': 'yao',
    '去': 'qu', '会': 'hui', '着': 'zhe', '没': 'mei', '看': 'kan', '好': 'hao',
    '自': 'zi', '己': 'ji', '这': 'zhe', '那': 'na', '里': 'li', '来': 'lai',
    '爱': 'ai', '心': 'xin', '想': 'xiang', '念': 'nian', '梦': 'meng', '夜': 'ye',
    '晚': 'wan', '天': 'tian', '空': 'kong', '星': 'xing', '月': 'yue', '光': 'guang',
    '风': 'feng', '雨': 'yu', '雪': 'xue', '花': 'hua', '海': 'hai', '山': 'shan',
    '水': 'shui', '火': 'huo', '阳': 'yang', '春': 'chun', '夏': 'xia', '秋': 'qiu',
    '冬': 'dong', '年': 'nian', '时': 'shi', '间': 'jian', '世': 'shi', '界': 'jie',
    '生': 'sheng', '命': 'ming', '泪': 'lei', '笑': 'xiao', '哭': 'ku', '痛': 'tong',
    '伤': 'shang', '孤': 'gu', '单': 'dan', '寂': 'ji', '寞': 'mo', '黑': 'hei',
    '白': 'bai', '红': 'hong', '蓝': 'lan', '青': 'qing', '金': 'jin', '银': 'yin',
    '眼': 'yan', '睛': 'jing', '手': 'shou', '脸': 'lian', '声': 'sheng', '音': 'yin',
    '歌': 'ge', '唱': 'chang', '听': 'ting', '走': 'zou', '跑': 'pao', '飞': 'fei',
    '回': 'hui', '头': 'tou', '等': 'deng', '待': 'dai', '找': 'zhao', '寻': 'xun',
    '忘': 'wang', '记': 'ji', '懂': 'dong', '知': 'zhi', '道': 'dao', '明': 'ming',
    '亮': 'liang', '真': 'zhen', '假': 'jia', '美': 'mei', '丽': 'li', '甜': 'tian',
    '蜜': 'mi', '温': 'wen', '柔': 'rou', '幸': 'xing', '福': 'fu', '快': 'kuai',
    '乐': 'le', '慢': 'man', '远': 'yuan', '近': 'jin', '多': 'duo', '少': 'shao',
    '大': 'da', '小': 'xiao', '长': 'chang', '短': 'duan', '高': 'gao', '低': 'di',
    '新': 'xin', '旧': 'jiu', '老': 'lao', '给': 'gei', '把': 'ba', '被': 'bei',
    '让': 'rang', '为': 'wei', '什': 'shen', '么': 'me', '怎': 'zen', '样': 'yang',
    '谁': 'shei', '哪': 'na', '过': 'guo', '得': 'de', '地': 'di', '只': 'zhi',
    '能': 'neng', '可': 'ke', '以': 'yi', '因': 'yin', '所': 'suo', '但': 'dan',
    '却': 'que', '还': 'hai', '再': 'zai', '又': 'you', '已': 'yi', '经': 'jing',
    '正': 'zheng', '像': 'xiang', '如': 'ru', '果': 'guo', '虽': 'sui', '然': 'ran',
    '无': 'wu', '法': 'fa', '永': 'yong', '恒': 'heng', '留': 'liu', '下': 'xia',
    '离': 'li', '开': 'kai', '放': 'fang', '弃': 'qi', '抱': 'bao', '紧': 'jin',
    '吻': 'wen', '追': 'zhui', '随': 'sui', '陪': 'pei', '伴': 'ban', '守': 'shou',
    '护': 'hu', '别': 'bie', '怕': 'pa', '错': 'cuo', '对': 'dui', '起': 'qi',
    '感': 'gan', '觉': 'jue', '情': 'qing', '意': 'yi', '思': 'si', '话': 'hua',
    '语': 'yu', '字': 'zi', '句': 'ju', '诗': 'shi', '画': 'hua', '路': 'lu',
    '门': 'men', '窗': 'chuang', '房': 'fang', '家': 'jia', '城': 'cheng', '市': 'shi',
    '街': 'jie', '灯': 'deng', '影': 'ying', '子': 'zi', '身': 'shen', '边': 'bian',
    '旁': 'pang', '前': 'qian', '后': 'hou', '左': 'zuo', '右': 'you', '中': 'zhong',
    '外': 'wai', '内': 'nei', '分': 'fen', '秒': 'miao', '刻': 'ke', '今': 'jin',
    '昨': 'zuo', '日': 'ri', '朝': 'zhao', '夕': 'xi', '晨': 'chen', '昏': 'hun',
    '醉': 'zui', '醒': 'xing', '睡': 'shui', '飘': 'piao', '落': 'luo', '吹': 'chui',
    '散': 'san', '聚': 'ju', '合': 'he', '缘': 'yuan', '份': 'fen', '誓': 'shi',
    '言': 'yan', '诺': 'nuo', '承': 'cheng', '相': 'xiang', '信': 'xin', '希': 'xi',
    '望': 'wang', '绝': 'jue', '破': 'po', '碎': 'sui', '烧': 'shao', '冷': 'leng',
    '暖': 'nuan', '热': 're', '凉': 'liang', '轻': 'qing', '重': 'zhong', '深': 'shen',
    '浅': 'qian', '满': 'man', '半': 'ban', '全': 'quan', '每': 'mei', '次': 'ci',
    '怀': 'huai', '忆': 'yi', '往': 'wang', '事': 'shi', '从': 'cong', '未': 'wei',
    '曾': 'ceng', '终': 'zhong', '于': 'yu', '直': 'zhi', '久': 'jiu', '方': 'fang',
    '呀': 'ya', '啊': 'a', '哦': 'o', '嗯': 'en', '吧': 'ba', '呢': 'ne', '吗': 'ma',
  };

  /// Converts a word or lyric line into readable ABC Latin pronunciation.
  static String romanize(String input) {
    if (input.isEmpty || !needsRomanization(input)) return input;
    final out = StringBuffer();
    final runes = input.runes.toList();
    bool prevWasHangul = false;
    bool prevWasCjk = false;

    for (int i = 0; i < runes.length; i++) {
      final cp = runes[i];

      // 1. Korean Hangul Syllables (0xAC00..0xD7A3)
      if (cp >= 0xAC00 && cp <= 0xD7A3) {
        final sIndex = cp - 0xAC00;
        final initial = sIndex ~/ 588;
        final medial = (sIndex % 588) ~/ 28;
        final finalIdx = sIndex % 28;
        if (prevWasHangul) out.write('-');
        out.write(_hangulInitials[initial]);
        out.write(_hangulMedials[medial]);
        out.write(_hangulFinals[finalIdx]);
        prevWasHangul = true;
        prevWasCjk = false;
        continue;
      }
      prevWasHangul = false;

      final ch = String.fromCharCode(cp);

      // 2. Chinese Hanzi -> Pinyin
      if (cp >= 0x4E00 && cp <= 0x9FFF) {
        final py = _cjkPinyinMap[ch];
        if (py != null) {
          if (prevWasCjk || (out.isNotEmpty && !out.toString().endsWith(' '))) {
            out.write(' ');
          }
          out.write(py);
          prevWasCjk = true;
          continue;
        }
      }
      prevWasCjk = false;

      // 3. Japanese Kana (digrams + sokuon + singles)
      if ((cp >= 0x3040 && cp <= 0x30FF) || cp == 0x30FC) {
        if (ch == 'っ' || ch == 'ッ') {
          if (i + 1 < runes.length) {
            final nextCh = String.fromCharCode(runes[i + 1]);
            final nextRom = _kanaMap[nextCh];
            if (nextRom != null && nextRom.isNotEmpty) {
              out.write(nextRom[0]);
              continue;
            }
          }
          continue;
        }
        if (ch == 'ー') {
          final s = out.toString();
          if (s.isNotEmpty) out.write(s[s.length - 1]);
          continue;
        }
        if (i + 1 < runes.length) {
          final pair = ch + String.fromCharCode(runes[i + 1]);
          if (_kanaMap.containsKey(pair)) {
            out.write(_kanaMap[pair]!);
            i++;
            continue;
          }
        }
        if (_kanaMap.containsKey(ch)) {
          out.write(_kanaMap[ch]!);
          continue;
        }
      }

      // 4. Cyrillic
      final lower = ch.toLowerCase();
      if (_cyrillicMap.containsKey(lower)) {
        final mapped = _cyrillicMap[lower]!;
        out.write(ch != lower && mapped.isNotEmpty
            ? mapped[0].toUpperCase() + mapped.substring(1)
            : mapped);
        continue;
      }

      // 5. Arabic
      if (_arabicMap.containsKey(ch)) {
        out.write(_arabicMap[ch]!);
        continue;
      }

      // 6. Thai
      if (_thaiMap.containsKey(ch)) {
        out.write(_thaiMap[ch]!);
        continue;
      }

      // Default: keep original char (Latin, spaces, punctuation, or unmapped CJK)
      out.write(ch);
    }

    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
