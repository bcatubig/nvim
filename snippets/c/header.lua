-- The loader caches this file. Derive the guard when it knows the current buffer.
local function guard(context)
  local path = vim.api.nvim_buf_get_name(context.buf_id)
  local name = vim.fs.basename(path):upper():gsub('[^A-Z0-9]+', '_')
  if not name:match('^[A-Z]') then
    name = 'HEADER_' .. name:gsub('^_', '')
  end
  return {
    prefix = 'guard',
    desc = 'Include guard with an optional project prefix',
    body = {
      '#ifndef $1${2:' .. name .. '}',
      '#define $1$2',
      '',
      '$0',
      '',
      '#endif /* $1$2 */',
    },
  }
end

return {
  guard,
  {
    prefix = 'externc',
    desc = 'Expose C declarations to C++ callers',
    body = {
      '#ifdef __cplusplus',
      'extern "C" {',
      '#endif',
      '',
      '$0',
      '',
      '#ifdef __cplusplus',
      '}',
      '#endif',
    },
  },
}
