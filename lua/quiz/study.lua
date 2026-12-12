-- What to study: the techniques that the latest result of every task tried
-- shows a gap in, the one to take up first at the top.
local A = require('quiz.analyze')
local C = require('quiz.challenges')

local M = {}

-- How much of a task its latest result missed: 0 for par without a hint, 1
-- for a skip.
local function missed(last)
  return 1 - math.min(A.points[last.status] or 0, last.hint and 0.5 or 1)
end

-- What the quiz saw of a technique, in the tasks whose keys were kept. Each
-- is a statement of what was typed, not of why, and comes with what to do next:
--   never  read first, then drill
--   some   it is known: drill
--   over   it is used: compare the keys with the steps
local function evidence(row)
  if row.known == 0 then
    return nil
  elseif row.used == 0 then
    return 'never'
  elseif row.used < row.known then
    return 'some'
  end
  return 'over'
end

--- The techniques to study, as rows, the first to take up first:
---   technique  an entry of A.techniques
---   weight     how much was missed in the tasks counted against it
---   misses     those tasks, as { task, last }, the worst first
---   tried      how many of its tasks have a result
---   known      how many of those have their keys kept
---   used       in how many of those it was used
---   evidence   'never', 'some', 'over', or nil when no keys were kept
---   help       :help tags of its tasks
---
--- A miss counts against the main technique of its task. It counts against
--- the second one only when the keys show that it was not used.
---
--- The order: the tier first, then how much was missed, then the order of
--- A.techniques.
---@param kept table<string, table> the latest results, from Store.tasks()
function M.list(kept)
  local rows = {}
  for order, technique in ipairs(A.techniques) do
    local row = {
      technique = technique,
      order = order,
      weight = 0,
      misses = {},
      tried = 0,
      known = 0,
      used = 0,
      help = {},
    }
    for _, task in ipairs(C.list) do
      local last = kept[task.id]
      local main = task.tech[1] == technique.id
      if last and vim.list_contains(task.tech, technique.id) then
        row.tried = row.tried + 1
        local used = last.used and vim.list_contains(last.used, technique.id)
        if last.used then
          row.known = row.known + 1
          row.used = row.used + (used and 1 or 0)
        end
        local weight = missed(last)
        if weight > 0 and (main or (last.used and not used)) then
          row.weight = row.weight + weight
          row.misses[#row.misses + 1] =
            { task = task, last = last, weight = weight, order = #row.misses }
        end
        for _, tag in ipairs(main and task.help or {}) do
          if not vim.list_contains(row.help, tag) then
            row.help[#row.help + 1] = tag
          end
        end
      end
    end
    if row.weight > 0 then
      row.evidence = evidence(row)
      table.sort(row.misses, function(a, b)
        return a.weight == b.weight and a.order < b.order or a.weight > b.weight
      end)
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b)
    if a.technique.tier ~= b.technique.tier then
      return a.technique.tier < b.technique.tier
    elseif a.weight ~= b.weight then
      return a.weight > b.weight
    end
    return a.order < b.order
  end)
  return rows
end

return M
