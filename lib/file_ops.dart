import 'parsers.dart';

/// Shell commands behind the file actions. Nothing here ever overwrites an existing item.
const storageRoot = '/storage/emulated/0';
const trashFolder = '$storageRoot/.AlterraSampah';

/// Folders Android or many apps depend on; they cannot be moved, renamed or deleted.
const _protected = {
  storageRoot,
  '$storageRoot/Android',
  '$storageRoot/Android/data',
  '$storageRoot/Android/media',
  '$storageRoot/Android/obb',
};

bool canModify(String path) =>
    path.startsWith('$storageRoot/') &&
    !path.split('/').contains('..') &&
    !_protected.contains(path);

String? nameError(String name) {
  if (name.trim().isEmpty || name == '.' || name == '..') return 'Nama tidak boleh kosong';
  if (name.contains('/') || name.contains('\n') || name.contains('\u0000')) {
    return 'Nama tidak boleh memuat "/"';
  }
  return null;
}

String parentOf(String path) => path.substring(0, path.lastIndexOf('/'));

/// True when [folder] is one of the sources or lies inside one.
bool isInside(String folder, List<String> sources) =>
    sources.any((source) => folder == source || folder.startsWith('$source/'));

// Prints a path in folder $1 for name $2 that is not taken: "a.txt", "a (1).txt", ...
const _unique = r'''unique() { t="$1/$2"; if [ -e "$t" ]; then case "$2" in ?*.*) b="${2%.*}"; e=".${2##*.}";; *) b="$2"; e="";; esac; i=1; while [ -e "$1/$b ($i)$e" ]; do i=$((i+1)); done; t="$1/$b ($i)$e"; fi; printf '%s' "$t"; }''';

String _each(List<String> sources, String folder, String action) =>
    '$_unique; for s in ${sources.map(shellQuote).join(' ')}; do '
    't="\$(unique ${shellQuote(folder)} "\${s##*/}")"; $action "\$s" "\$t" || exit 1; done';

String copyCommand(List<String> sources, String folder) => _each(sources, folder, 'cp -r');

String moveCommand(List<String> sources, String folder) => _each(sources, folder, 'mv');

String trashCommand(List<String> sources, {String trash = trashFolder}) =>
    'mkdir -p ${shellQuote(trash)} && touch ${shellQuote('$trash/.nomedia')} && '
    '{ ${moveCommand(sources, trash)}; }';

String deleteCommand(List<String> sources) => 'rm -rf -- ${sources.map(shellQuote).join(' ')}';

/// Gives trashed files their old name back, next to where they are now.
String restoreCommand(List<String> paths) => '$_unique; ${[
      for (final path in paths)
        if (parseTrashed(path.substring(path.lastIndexOf('/') + 1)) case final trashed?)
          't="\$(unique ${shellQuote(parentOf(path))} ${shellQuote(trashed.name)})"; '
              'mv ${shellQuote(path)} "\$t" || exit 1'
    ].join('; ')}';

String renameCommand(String source, String name) {
  final target = shellQuote('${parentOf(source)}/$name');
  return 'if [ -e $target ]; then echo "Nama sudah dipakai"; exit 1; fi; '
      'mv ${shellQuote(source)} $target';
}

String newFolderCommand(String folder, String name) => 'mkdir ${shellQuote('$folder/$name')}';

/// Total size in KB of the sources, as the last line of output.
String sizeCommand(List<String> sources) =>
    'du -skc ${sources.map(shellQuote).join(' ')} 2>/dev/null | tail -n 1';
