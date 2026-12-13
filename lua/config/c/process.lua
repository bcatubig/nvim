-- Bound each tool invocation separately. A stalled translation unit should
-- not prevent checking the rest of the build.
return function(cmd, opts, done)
  local timeout = vim.g.c_analysis_timeout_ms
  if type(timeout) ~= 'number' or timeout < 1 then
    timeout = 120000
  end

  local timer
  local function on_exit(result)
    if timer then
      timer:close()
      timer = nil
      done(result)
    end
  end
  local ok, job = pcall(vim.system, cmd, opts, vim.schedule_wrap(on_exit))
  if not ok then
    return done(nil, tostring(job))
  end

  -- Older Neovim timeouts only send SIGTERM, which a stuck clangd can
  -- ignore. Finish once even if a descendant holds an output pipe open.
  timer = vim.defer_fn(function()
    if not timer then
      return
    end
    timer = nil
    if not job:is_closing() then
      job:kill('sigkill')
    end
    done(nil, ('%s timed out after %d ms'):format(cmd[1], timeout))
  end, timeout)
end
