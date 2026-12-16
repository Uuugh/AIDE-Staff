-- steps.lua - second filter for help and howto pages: step lists and result words.
-- A bullet list of "[ ] N text", "[x] N text" or "[!] N text" becomes step boxes with
-- the classes done, failed or next; the first open step gets the id current-step.
-- A table cell that starts with pass, fail, mixed or skip gets the class r-WORD.

local current = false

local function state(item)
  local first = item[1]
  if not first or (first.t ~= "Plain" and first.t ~= "Para") then return nil end
  local mark = first.content[1]
  if not mark or mark.t ~= "Str" then return nil end
  if mark.text == "\u{2610}" then return "next" end
  if mark.text == "\u{2612}" then
    mark.text = "\u{2611}"
    return "done"
  end
  if mark.text == "[!]" then
    mark.text = "\u{2612}"
    return "failed"
  end
  return nil
end

local function steps(list)
  local out = pandoc.List()
  for _, item in ipairs(list.content) do
    local s = state(item)
    if not s then return nil end
    local num = item[1].content[3]
    local id = ""
    if num and num.t == "Str" and num.text:match("^%d+%a?[.:]?$") then
      id = "step-" .. num.text:gsub("[.:]$", "")
    end
    local classes = { "step", s }
    if s == "next" and not current then
      current = true
      classes[#classes + 1] = "current"
      item[1].content:insert(1, pandoc.Span({}, pandoc.Attr("current-step")))
    end
    out:insert(pandoc.Div(item, pandoc.Attr(id, classes)))
  end
  return out
end

local function cell(c)
  local first = c.contents[1]
  if first and first.t == "Plain" and first.content[1] and first.content[1].t == "Str" then
    local word = first.content[1].text
    if word == "pass" or word == "fail" or word == "mixed" or word == "skip" then
      first.content = { pandoc.Span(first.content, pandoc.Attr("", { "r-" .. word })) }
    end
  end
end

local function results(tbl)
  for _, body in ipairs(tbl.bodies) do
    for _, row in ipairs(body.body) do
      for _, c in ipairs(row.cells) do cell(c) end
    end
  end
  return tbl
end

return { { BulletList = steps, Table = results } }
