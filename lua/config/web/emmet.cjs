// Only invoked by Ctrl-G e. Read text over stdin, including quotes and Unicode.
const { extract, default: expand } = require(process.argv[2] + '/emmet')
const { syntax, line, indent } = JSON.parse(require('node:fs').readFileSync(0, 'utf8'))
const type = ['html', 'jsx'].includes(syntax) ? 'markup' : 'stylesheet'
const match = extract(line, line.length, { type, lookAhead: false })
if (!match) process.exit(0)

try {
  const body = expand(match.abbreviation, {
    syntax,
    type,
    options: {
      'output.format': true,
      'output.indent': indent,
      'output.field': (index, text) => '${' + index + ':' + text + '}',
    },
  })
  // Emmet offsets count UTF-16 code units. Neovim columns count bytes.
  const start = Buffer.byteLength(line.slice(0, match.start))
  process.stdout.write(JSON.stringify({ start, body }))
} catch {
  // An incomplete abbreviation should leave the buffer alone.
}
