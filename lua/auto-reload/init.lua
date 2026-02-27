local uv = vim.uv or vim.loop
local watchers = {} -- buf -> { handle, timer }

local function stop_watcher(buf)
  local w = watchers[buf]
  if not w then return end
  pcall(function() w.handle:stop() end)
  pcall(function() w.handle:close() end)
  if w.timer then
    pcall(function() w.timer:stop() end)
    pcall(function() w.timer:close() end)
  end
  watchers[buf] = nil
end

local function start_watcher(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or not uv.fs_stat(path) then return end
  if watchers[buf] then return end

  local handle = uv.new_fs_event()
  if not handle then return end

  local timer = uv.new_timer()
  watchers[buf] = { handle = handle, timer = timer }

  handle:start(path, {}, function()
    -- Debounce: reset timer on every event
    timer:stop()
    timer:start(100, 0, vim.schedule_wrap(function()
      -- Guard: buffer must still be valid and loaded
      if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
        stop_watcher(buf)
        return
      end
      pcall(vim.cmd, "checktime")
    end))
  end)
end

local function setup()
  vim.o.autoread = true

  local group = vim.api.nvim_create_augroup("AutoReload", { clear = true })

  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
    group = group,
    callback = function(ev) start_watcher(ev.buf) end,
  })

  vim.api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(ev) stop_watcher(ev.buf) end,
  })

  vim.api.nvim_create_user_command("AutoReloadStatus", function()
    local lines = {}
    for buf, _ in pairs(watchers) do
      if vim.api.nvim_buf_is_valid(buf) then
        local name = vim.api.nvim_buf_get_name(buf)
        table.insert(lines, string.format("  buf %d: %s", buf, name))
      end
    end
    if #lines == 0 then
      print("AutoReload: no active watchers")
    else
      print("AutoReload: watching " .. #lines .. " file(s)")
      for _, l in ipairs(lines) do print(l) end
    end
  end, {})
end

return { setup = setup }
