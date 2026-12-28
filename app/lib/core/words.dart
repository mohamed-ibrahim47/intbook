const _common = {
  'figure', 'fig', 'the', 'and', 'for', 'with', 'from', 'that', 'this', 'its', 'are', 'was', 'has', 'have', 'not', 'but', 'you', 'your', 'can', 'into',
  'when', 'how', 'what', 'one', 'two', 'all', 'each', 'using', 'use', 'example', 'between', 'which', 'then', 'than', 'they', 'their',
};

/// The words of [s] that say what it is about, plurals as singulars.
Set<String> wordsOf(String s) => {
      for (final w in s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
        if (w.length > 2 && !_common.contains(w)) w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.substring(0, w.length - 1) : w
    };
