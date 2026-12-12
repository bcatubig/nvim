-- The quiz tasks.
--
-- Fields of a task:
--   id      stable name; the history of runs is keyed on it
--   skill   id of an entry in M.skills
--   task    what to do, in one or two sentences
--   start   the lines of the buffer at the start
--   goal    the lines to reach (an editing task)
--   target  where to move the cursor (a moving task), given like `cursor`;
--           { line } alone accepts any column
--   cursor  where the cursor starts: { line, col } with a 0-based col, or
--           { line, 'text', offset } for a place inside the first 'text'
--   keys    the par solution in <> notation (write < as <lt>); par is its length.
--           It is the technique the task teaches, not always the fewest keys.
--   why     one line on the par solution
--   steps   the par keys split into commands, to read one at a time:
--           { keys, what it does }. Joined, they are `keys`. Each should end
--           where a command ends, as the text after it is found by running
--           the keys so far. Left out when par is one command; a change
--           with the text it types, like ci"ok<Esc>, is one.
--   reason  why this way: the rule behind the solution and when to reach for
--           it, in three or four sentences. When another solution ties with
--           par on keys, it says which is quicker to think of.
--   also    other good solutions: { keys, why, when }. `when` says when it
--           is the better choice and, of one shorter than par, why par is
--           still the one to learn, or that it is not.
--   hint    shown on ZH: names the feature, not the keys
--   help    :help tags to read
--   tech    techniques the short solutions rest on (ids from analyze.lua), the
--           main one first: the one the par solution teaches. Every task has one.
--   needs   the global a plugin defines; without it the task is left out
--   opts    buffer options for this task
--
-- Within a skill, the first task is the one the short quiz uses.
local A = require('quiz.analyze')

local M = {}

M.skills = {
  { id = 'line', name = 'Moving within a line' },
  { id = 'file', name = 'Moving around a file' },
  { id = 'operator', name = 'Operator + motion' },
  { id = 'object', name = 'Text objects' },
  { id = 'repeat', name = 'Repeating a change' },
  { id = 'block', name = 'One edit on many lines' },
  { id = 'rewrite', name = 'Reshaping lines (macros, regex groups)' },
  { id = 'replace', name = 'Search and replace' },
  { id = 'register', name = 'Copying, moving and registers' },
  { id = 'ex', name = 'Line commands (:g, :v, :sort)' },
  { id = 'small', name = 'Small edits (case, numbers, join, indent)' },
  { id = 'surround', name = 'Surround and comment' },
  { id = 'mini', name = 'mini.nvim operators' },
}

function M.skill_name(id)
  for _, skill in ipairs(M.skills) do
    if skill.id == id then
      return skill.name
    end
  end
  return id
end

-- A { line, col } from { line, col }, { line } or { line, 'text', offset }.
local function position(lines, pos)
  if type(pos[2]) ~= 'string' then
    return pos
  end
  local col = lines[pos[1]]:find(pos[2], 1, true)
  assert(col, ('quiz: no "%s" on line %d'):format(pos[2], pos[1]))
  return { pos[1], col - 1 + (pos[3] or 0) }
end

--- Works out the positions and the par of a task, once: `cursor` and `target`
--- become { line, col }, `solution` is the par keys by name and `par` their
--- number.
function M.prepare(task)
  if not task.par then
    task.cursor = position(task.start, task.cursor)
    task.target = task.target and position(task.start, task.target)
    task.solution = A.parse(task.keys)
    task.par = #task.solution
  end
  return task
end

local by_id

--- The task with this id, prepared. Nil when there is none.
function M.get(id)
  if not by_id then
    by_id = {}
    for _, task in ipairs(M.list) do
      by_id[task.id] = task
    end
  end
  return by_id[id] and M.prepare(by_id[id])
end

--- Whether the plugin a task is about is installed.
function M.available(task)
  return not task.needs or _G[task.needs] ~= nil
end

--- The tasks that are available, in rounds: one task of each skill, then the
--- second of each, and so on. Stopping early still samples every skill.
function M.in_rounds(max_rounds)
  local by_skill = {}
  for _, task in ipairs(M.list) do
    if M.available(task) then
      by_skill[task.skill] = by_skill[task.skill] or {}
      table.insert(by_skill[task.skill], task)
    end
  end
  local tasks, round = {}, 1
  while round <= (max_rounds or math.huge) do
    local before = #tasks
    for _, skill in ipairs(M.skills) do
      tasks[#tasks + 1] = (by_skill[skill.id] or {})[round]
    end
    if #tasks == before then
      break
    end
    round = round + 1
  end
  return tasks
end

--- The available tasks that list a technique, the main one or not.
function M.with_technique(id)
  return vim.tbl_filter(function(task)
    return vim.list_contains(task.tech, id)
  end, M.in_rounds())
end

M.warmup = {
  id = 'warmup',
  task = 'Warm-up, not scored. Delete the word "not".',
  start = { 'This quiz is not hard.' },
  goal = { 'This quiz is hard.' },
  cursor = { 1, 0 },
  keys = '3wdw',
  why = 'three words along, then delete a word',
  hint = 'Move to the word, then delete it with a word motion.',
}

M.list = {
  -- Moving within a line

  {
    id = 'line-find',
    skill = 'line',
    task = 'Move to the second opening parenthesis on the line.',
    start = { '    return this.cache.get(key) ?? this.loader.load(key, opts);' },
    cursor = { 1, 'return', 0 },
    target = { 1, 'load(', 4 },
    keys = '2f(',
    why = 'f jumps to a character on the line, and takes a count',
    reason = 'f moves to the next place a character occurs on the line, and a count picks which one: '
      .. '2f( is the second ( after the cursor. It never leaves the line, so it cannot overshoot '
      .. 'into the next one. Reach for it whenever you can name the character you want to land on; '
      .. 't stops one short of it, and F and T look backwards. The other solution costs the same '
      .. 'three keys and is the quicker one to think of: there is nothing to count before you move.',
    also = {
      {
        'f(;',
        '; repeats the last f',
        'The better choice when the target is too far along to count at a glance: jump, look, and '
          .. 'press ; until you are there. A , goes back when you overshoot.',
      },
    },
    hint = 'One command jumps to a character on the line, and it takes a count.',
    help = { 'f', ';' },
    tech = { 'find' },
  },
  {
    id = 'line-word',
    skill = 'line',
    task = 'Move to the start of taxRate.',
    start = { 'const result = computeTotal(items, taxRate, discount);' },
    cursor = { 1, 0 },
    target = { 1, 'taxRate', 0 },
    keys = '4W',
    why = 'W moves by space-separated WORDs, so punctuation does not slow it down',
    reason = 'W moves to the start of the next WORD, and a WORD is whatever stands between spaces: '
      .. 'computeTotal(items, is one WORD, where w needs four moves to get past it. A count '
      .. 'repeats the move, so 4W is four WORDs on. Reach for W, B and E when the line is '
      .. 'dense with punctuation and the place you want comes after a space; w, b and e are '
      .. 'for stopping inside it.',
    also = {
      {
        'f,w',
        'to the comma, then one word on',
        'The better choice when spotting a landmark is quicker than counting WORDs: here the '
          .. 'comma before taxRate. One key more, and nothing to count.',
      },
    },
    hint = 'There is a word motion that only stops after spaces. Give it a count.',
    help = { 'W', 'count' },
    tech = { 'count' },
  },
  {
    id = 'line-match',
    skill = 'line',
    task = 'Move to the parenthesis that closes the one under the cursor.',
    start = { 'if (isValid(user.profile(settings.get("mode"))) && ready) {' },
    cursor = { 1, '(', 0 },
    target = { 1, ') {', 0 },
    keys = '%',
    why = '% jumps to the matching bracket',
    reason = '% jumps from a bracket to the one that pairs with it, and it does the counting of '
      .. 'the nested pairs in between. It works on ( ), [ ] and { }, across lines too, and '
      .. 'from anywhere before a bracket on the line: it goes to the next one first. Reach for '
      .. 'it to see where a call or a block ends, and after an operator: d% deletes the whole '
      .. 'bracketed part.',
    also = {
      {
        '$F)',
        'to the end of the line, then back to the last )',
        'Right here only because the closing parenthesis is the last ) on the line. It is a '
          .. 'guess about the text, where % follows the pairs. Use it when you want the last ) of '
          .. 'a line whatever it closes.',
      },
    },
    hint = 'One key jumps between a bracket and its match.',
    help = { '%' },
    tech = { 'match' },
  },

  -- Moving around a file

  {
    id = 'file-star',
    skill = 'file',
    task = 'Move to the next place the name under the cursor (retries) is used.',
    start = {
      'import os',
      '',
      'def connect(host, port, retries):',
      '    client = Client(host, port)',
      '    client.timeout = 30',
      '    return client',
      '',
      'def main():',
      '    host = os.environ["HOST"]',
      '    port = int(os.environ["PORT"])',
      '    client = connect(host, port, retries=3)',
      '    client.send("ping")',
    },
    cursor = { 3, 'retries', 0 },
    target = { 11, 'retries', 0 },
    keys = '*',
    why = '* searches forward for the word under the cursor',
    reason = '* searches forward for the whole word under the cursor, so it finds retries and '
      .. 'would not stop inside a longer name. # does the same backwards, and n and N then go '
      .. 'from match to match. Reach for it when you are already on the name you want to '
      .. 'follow: there is nothing to type and nothing to mistype.',
    also = {
      {
        '/retr<CR>',
        'a search, with enough letters to skip "return"',
        'The better choice when the cursor is not on the word, or when you want part of a '
          .. 'name: a search finds any text you can type. Type just enough to tell it from the '
          .. 'rest; here "ret" would stop at "return" first.',
      },
    },
    hint = 'One key searches for the word under the cursor.',
    help = { 'star' },
    tech = { 'search' },
  },
  {
    id = 'file-line',
    skill = 'file',
    task = 'The error is on line 14. Go there.',
    start = {
      'version: 2',
      'services:',
      '  web:',
      '    image: nginx:1.27',
      '    ports:',
      '      - "80:80"',
      '    depends_on:',
      '      - api',
      '  api:',
      '    build: ./api',
      '    environment:',
      '      LOG_LEVEL: info',
      '      DATABASE_URL: postgres://db/app',
      '      WORKERS: "four"',
      '    restart: always',
      '  db:',
      '    image: postgres:16',
      '    volumes:',
      '      - data:/var/lib/postgresql',
    },
    cursor = { 1, 0 },
    target = { 14 },
    keys = '14G',
    why = 'a count before G is a line number',
    reason = 'A count before G is a line number: 14G goes to line 14, and G alone to the last '
      .. 'line. gg takes a count the same way. Reach for it whenever something hands you a '
      .. 'line number: a compiler error, a stack trace, a review comment. It is a jump, so '
      .. 'Ctrl-O takes you back to where you were.',
    also = {
      {
        ':14<CR>',
        'a bare line number is an Ex command',
        'One key more for the same move. It is the form to know for ranges, as in :14,20d, '
          .. 'and it is at hand when you are typing a command anyway.',
      },
    },
    hint = 'The go-to-line command takes the line number as a count.',
    help = { 'G', ':range' },
    tech = { 'count' },
  },
  {
    id = 'file-para',
    skill = 'file',
    task = 'Move to the empty line after this function.',
    start = {
      'def load(path):',
      '    with open(path) as f:',
      '        raw = f.read()',
      '    rows = raw.splitlines()',
      '    rows = [r.strip() for r in rows]',
      '    rows = [r for r in rows if r]',
      '    header = rows[0].split(",")',
      '    body = rows[1:]',
      '    body = [r.split(",") for r in body]',
      '    body = [r for r in body if len(r) == len(header)]',
      '    return header, body',
      '',
      'def save(path, header, body):',
      '    with open(path, "w") as f:',
      '        f.write(",".join(header))',
    },
    cursor = { 1, 0 },
    target = { 12 },
    keys = '}',
    why = '} moves to the next blank line',
    reason = '} moves forward to the next blank line and { back to the one before: a paragraph at '
      .. 'a time. In code that is usually the end of a function or of a group of statements, '
      .. 'so one key crosses eleven lines here. Reach for it to move in big steps, and after '
      .. 'an operator: d} deletes to the end of the paragraph.',
    also = {
      {
        '12G',
        'by line number',
        'The better choice when you know the line number and a blank line on the way would '
          .. 'stop }. Here you would have to read the number off the screen first.',
      },
    },
    hint = 'One key moves forward to the next blank line.',
    help = { '}' },
    tech = { 'para' },
  },

  -- Operator + motion

  {
    id = 'op-till',
    skill = 'operator',
    task = 'Remove the last two arguments.',
    start = { 'logger.warn("retrying request", attempt, maxAttempts)' },
    goal = { 'logger.warn("retrying request")' },
    cursor = { 1, 0 },
    keys = 'f,dt)',
    why = 'to the first comma, then delete up to (not including) the )',
    steps = {
      { 'f,', 'to the first comma, where the part to remove begins' },
      { 'dt)', 'delete from here up to the ), which stays' },
    },
    reason = 'An operator acts on the text that a motion crosses: stand where the text begins, '
      .. 'then name where it ends. t) is the motion up to, but not onto, the next ). With d it '
      .. 'removes everything before the parenthesis and leaves it standing. Reach for dt and '
      .. 'ct whenever the text to go ends just before a character you can name; df and cf take '
      .. 'that character too.',
    hint = 'Jump to the first comma, then delete up to a character.',
    help = { 't', 'd' },
    tech = { 'find', 'operator' },
  },
  {
    id = 'op-file',
    skill = 'operator',
    task = 'Delete from this line to the end of the file.',
    start = {
      '# Changelog',
      '',
      '## 2.4.0',
      '- Faster startup',
      '',
      '## 2.3.0',
      '- Fixed a crash on empty input',
      '',
      '## 2.2.0',
      '- First public release',
    },
    goal = { '# Changelog', '', '## 2.4.0', '- Faster startup', '' },
    cursor = { 6, 0 },
    keys = 'dG',
    why = 'd takes any motion; G goes to the last line',
    reason = 'd takes any motion, and G is the motion to the last line. G moves by lines, so dG '
      .. 'takes whole lines: this one and all below it, wherever on the line the cursor is. '
      .. 'Reach for an operator with a big motion whenever you can say where the text ends: '
      .. 'dgg to the top of the file, d} to the end of the paragraph, and the same with c and '
      .. 'y.',
    also = {
      {
        'VGd',
        'the same, selected first',
        'One key more, and you see the selection before you delete it. The better choice when '
          .. 'you are not sure where the motion ends; once you trust it, leave the V out.',
      },
    },
    hint = 'd takes any motion, including the one that goes to the last line.',
    help = { 'd', 'G' },
    tech = { 'operator' },
  },
  {
    id = 'op-count',
    skill = 'operator',
    task = 'Delete "ever under any circumstances".',
    start = { 'Please do not ever under any circumstances push directly to main.' },
    goal = { 'Please do not push directly to main.' },
    cursor = { 1, 'ever', 0 },
    keys = 'd4w',
    why = 'delete four words',
    reason = 'A count before a motion repeats it, and the operator takes the counted motion whole: '
      .. 'd4w deletes four words, each with the space after it. Reach for it when the words '
      .. 'are few enough to count at a glance. The other solution costs the same three keys. '
      .. 'Counting four words is quicker than checking that no p comes before push, so the '
      .. 'count is the one to think of first here; from five or six words up it is the other '
      .. 'way round.',
    also = {
      {
        'dtp',
        'delete up to the p of "push"',
        'The better choice when there are more words than you can count at a glance: name the '
          .. 'letter where the deletion stops. Check that the letter does not come earlier in the '
          .. 'stretch, or t stops short.',
      },
    },
    hint = 'd with a counted word motion, or d up to a character.',
    help = { 'd', 'count', 'w' },
    tech = { 'count', 'operator' },
  },

  -- Text objects

  {
    id = 'obj-quote',
    skill = 'object',
    task = 'Change the text inside the quotes to ok.',
    start = { '    status = "failed: connection refused by upstream"' },
    goal = { '    status = "ok"' },
    cursor = { 1, 4 },
    keys = 'ci"ok<Esc>',
    why = 'i" is the text inside the quotes; it works from anywhere before them on the line',
    reason = 'A text object names a piece of text by what it is, not by where the cursor is: i" is '
      .. 'what stands between the quotes, and a" takes the quotes too. c removes it and leaves '
      .. 'you in Insert mode to type the new text. On a line, the quote objects also work from '
      .. 'before the string, so there is no need to move there first. Reach for an operator '
      .. 'with an object whenever the thing to change has edges: quotes, brackets, a word, a '
      .. 'paragraph. The whole change is one that . can repeat on the next string.',
    also = {
      {
        'f"lct"ok<Esc>',
        'the same with motions',
        'The same change spelled out with motions: three keys more, and it only works from '
          .. 'before the string. Worth having for text that ends at a character no object knows, '
          .. 'such as a semicolon, where ct; does it. Between quotes, the object is the one to '
          .. 'use.',
      },
    },
    hint = 'A text object selects what is inside a pair of quotes.',
    help = { 'iquote', 'text-objects' },
    tech = { 'object' },
  },
  {
    id = 'obj-block',
    skill = 'object',
    needs = 'MiniAi',
    task = 'Empty the function body, leaving {} on the first line.',
    start = {
      'function reset() {',
      '  this.items = [];',
      '  this.total = 0;',
      '  this.dirty = false;',
      '}',
    },
    goal = { 'function reset() {}' },
    cursor = { 3, 'total', 0 },
    keys = 'di}',
    why = 'i} is everything between the braces around the cursor (with mini.ai, line breaks too)',
    reason = 'i} is everything between the braces around the cursor, however many lines that is, '
      .. 'and a} takes the braces as well. With mini.ai, as here, deleting it closes up the '
      .. 'line breaks too, so the braces end up side by side. Reach for it from anywhere '
      .. 'inside a block: you do not have to find its first or its last line. i) and i] do the '
      .. 'same in calls and lists.',
    also = {
      {
        'kd2jkJx',
        'delete the three lines, join, remove the space',
        'The long way, for when no object fits: delete the three lines, join the two that are '
          .. 'left, remove the space that J puts in. More than twice the keys, and each of them '
          .. 'depends on where the cursor is.',
      },
    },
    hint = 'A text object selects what is inside a pair of braces, across lines.',
    help = { 'i}', 'text-objects' },
    tech = { 'object' },
  },
  {
    id = 'obj-tag',
    skill = 'object',
    task = 'Change the link text to Docs.',
    start = { '<li class="item"><a href="/docs/install">Installation guide (old)</a></li>' },
    goal = { '<li class="item"><a href="/docs/install">Docs</a></li>' },
    cursor = { 1, 'guide', 0 },
    keys = 'citDocs<Esc>',
    why = 'it is the text inside the enclosing tag pair',
    reason = 'it is the text between an opening tag and the closing tag that pairs with it, and at '
      .. 'takes both tags as well. It finds the pair around the cursor, here <a> and </a>, so '
      .. 'it does not matter where in the link text you stand: c removes the text and leaves '
      .. 'you typing the new one. Reach for it in HTML, JSX and XML, where the text you want is '
      .. 'rarely on a line of its own.',
    also = {
      {
        'T>ct<lt>Docs<Esc>',
        'the same with motions',
        'The same with motions: back to just after the >, then change up to the <. Two keys '
          .. 'more, and it breaks when the text itself holds a > or a <. For tags, the object is '
          .. 'the one to use.',
      },
    },
    hint = 'A text object selects what is inside an HTML tag pair.',
    help = { 'it', 'tag-blocks' },
    tech = { 'object' },
  },
  {
    id = 'obj-arg',
    skill = 'object',
    needs = 'MiniAi',
    task = 'Remove the last argument.',
    start = { 'resize(image, width, height, keepAspect)' },
    goal = { 'resize(image, width, height)' },
    cursor = { 1, 'keepAspect', 4 },
    keys = 'daa',
    why = 'aa (mini.ai) is one argument with its comma',
    reason = 'aa is the object of mini.ai for one argument together with the comma that goes with '
      .. 'it. Deleting it leaves the list well formed, with no stray comma, whichever argument '
      .. 'it was. ia is the argument alone, for changing it. Reach for them in calls, lists '
      .. 'and tables: anywhere things are separated by commas inside brackets.',
    also = {
      {
        'F,dt)',
        'the same with motions',
        'What you would type without mini.ai, and only right for the last argument: back to '
          .. 'the comma, then delete up to the ). For an argument in the middle the motions '
          .. 'differ; aa is the same three keys everywhere.',
      },
    },
    hint = 'mini.ai adds a text object for one function argument, comma included.',
    help = { 'MiniAi-builtin-textobjects' },
    tech = { 'object' },
  },

  -- Repeating a change

  {
    id = 'rep-dot',
    skill = 'repeat',
    task = 'Empty all three quoted values.',
    start = {
      'name = "Ada Lovelace"',
      'email = "ada@example.com"',
      'role = "administrator"',
    },
    goal = { 'name = ""', 'email = ""', 'role = ""' },
    cursor = { 1, 0 },
    keys = 'di"j.j.',
    why = 'make the change once, then . repeats it on each line',
    steps = {
      {
        'di"',
        'delete inside the quotes. From the start of the line, the object finds them by '
          .. 'itself',
      },
      { 'j.', 'down a line, and repeat the change: . runs di" again, on the quotes of that line' },
      { 'j.', 'and once more' },
    },
    reason = '. repeats the last change, whole: the operator together with what it acted on. So '
      .. 'make the first change in a form that still fits the next place. di" fits every line '
      .. 'here, where a counted x would only fit the first. Reach for it when the same change '
      .. 'is wanted in a handful of places you can get to quickly: it costs one key each, and '
      .. 'you see each one happen.',
    also = {
      {
        ':%s/".*"/""/<CR>',
        'a substitute over the file',
        'Nearly twice the keys for three lines, but the number does not grow with the file. '
          .. 'The better choice from about ten places up, or when they are too far apart to walk '
          .. 'between.',
      },
    },
    hint = 'Do it once with a text object, then repeat the change on the next lines.',
    help = { '.', 'iquote' },
    tech = { 'dot', 'object' },
  },
  {
    id = 'rep-find',
    skill = 'repeat',
    task = 'Turn every - in the class name into _.',
    start = { 'css_class = "nav-item-link-active"' },
    goal = { 'css_class = "nav_item_link_active"' },
    cursor = { 1, 0 },
    keys = 'f-r_;.;.',
    why = '; repeats the jump and . repeats the change',
    steps = {
      { 'f-', 'to the first -' },
      { 'r_', 'replace it with _' },
      { ';.', '; repeats the jump to the next -, and . repeats the replacement' },
      { ';.', 'and again, for the last one' },
    },
    reason = 'Two kinds of repeat work side by side: ; repeats the last f, and . repeats the last '
      .. 'change. A move is not a change, so the jump in between does not disturb what . '
      .. 'repeats. Once the first place is done, each further one costs two keys and no '
      .. 'thought. Reach for the pair when the places are on one line and you want to look at '
      .. 'each before you change it.',
    also = {
      {
        ':s/-/_/g<CR>',
        'a substitute on the line',
        'One key more here, and it does not grow with the number of dashes: the better choice '
          .. 'from four or five of them up. It changes every - on the line, so it is only right '
          .. 'when none is to stay.',
      },
    },
    hint = 'Replace one character, then alternate "repeat the jump" and "repeat the change".',
    help = { ';', '.' },
    tech = { 'dot', 'find' },
  },
  {
    id = 'rep-cgn',
    skill = 'repeat',
    task = 'Rename the variable count to n. Leave the string "count" alone.',
    start = {
      'let count = 0;',
      'count += items.length;',
      'console.log("count", count);',
      'return count;',
    },
    goal = {
      'let n = 0;',
      'n += items.length;',
      'console.log("count", n);',
      'return n;',
    },
    cursor = { 1, 'count', 0 },
    keys = '*Ncgnn<Esc>.nn..',
    why = 'cgn changes the next match; . does the next one, n skips one',
    steps = {
      {
        '*',
        'search for the word under the cursor. This sets the search pattern, and jumps to the '
          .. 'next match',
      },
      { 'N', 'back to the first match' },
      { 'cgnn<Esc>', 'change the next match, which is the one under the cursor, to n' },
      { '.', 'repeat: it goes to the match after the cursor, on line 2, and changes it' },
      { 'n', 'on to the next match: the one inside the string, which is to stay' },
      { 'n', 'leave it, and go on to the one after' },
      { '.', 'change this one' },
      { '.', 'and the last, on line 4' },
    },
    reason = 'gn is the next match of the last search, as a text object. cgn changes it, and since '
      .. 'the object is "the next match", . goes on to the following match and changes that: '
      .. 'one key that both moves and changes, while n alone moves on without changing. * sets '
      .. 'the search to the whole word, and N comes back to the first match. Reach for it to '
      .. 'rename something in some places but not all, looking at each as you go.',
    also = {
      {
        ':%s/count/n/gc<CR>yynyy',
        'a substitute that asks at each match',
        'The c flag asks at every match: y changes it, n leaves it. More keys here, but the '
          .. 'questions come to you. The better choice when the matches are many, or spread over a '
          .. 'long file.',
      },
    },
    hint = 'Search for the word, change "the next match" as a text object, then repeat or skip.',
    help = { 'gn', '.' },
    tech = { 'dot', 'search' },
  },

  -- One edit on many lines

  {
    id = 'block-insert',
    skill = 'block',
    task = 'Make it a list: put "- " in front of every line.',
    start = {
      'buy milk',
      'call the plumber',
      'renew passport',
      'book flights',
      'water the plants',
    },
    goal = {
      '- buy milk',
      '- call the plumber',
      '- renew passport',
      '- book flights',
      '- water the plants',
    },
    cursor = { 1, 0 },
    keys = '<C-v>GI- <Esc>',
    why = 'a Visual block down the first column, then I inserts on every line',
    steps = {
      {
        '<C-v>G',
        'start a Visual block and take it to the last line: a column one character wide',
      },
      {
        'I- <Esc>',
        'insert at the left edge of the block. The text shows on the first line while you '
          .. 'type, and goes on every line when you leave Insert mode',
      },
    },
    reason = 'Visual block mode selects a rectangle, and I on a block inserts the same text in '
      .. 'front of it on every line. It is the direct way to edit a column: you point at the '
      .. 'lines instead of describing them. Reach for it when the lines are next to each other '
      .. 'and the place lines up. When they are scattered, or the place differs from line to '
      .. 'line, use a substitute or :norm.',
    also = {
      {
        ':%s/^/- /<CR>',
        'substitute the start of each line',
        'The better choice when the lines are many, or are picked by a range or a pattern, as '
          .. 'in :g/TODO/s/^/- /. ^ matches the start of a line, so nothing is replaced: the text '
          .. 'is put there.',
      },
      {
        ':%norm I- <CR>',
        'run a Normal command on each line',
        'Runs Normal mode keys on every line of the range. The better choice when the edit is '
          .. 'more than an insert, as any keys will do. The keys end with the command, so the '
          .. '<Esc> can be left out.',
      },
    },
    hint = 'Select a column with Visual block mode, then insert at its left edge.',
    help = { 'v_b_I', 'CTRL-V' },
    tech = { 'vblock' },
  },
  {
    id = 'block-append',
    skill = 'block',
    task = 'Add a comma at the end of every line.',
    start = { '"alpha"', '"beta-long-name"', '"gamma"', '"delta-x"' },
    goal = { '"alpha",', '"beta-long-name",', '"gamma",', '"delta-x",' },
    cursor = { 1, 0 },
    keys = '<C-v>G$A,<Esc>',
    why = '$ extends the block to the end of every line, however long',
    steps = {
      { '<C-v>G', 'a Visual block from the first line to the last' },
      { '$', 'stretch it to the end of every line, each to its own end' },
      {
        'A,<Esc>',
        'append after the block: the comma goes on every line when you leave Insert mode',
      },
    },
    reason = 'A block is a rectangle, so its right edge would cut through the longer lines. $ '
      .. 'changes that: the block then runs to the end of each line, however long, and A '
      .. 'appends there. Reach for it to put the same text at the end of lines that sit '
      .. 'together. Without the $, A appends in one column and pads the shorter lines with '
      .. 'spaces to reach it.',
    also = {
      {
        'A,<Esc>j.j.j.',
        'append once, then repeat',
        'Append once, then go down and repeat. Three keys more for four lines, and two more '
          .. 'for each further line. Fine for two or three, and the only one of the three that '
          .. 'lets you leave a line out as you go.',
      },
      {
        ':%s/$/,/<CR>',
        'substitute the end of each line',
        'The better choice when the lines are many, or are picked by a range or a pattern. $ '
          .. 'matches the end of a line, so nothing is replaced: the comma is put there.',
      },
    },
    hint = 'A Visual block can reach the end of every line before you append.',
    help = { 'v_b_A', 'v_$' },
    tech = { 'vblock' },
  },
  {
    id = 'block-delete',
    skill = 'block',
    task = 'Remove the timestamps.',
    start = {
      '[12:01:07] started worker',
      '[12:01:09] loaded 42 jobs',
      '[12:01:15] job 17 failed',
      '[12:02:31] retrying job 17',
      '[12:02:40] all jobs done',
    },
    goal = {
      'started worker',
      'loaded 42 jobs',
      'job 17 failed',
      'retrying job 17',
      'all jobs done',
    },
    cursor = { 1, 0 },
    keys = '<C-v>GEld',
    why = 'a Visual block over the timestamp column, deleted in one go',
    steps = {
      { '<C-v>G', 'a Visual block from the first line to the last' },
      { 'El', 'widen it over the timestamp: E to its closing ], l onto the space after it' },
      { 'd', 'delete the rectangle' },
    },
    reason = 'A block follows columns, not text: the timestamps are all the same width, so one '
      .. 'rectangle covers them on every line. Any operator then works on the block; d removes '
      .. 'it, and the rest of each line closes up. Reach for it when what you want gone lines '
      .. 'up in columns. When the widths differ from line to line a rectangle cannot follow '
      .. 'them: use one of the other two.',
    also = {
      {
        ':%norm dW<CR>',
        'delete the first WORD of each line',
        'Deletes the first WORD of every line, whatever its width. The better choice when the '
          .. 'timestamps are not all the same length, or the lines are too many to select by eye.',
      },
      {
        'dWj.j.j.j.',
        'delete once, then repeat',
        'Delete once, then go down and repeat. Twice the keys for five lines, but it needs '
          .. 'nothing beyond dW and . and it lets you skip a line. Fine for two or three.',
      },
    },
    hint = 'Select the timestamps as a rectangle and delete it.',
    help = { 'blockwise-operators', 'CTRL-V' },
    tech = { 'vblock' },
  },

  -- Reshaping lines

  {
    id = 'rw-swap',
    skill = 'rewrite',
    task = 'Rewrite each line as "First Last".',
    start = { 'Lovelace, Ada', 'Hopper, Grace', 'Liskov, Barbara', 'Hamilton, Margaret' },
    goal = { 'Ada Lovelace', 'Grace Hopper', 'Barbara Liskov', 'Margaret Hamilton' },
    cursor = { 1, 0 },
    keys = 'qadt,A <Esc>p0xxjq3@a',
    why = 'record the edit on one line as a macro, then replay it three times',
    steps = {
      { 'qa', 'start recording into register a' },
      { 'dt,', 'delete up to the comma: the last name is now in the unnamed register' },
      { 'A <Esc>', 'append a space at the end of the line' },
      { 'p', 'put the last name after it' },
      { '0xx', 'back to the start of the line, and delete the comma and the space' },
      { 'j', 'down a line, so that the macro ends where its next run begins' },
      { 'q', 'stop recording' },
      { '3@a', 'run the macro three times, once for each line that is left' },
    },
    reason = 'A macro is the tool when several lines need the same edit and no single command '
      .. 'does it. Record the edit once with motions that fit every line (dt, and 0 and A, not a '
      .. 'counted move like 9l), end on the line where the next run should start, and replay it '
      .. 'with a count. The j before the closing q is what makes 3@a work. When a motion fails on '
      .. 'a line that differs, the macro stops there, which protects the lines below it.',
    also = {
      {
        [[:%s/\v(\w+), (\w+)/\2 \1<CR>]],
        'a substitute with two groups, swapped',
        'More keys, but there is nothing to record and it cannot stop half way. The better '
          .. 'choice for hundreds of lines, or when you can write the pattern straight off. \\v '
          .. 'makes ( and + special, so the groups need no backslashes.',
      },
    },
    hint = 'Record the edit for one line as a macro and replay it, or use a regex with two groups.',
    help = { 'recording', '@', 'sub-replace-special' },
    tech = { 'macro' },
  },
  {
    id = 'rw-pairs',
    skill = 'rewrite',
    task = 'Fold each name/size pair into one line, like: alpha = 3',
    start = {
      'name: alpha',
      'size: 3',
      '',
      'name: beta',
      'size: 7',
      '',
      'name: gamma',
      'size: 2',
    },
    goal = { 'alpha = 3', '', 'beta = 7', '', 'gamma = 2' },
    cursor = { 1, 0 },
    keys = 'qadWJwcW=<Esc>}jq2@a',
    why = 'a macro that fixes one pair and ends on the next can be replayed with a count',
    steps = {
      { 'qa', 'start recording into register a' },
      { 'dW', 'delete the first WORD: name: and the space after it' },
      { 'J', 'join the size line onto this one' },
      { 'w', 'to the word size:' },
      { 'cW=<Esc>', 'change that WORD to =' },
      { '}j', 'to the blank line, then one down: the first line of the next pair' },
      { 'q', 'stop recording' },
      { '2@a', 'run the macro twice, once for each pair that is left' },
    },
    reason = 'A macro can reshape text that spans lines, as long as every run starts and ends in '
      .. 'the same kind of place. Here each run starts on a name line and ends on the next '
      .. 'one: } to the blank line and j below it gets there whatever the lengths. Inside, the '
      .. 'edit uses WORDs and J, never a count of characters, so it fits every pair. Reach for '
      .. 'a macro when the edit is easier to do than to describe as a pattern.',
    also = {
      {
        [[:%s/name: \(.*\)\nsize: /\1 = /<CR>]],
        'a substitute that matches across the line break',
        'Twice the keys, and the pattern has to be right the first time: \\n matches the line '
          .. 'break, and the group carries the name over. The better choice when patterns come '
          .. 'easily to you and the file is long: it changes every pair that fits and leaves the '
          .. 'rest alone.',
      },
    },
    hint = 'A macro that fixes one pair and ends on the next pair can be replayed with a count.',
    help = { 'recording', '@' },
    tech = { 'macro' },
  },
  {
    id = 'rw-kv',
    skill = 'rewrite',
    task = 'Turn each key=value into key: "value"',
    start = { 'host=localhost', 'port=8080', 'user=admin', 'mode=debug' },
    goal = { 'host: "localhost"', 'port: "8080"', 'user: "admin"', 'mode: "debug"' },
    cursor = { 1, 0 },
    keys = [[:%s/=\(.*\)/: "\1"/<CR>]],
    why = [[a substitute with a group: \1 is what the group matched]],
    steps = {
      { ':%', 'the range: every line' },
      {
        [[s/=\(.*\)/]],
        'the pattern: an = and the rest of the line. \\( \\) keeps that rest as group 1',
      },
      { [[: "\1"/]], 'the replacement: a colon, a space, and group 1 inside quotes' },
      { '<CR>', 'run it' },
    },
    reason = 'A group, \\( \\), remembers the part of the match inside it, and \\1 in the replacement '
      .. 'puts that part back: so a substitute can rearrange text as well as replace it. Here '
      .. 'the = is matched and dropped, and the value is kept and wrapped in quotes. Reach for '
      .. 'it when every line needs the same reshaping and you can say what the part to keep '
      .. 'looks like. With \\v at the start of the pattern, the group is written ( ) without '
      .. 'the backslashes.',
    hint = 'One substitute with a capture group does every line.',
    help = { ':s', 'sub-replace-special' },
    tech = { 'sub' },
  },

  -- Search and replace

  {
    id = 'sub-range',
    skill = 'replace',
    task = 'Below "# new API" only, rename get_user to find_user.',
    start = {
      '# old API',
      'get_user(id)',
      'get_user(name)',
      'save(get_user(id))',
      '',
      '# new API',
      'get_user(id)',
      'get_user(name)',
      'save(get_user(id), get_user(owner))',
      'log(get_user(id))',
    },
    goal = {
      '# old API',
      'get_user(id)',
      'get_user(name)',
      'save(get_user(id))',
      '',
      '# new API',
      'find_user(id)',
      'find_user(name)',
      'save(find_user(id), find_user(owner))',
      'log(find_user(id))',
    },
    cursor = { 1, 0 },
    keys = ':7,$s/get/find/g<CR>',
    why = 'a substitute takes a line range: 7,$ is line 7 to the last line',
    steps = {
      { ':7,$', 'the range: line 7 to the last line' },
      {
        's/get/find/g',
        'put find in place of get. The g flag takes every match on a line, not only the first',
      },
      { '<CR>', 'run it' },
    },
    reason = 'A substitute works on the lines of its range and nowhere else: 7,$ is line 7 to the '
      .. 'last line. Line 9 has two matches, which is what the g flag is for. Reach for a '
      .. 'range when a change belongs to one part of a file. It can be given as numbers, as '
      .. 'marks or as patterns, and selecting the lines first fills it in for you.',
    also = {
      {
        '6G/get<CR>cgnfind<Esc>....',
        'change the next match, then repeat',
        'Go to the heading, search from there, change the first match, and repeat with . for '
          .. 'the other four. Two keys more, and you see each change happen. The better choice '
          .. 'when you are not sure that every match should change. For a clean rename the range '
          .. 'is safer: it cannot touch the lines above it.',
      },
    },
    hint = 'A substitute takes a line range; $ is the last line.',
    help = { ':range', ':s', ':s_flags' },
    tech = { 'sub' },
  },
  {
    id = 'sub-all',
    skill = 'replace',
    task = 'Change every http:// to https://',
    start = {
      'docs = "http://example.com/docs"',
      'api_base = "http://api.example.com/v2"',
      'cdn = "http://cdn.example.com"',
      'status_page = "http://status.example.com/health"',
      'repo = "http://git.example.com/app"',
      'wiki = "http://wiki.example.com"',
    },
    goal = {
      'docs = "https://example.com/docs"',
      'api_base = "https://api.example.com/v2"',
      'cdn = "https://cdn.example.com"',
      'status_page = "https://status.example.com/health"',
      'repo = "https://git.example.com/app"',
      'wiki = "https://wiki.example.com"',
    },
    cursor = { 1, 0 },
    keys = ':%s/http/https/<CR>',
    why = '% is every line',
    steps = {
      { ':%', 'the range: every line' },
      { 's/http/https/', 'on each of them, put https in place of the first http' },
      { '<CR>', 'run it' },
    },
    reason = ':s changes text on the lines of its range, and % is the range that means every '
      .. 'line. Without the g flag it changes only the first match on a line, which is all there '
      .. 'is here. Reach for it when the same text changes in many places and a pattern describes '
      .. 'it; for two or three places, one change and then . is less to think about.',
    also = {
      {
        ':%s/http/&s/<CR>',
        '& in the replacement is the matched text',
        'Three keys fewer, and the better habit once you know it: the pattern is typed once, so '
          .. 'the two halves cannot disagree. Par spells the replacement out because that works '
          .. 'for any replacement; & only helps when the new text contains the old.',
      },
    },
    hint = 'One substitute over the whole file.',
    help = { ':s', ':%' },
    tech = { 'sub' },
  },
  {
    id = 'sub-trail',
    skill = 'replace',
    task = 'Remove the trailing whitespace (shown as dots) from every line.',
    start = { 'def area(w, h):   ', '    return w * h  ', '      ', 'print(area(3, 4)) ' },
    goal = { 'def area(w, h):', '    return w * h', '', 'print(area(3, 4))' },
    cursor = { 1, 0 },
    keys = [[:%s/\s\+$//<CR>]],
    why = [[\s\+$ is whitespace at the end of a line]],
    steps = {
      { ':%', 'the range: every line' },
      {
        [[s/\s\+$//]],
        'the pattern is white space (\\s), one or more of it (\\+), at the end of the line ($). '
          .. 'The replacement is empty',
      },
      { '<CR>', 'run it' },
    },
    reason = 'An empty replacement deletes what the pattern matches, and $ ties the match to the '
      .. 'end of the line, so the spaces inside a line are safe. \\s is a space or a tab, and '
      .. '\\+ means one or more. Reach for ^ or $ in a pattern when what you want is defined by '
      .. 'where it stands on the line. This one is worth knowing by heart: it works in any '
      .. 'Vim, on any machine.',
    also = {
      {
        '<Space>cw',
        'your own key for it (mini.trailspace)',
        'Nine keys fewer, and the one to use day to day in this config: it is your own key '
          .. 'for mini.trailspace. Par is the substitute because that is what the key runs '
          .. 'underneath, and it is all you have on a machine without your config.',
      },
    },
    hint = 'A substitute that matches whitespace before the end of the line. Your config also has a key for this.',
    help = { ':s', '/\\s', '/$' },
    tech = { 'sub' },
  },

  -- Copying, moving and registers

  {
    id = 'reg-keep',
    skill = 'register',
    task = 'Make all three colours "blue" by copying the first one.',
    start = { 'primary = "blue"', 'secondary = "red"', 'accent = "green"' },
    goal = { 'primary = "blue"', 'secondary = "blue"', 'accent = "blue"' },
    cursor = { 1, 0 },
    keys = 'yi"jvi"Pjvi"P',
    why = 'P over a selection keeps the register; p would swap "red" into it',
    steps = {
      { 'yi"', 'yank what is inside the quotes: blue' },
      { 'jvi"', 'down a line, and select what is inside its quotes' },
      { 'P', 'put over the selection. With P, the register still holds blue afterwards' },
      { 'jvi"P', 'the same on the last line' },
    },
    reason = 'Putting over a selection replaces it, and with p the replaced text then takes over '
      .. 'the unnamed register: the next put would give red. P over a selection leaves the '
      .. 'register as it was, so the same text can be put any number of times. Reach for it '
      .. 'whenever you paste one thing over several, and whenever a paste over a selection has '
      .. 'cost you what you had yanked. Both other solutions are shorter here, because . '
      .. 'repeats them; par is the one to know first, as it is the plain fix for that surprise '
      .. 'and works on any selection.',
    also = {
      {
        'yi"jgri"j.',
        'gr (mini.operators) replaces with the register, and repeats',
        'Three keys fewer. gr, from mini.operators, replaces what a motion or object covers '
          .. 'with the register, keeps the register, and repeats with . so the last line costs two '
          .. 'keys. In this config it is the better habit; par is what you have in a Neovim '
          .. 'without mini.operators.',
      },
      {
        'yi"jci"<C-r>0<Esc>j.',
        'insert the yank register, then repeat',
        'One key fewer, and built in. Register 0 holds the last yank whatever has been '
          .. 'deleted since, and Ctrl-R puts a register in while you are in Insert mode. It is a '
          .. 'change, so . repeats it. The better choice when the places are many; for two, par is '
          .. 'simpler to think of.',
      },
    },
    hint = 'Pasting over a selection with p replaces the register with what was selected. There is a put that does not.',
    help = { 'v_P', 'quote0', 'MiniOperators.replace()' },
    tech = { 'put', 'object' },
  },
  {
    id = 'reg-swap',
    skill = 'register',
    task = 'Put the steps in order.',
    start = {
      '2. Pour the batter into the tin',
      '1. Mix the dry ingredients',
      '3. Bake for 25 minutes',
    },
    goal = {
      '1. Mix the dry ingredients',
      '2. Pour the batter into the tin',
      '3. Bake for 25 minutes',
    },
    cursor = { 1, 0 },
    keys = 'ddp',
    why = 'delete the line, put it below the next one',
    steps = {
      {
        'dd',
        'delete the line. It goes into the unnamed register as a whole line, and the cursor '
          .. 'is now on the line that was below',
      },
      { 'p', 'put it below the line the cursor is on' },
    },
    reason = 'A deleted line is kept as a line, and p puts a line below the current one, P above '
      .. 'it: so dd and p together move a line. A motion in between moves it further, and a '
      .. 'count moves more: ddjp is two lines down, and 3ddp moves three lines down by one. '
      .. 'Reach for it for small reorderings. For a move across the file, go to the place '
      .. 'before the p, or use :m.',
    also = {
      {
        '<M-j>',
        'mini.move moves the line down',
        'One key, from mini.move, and pressing it again carries the line further. In this '
          .. 'config it is the better choice for moving lines. Par is the one to learn because it '
          .. 'shows how delete and put work together, which every other use of the registers '
          .. 'builds on.',
      },
    },
    hint = 'Deleting a line and putting it back swaps it with the next one.',
    help = { 'dd', 'p' },
    tech = { 'put' },
  },
  {
    id = 'reg-cmdline',
    skill = 'register',
    task = 'Rename cfg to configuration, the word under the cursor.',
    start = {
      'configuration = load()',
      'validate(cfg)',
      'apply(cfg, defaults)',
      'save(cfg)',
    },
    goal = {
      'configuration = load()',
      'validate(configuration)',
      'apply(configuration, defaults)',
      'save(configuration)',
    },
    cursor = { 1, 0 },
    keys = ':%s/cfg/<C-r><C-w><CR>',
    why = 'on the command line, Ctrl-R Ctrl-W inserts the word under the cursor',
    steps = {
      { ':%', 'the range: every line' },
      { 's/cfg/', 'the pattern, and the / that begins the replacement' },
      { '<C-r><C-w>', 'put in the word that is under the cursor in the buffer: configuration' },
      { '<CR>', 'run it. The closing / can be left out' },
    },
    reason = 'On the command line, Ctrl-R puts in text from somewhere else: Ctrl-R Ctrl-W is the '
      .. 'word under the cursor, Ctrl-R " the last yank or delete, Ctrl-R / the last search. '
      .. 'It saves the typing and, more to the point, the typos in long names. Reach for it '
      .. 'whenever what you are about to type is already on the screen: put the cursor on it, '
      .. 'or yank it, before you press :.',
    also = {
      {
        ':%s/cfg/configuration<CR>',
        'typed out',
        'Typed out: twice the keys, and thirteen letters to get right. It is what you fall '
          .. 'back on when the word is not under the cursor and not worth a yank.',
      },
    },
    hint = 'On the command line, Ctrl-R followed by Ctrl-W inserts the word under the cursor.',
    help = { 'c_CTRL-R_CTRL-W', 'c_CTRL-R' },
    tech = { 'register', 'sub' },
  },

  -- Line commands

  {
    id = 'ex-global',
    skill = 'ex',
    task = 'Delete every DEBUG line.',
    start = {
      'INFO  server started on :8080',
      'DEBUG loaded 14 routes',
      'DEBUG warmed 3 caches',
      'INFO  GET /health 200',
      'DEBUG cache miss for /health',
      'WARN  slow response: 812ms',
      'INFO  GET /users 200',
      'DEBUG query took 3ms',
      'DEBUG pool size 4',
      'ERROR upstream timed out',
      'INFO  retrying',
      'DEBUG backoff 200ms',
      'INFO  GET /users 200',
      'DEBUG query took 2ms',
    },
    goal = {
      'INFO  server started on :8080',
      'INFO  GET /health 200',
      'WARN  slow response: 812ms',
      'INFO  GET /users 200',
      'ERROR upstream timed out',
      'INFO  retrying',
      'INFO  GET /users 200',
    },
    cursor = { 1, 0 },
    keys = ':g/DEBUG/d<CR>',
    why = ':g runs a command on every line that matches',
    steps = {
      { ':g/DEBUG/', 'mark every line that has DEBUG in it' },
      { 'd', 'the command to run on each marked line: :d deletes it' },
      { '<CR>', 'run it' },
    },
    reason = ':g runs an Ex command on every line that matches a pattern: it marks the lines '
      .. 'first, then runs the command on each. With d it deletes them, however many there are '
      .. 'and wherever they are. Reach for it when the lines to act on are picked by what is '
      .. 'in them, not by where they are. Any Ex command can follow: :g/pat/t$ copies the '
      .. 'lines to the end, :g/pat/normal A; appends to each. The pattern only has to be long '
      .. 'enough to pick the right lines.',
    also = {
      {
        'jdd.j.jj..jj.j.',
        'delete a line, then move and repeat',
        'Delete a line, then walk down and repeat with . at each one. It needs no pattern, '
          .. 'and it is fine for two or three lines that you can see. Beyond that it grows with '
          .. 'every line, and you have to find each one by eye.',
      },
    },
    hint = 'One Ex command runs another command on every line that matches a pattern.',
    help = { ':global' },
    tech = { 'global' },
  },
  {
    id = 'ex-sort',
    skill = 'ex',
    task = 'Sort the lines and drop the duplicates.',
    start = { 'pear', 'apple', 'fig', 'apple', 'cherry', 'pear', 'banana', 'fig', 'apple' },
    goal = { 'apple', 'banana', 'cherry', 'fig', 'pear' },
    cursor = { 1, 0 },
    keys = ':sort u<CR>',
    why = 'u keeps one of each line',
    steps = {
      { ':sort', 'sort lines. With no range it takes the whole buffer' },
      { ' u', 'the u flag: keep one of each line' },
      { '<CR>', 'run it' },
    },
    reason = ':sort orders the lines of its range, and the whole buffer when it has none. Its '
      .. 'flags change how: u drops duplicate lines, n sorts by the first number in each line, '
      .. 'and :sort! reverses the order. Reach for it for imports, lists and keys; select the '
      .. 'lines first to sort only those. It is built in, so it works the same on every '
      .. 'machine.',
    also = {
      {
        ':%!sort -u<CR>',
        'filter the buffer through the shell',
        'Filters the buffer through the sort program of the shell. Three keys more, and it '
          .. 'depends on what is installed, but the same form runs any program on the text, as in '
          .. ':%!column -t. Use the built-in to sort, and a filter when no Vim command does the '
          .. 'job.',
      },
    },
    hint = 'The sort command has a flag that drops duplicate lines.',
    help = { ':sort' },
    tech = { 'sort' },
  },
  {
    id = 'ex-vglobal',
    skill = 'ex',
    task = 'Keep only the FAIL lines.',
    start = {
      'ok    test_login',
      'ok    test_logout',
      'FAIL  test_refresh_token',
      'ok    test_signup',
      'ok    test_profile',
      'FAIL  test_upload_avatar',
      'ok    test_search',
      'ok    test_pagination',
      'ok    test_export',
      'FAIL  test_delete_account',
      'ok    test_health',
    },
    goal = { 'FAIL  test_refresh_token', 'FAIL  test_upload_avatar', 'FAIL  test_delete_account' },
    cursor = { 1, 0 },
    keys = ':v/FAIL/d<CR>',
    why = ':v is :g for the lines that do not match',
    steps = {
      { ':v/FAIL/', 'mark every line that does not have FAIL in it' },
      { 'd', 'the command to run on each marked line: :d deletes it' },
      { '<CR>', 'run it' },
    },
    reason = ':v is :g turned round: it runs the command on the lines that do not match. So "keep '
      .. 'only these" is one command, :v/these/d, with no need to describe what the other '
      .. 'lines look like. Reach for it to cut a log or a list down to what you care about. '
      .. ':g! is the same command under another name.',
    also = {
      {
        ':g/^ok/d<CR>',
        'delete the lines that start with ok',
        'One key fewer here, because the lines to drop happen to share a start. It says what '
          .. 'to delete, where par says what to keep. Par stays right when a line turns up that is '
          .. 'neither ok nor FAIL, which is why it is the one to learn for "keep only".',
      },
    },
    hint = 'The global command has an inverse: every line that does not match.',
    help = { ':vglobal' },
    tech = { 'global' },
  },

  -- Small edits

  {
    id = 'small-case',
    skill = 'small',
    task = 'Make the constant name upper case.',
    start = { 'const max_buffer_size = 4096;' },
    goal = { 'const MAX_BUFFER_SIZE = 4096;' },
    cursor = { 1, 'buffer', 2 },
    keys = 'gUiw',
    why = 'gU is the upper-case operator; iw is the word under the cursor',
    reason = 'gU is an operator like d and c: it makes upper case of whatever the motion or object '
      .. 'after it covers. gu makes lower case, and g~ swaps the case. iw is the word under '
      .. 'the cursor, so it does not matter where in the name you stand. Reach for it for '
      .. 'constants and headings. The other solution costs the same four keys and may come to '
      .. 'mind sooner, as you see the selection; par is the better habit, because . repeats it '
      .. 'on the next name.',
    also = {
      {
        'viwU',
        'the same, selected first',
        'The same four keys, with the selection on show before the change. The better choice '
          .. 'when you want to see what will be hit, or to grow the selection first. Repeated with '
          .. '. it takes the same number of characters, not the next word.',
      },
    },
    hint = 'There is an operator for upper case; combine it with a text object.',
    help = { 'gU', 'iw' },
    tech = { 'case', 'object' },
  },
  {
    id = 'small-seq',
    skill = 'small',
    task = 'Number the steps 1 to 5.',
    start = {
      '0. Preheat the oven',
      '0. Mix the dry ingredients',
      '0. Add the eggs',
      '0. Pour into the tin',
      '0. Bake',
    },
    goal = {
      '1. Preheat the oven',
      '2. Mix the dry ingredients',
      '3. Add the eggs',
      '4. Pour into the tin',
      '5. Bake',
    },
    cursor = { 1, 0 },
    keys = 'VGg<C-a>',
    why = 'g Ctrl-A on a selection adds 1 on the first line, 2 on the second, and so on',
    steps = {
      { 'VG', 'select all five lines, as whole lines' },
      {
        'g<C-a>',
        'add to the first number on each selected line, one more on every line: 1, 2, 3, 4, 5',
      },
    },
    reason = 'Ctrl-A adds one to the number at or after the cursor and Ctrl-X takes one off; both '
      .. 'take a count. On a selection, Ctrl-A adds the same to every line, and g Ctrl-A adds '
      .. 'one more on each line than on the one before, which turns a column of equal numbers '
      .. 'into a sequence. Reach for it to number a list, or to renumber one after an insert: '
      .. 'make every number 0, select the lines, g Ctrl-A.',
    hint = 'Select the lines, then use the increment command that counts up line by line.',
    help = { 'v_g_CTRL-A', 'CTRL-A' },
    tech = { 'incr' },
  },
  {
    id = 'small-indent',
    skill = 'small',
    task = 'Indent the three calls so they sit inside the if.',
    start = { 'if ready:', 'load()', 'parse()', 'save()', 'print("done")' },
    goal = { 'if ready:', '    load()', '    parse()', '    save()', 'print("done")' },
    cursor = { 2, 0 },
    opts = { shiftwidth = 4 },
    keys = '3>>',
    why = '>> indents a line and takes a count',
    reason = '>> shifts a line one shiftwidth to the right and << to the left, and a count takes '
      .. 'that many lines, starting with this one. Reach for it after pasting code or wrapping '
      .. 'it in a block. The other solution costs the same three keys. Par is the quicker one '
      .. 'to think of when you count the lines; the other when you would rather say where they '
      .. 'end, as > takes any motion or object.',
    also = {
      {
        '>2j',
        '> is an operator: indent this line and two below',
        '> is an operator, so it takes a motion: 2j covers this line and the two below, one '
          .. 'less than the number of lines. The better choice when a motion or an object names '
          .. 'the lines without counting, as in >ip for a paragraph.',
      },
    },
    hint = 'The indent command takes a count; it is also an operator that takes a motion.',
    help = { '>>', '>' },
    tech = { 'indent', 'count' },
  },
  {
    id = 'small-join',
    skill = 'small',
    task = 'Put the SELECT list on one line.',
    start = { 'SELECT id,', '       name,', '       email', 'FROM users;' },
    goal = { 'SELECT id, name, email', 'FROM users;' },
    cursor = { 1, 0 },
    keys = '3J',
    why = 'J joins lines, dropping the indent, and takes a count',
    reason = 'J joins the next line onto this one: it removes the line break and the indent of the '
      .. 'joined line, and leaves one space between. A count is the number of lines that '
      .. 'become one, so 3J makes one line of three. The other solution costs the same two '
      .. 'keys and is the quicker one to think of: press J until it looks right. The count '
      .. 'pays off from four lines up. gJ joins without putting a space in.',
    also = {
      {
        'JJ',
        'join twice',
        'The same two keys and nothing to count: join, look, join again. For two joins it is '
          .. 'the better choice; from three joins up, the count is fewer keys.',
      },
    },
    hint = 'One key joins the next line onto this one. It takes a count.',
    help = { 'J' },
    tech = { 'join' },
  },

  -- Surround and comment

  {
    id = 'sur-add',
    skill = 'surround',
    needs = 'MiniSurround',
    task = 'Put double quotes around primary.',
    start = { 'label = primary' },
    goal = { 'label = "primary"' },
    cursor = { 1, 'primary', 3 },
    keys = 'saiw"',
    why = 'sa adds a surrounding: a text object, then the character',
    reason = 'sa is the add operator of mini.surround: it takes a motion or a text object, then '
      .. 'the character to put on both sides. iw is the word under the cursor, so saiw" quotes '
      .. 'it from anywhere inside. With a bracket, the closing one, ), adds the pair tight, '
      .. 'and the opening one, (, adds it with a space inside. Reach for it in place of typing '
      .. 'two characters in two places; in Visual mode, sa surrounds the selection.',
    hint = 'mini.surround: "add" takes a text object, then the character.',
    help = { 'MiniSurround' },
    tech = { 'surround' },
  },
  {
    id = 'sur-replace',
    skill = 'surround',
    needs = 'MiniSurround',
    task = 'Change the double quotes to single quotes.',
    start = { 'title = "Weekly report"' },
    goal = { "title = 'Weekly report'" },
    cursor = { 1, 'report', 0 },
    keys = [[sr"']],
    why = 'sr replaces a surrounding: the old character, then the new one',
    reason = 'sr replaces a surrounding: name the pair that is there, then the one you want. It '
      .. 'finds the pair around the cursor by itself, so you do not go to either quote. Reach '
      .. 'for it to switch between quote styles or kinds of bracket. It is one change, so . '
      .. 'repeats it on the next string.',
    also = {
      {
        'F"r\'f".',
        'replace one quote, find the other, repeat',
        'By hand: back to the first quote, replace it, on to the other, repeat. Three keys '
          .. 'more, and it goes wrong when the text between holds a quote of its own. What you '
          .. 'would do without mini.surround.',
      },
    },
    hint = 'mini.surround: "replace" takes the old character, then the new one.',
    help = { 'MiniSurround' },
    tech = { 'surround' },
  },
  {
    id = 'comment',
    skill = 'surround',
    task = 'Comment out the three cache lines.',
    start = {
      'setup()',
      '',
      'cache.clear()',
      'cache.warm()',
      'cache.verify()',
      '',
      'run()',
    },
    goal = {
      'setup()',
      '',
      '# cache.clear()',
      '# cache.warm()',
      '# cache.verify()',
      '',
      'run()',
    },
    cursor = { 3, 0 },
    keys = 'gcip',
    why = 'gc is the comment operator; ip is the paragraph',
    reason = 'gc is an operator: it comments out the lines that a motion or object covers, and '
      .. 'uncomments them when they are all comments already. ip is the paragraph around the '
      .. 'cursor, the lines up to the next blank one, so the number of lines does not matter. '
      .. 'It uses the comment sign of the file type, so the keys are the same in every '
      .. 'language. The other four-key solution is as quick to type; par is the quicker one to '
      .. 'think of, as there is nothing to count. gcc does a single line.',
    also = {
      {
        'gc2j',
        'this line and two below',
        'The same four keys, with a motion in place of the object: this line and the two '
          .. 'below, one less than the number of lines. The better choice when the lines to '
          .. 'comment are not a whole paragraph.',
      },
      {
        '<C-v>2jI# <Esc>',
        'a Visual block insert',
        'A Visual block insert of the comment sign: three keys more, and you have to know the '
          .. 'sign. It works where no comment sign is set for the file type, and for a prefix that '
          .. 'is not a comment at all.',
      },
    },
    hint = 'Commenting is an operator; give it a text object or a motion.',
    help = { 'commenting', 'gc' },
    tech = { 'comment' },
  },
  {
    id = 'sur-delete',
    skill = 'surround',
    needs = 'MiniSurround',
    task = 'Remove the parentheses.',
    start = { 'total = (subtotal + shipping);' },
    goal = { 'total = subtotal + shipping;' },
    cursor = { 1, 'shipping', 0 },
    keys = 'sd)',
    why = 'sd deletes the surrounding pair of the character you name',
    reason = 'sd deletes a surrounding: name one character of the pair, and both ends go. It works '
      .. 'from anywhere between the two, and on quotes and tags as well as brackets: sdt '
      .. 'removes a tag pair. Reach for it to unwrap an expression or to drop quotes. It is '
      .. 'one change, so . repeats it.',
    also = {
      {
        'F(xf)x',
        'delete each parenthesis',
        'By hand: back to the (, delete it, on to the ), delete it. Twice the keys, and two '
          .. 'places to get right. What you would do without mini.surround.',
      },
    },
    hint = 'mini.surround: "delete" takes the character.',
    help = { 'MiniSurround' },
    tech = { 'surround' },
  },

  -- mini.nvim operators

  {
    id = 'mini-exchange',
    skill = 'mini',
    needs = 'MiniOperators',
    task = 'Swap the two arguments.',
    start = { 'copy(dst, src)' },
    goal = { 'copy(src, dst)' },
    cursor = { 1, 'dst', 0 },
    keys = 'gxiwww.',
    why = 'gx marks one region, then swaps it with the next region you give it',
    steps = {
      {
        'gxiw',
        'mark the word under the cursor as the first half of the exchange. Nothing changes '
          .. 'yet',
      },
      { 'ww', 'on to the other argument: w stops on the comma, then on src' },
      { '.', 'repeat gxiw there. With both halves given, they change places' },
    },
    reason = 'gx is the exchange operator of mini.operators. The first gx with a motion or object '
      .. 'marks one piece of text, the second marks another, and the two change places; . can '
      .. 'stand in for the second when it is the same kind of object. Nothing passes through a '
      .. 'register, and nothing is deleted on the way. Reach for it to swap arguments, '
      .. 'operands, or the two sides of an assignment.',
    also = {
      {
        'dwwvepF(p',
        'delete one, paste it over the other, paste that back',
        'With delete and put: two keys more, and it leans on a side effect. Putting over a '
          .. 'selection leaves the replaced text in the register, and the second put uses that. '
          .. 'Worth following once, as it is the rule that makes p over a selection lose your '
          .. 'yank; for swapping, gx is the one to use.',
      },
    },
    hint = 'mini.operators has an exchange operator: mark one region, then the other.',
    help = { 'MiniOperators.exchange()' },
    tech = { 'exchange' },
  },
  {
    id = 'mini-split',
    skill = 'mini',
    needs = 'MiniSplitjoin',
    task = 'Put each argument on its own line.',
    start = { 'server = create_server(host, port, handler, timeout)' },
    goal = {
      'server = create_server(',
      '  host,',
      '  port,',
      '  handler,',
      '  timeout',
      ')',
    },
    cursor = { 1, 'port', 0 },
    keys = 'gS',
    why = 'gS (mini.splitjoin) toggles between one line and one argument per line',
    reason = 'gS, from mini.splitjoin, toggles the brackets around the cursor between one line and '
      .. 'one argument per line: it splits when they are on one line and joins when they are '
      .. 'not. It takes care of the commas and the indent, which is where doing it by hand '
      .. 'goes wrong. Reach for it when a call or a list has grown past the width of the line, '
      .. 'and again to fold it back.',
    hint = 'mini.splitjoin toggles between one line and one argument per line.',
    help = { 'MiniSplitjoin' },
    tech = { 'splitjoin' },
  },
  {
    id = 'mini-sort',
    skill = 'mini',
    needs = 'MiniOperators',
    task = 'Sort the list items alphabetically.',
    start = { 'colors = [red, green, blue, amber]' },
    goal = { 'colors = [amber, blue, green, red]' },
    cursor = { 1, 'green', 0 },
    keys = 'gsi[',
    why = 'gs is the sort operator; inside a line it sorts the comma-separated items',
    reason = 'gs is the sort operator of mini.operators: it sorts what a motion or object covers. '
      .. 'Over several lines it sorts the lines; inside one line, as here, it sorts the parts '
      .. 'between the commas. i[ is what stands between the square brackets. Reach for it for '
      .. 'lists, imports and arguments that are meant to be in order; in Visual mode, gs sorts '
      .. 'the selection.',
    hint = 'mini.operators has a sort operator; inside a line it sorts comma-separated items.',
    help = { 'MiniOperators.sort()' },
    tech = { 'sort' },
  },
}

return M
