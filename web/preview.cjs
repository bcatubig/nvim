// One loopback server per editor. Neovim sends a line on save and closes
// stdin on exit. No directory listings, project scripts or filesystem watcher.
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const { lookup } = require(process.argv[2] + '/mrmime')
const root = fs.realpathSync(process.argv[3])
const clients = new Set()
const events = '/__nvim_reload'
const reload = `<script>new EventSource('${events}').onmessage=()=>location.reload()</script>`

function allowed(file) {
  const parts = path.relative(root, file).split(path.sep)
  return !parts.some(part => part.startsWith('.') || part === 'node_modules') &&
    !/\.(j2|jinja2?)$/i.test(file)
}

const server = http.createServer(async (req, res) => {
  const reject = () => res.writeHead(404).end()
  if (req.headers.host !== '127.0.0.1:' + server.address().port ||
      !['GET', 'HEAD'].includes(req.method) || req.headers['sec-fetch-site'] === 'cross-site') {
    return reject()
  }
  res.setHeader('Cache-Control', 'no-store')
  if (req.url === events) {
    res.writeHead(200, { 'Content-Type': 'text/event-stream' })
    res.write(': connected\n\n')
    clients.add(res)
    res.on('close', () => clients.delete(res))
    return
  }
  try {
    const url = decodeURIComponent(req.url.split('?')[0])
    let file = path.resolve(root, '.' + url)
    if (url.endsWith('/')) file = path.join(file, 'index.html')
    if (!allowed(file)) return reject()
    file = await fs.promises.realpath(file)
    if (!allowed(file) || !(await fs.promises.stat(file)).isFile()) return reject()
    const mime = lookup(file)
    if (!mime) return reject()
    res.setHeader('Content-Type', mime)
    if (mime === 'text/html') {
      const html = await fs.promises.readFile(file, 'utf8')
      res.end(/<\/body>/i.test(html) ? html.replace(/<\/body>/i, reload + '$&') : html + reload)
    } else {
      fs.createReadStream(file).on('error', () => res.destroy()).pipe(res)
    }
  } catch {
    reject()
  }
})

server.listen(0, '127.0.0.1', () => console.log(server.address().port))
process.stdin.on('data', () => {
  for (const client of clients) client.write('data: reload\n\n')
})
process.stdin.on('end', () => process.exit(0))
