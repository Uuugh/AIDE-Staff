-- safe.lua - pandoc Lua filter for scribe: neutralize hostile input, set the title, report faults.
-- Raw HTML or TeX becomes visible text; HTML comments are dropped.
-- Link and image targets: only http, https, #anchor or a plain relative path stay.
-- Attributes: key/value pairs are removed; odd identifiers and classes are removed.
-- With the environment variable SCRIBE_REPORT=FILE, faults are written to FILE, one per line.

local faults, anchors = {}, {}

local function fault(rule, msg)
  faults[#faults + 1] = rule .. " " .. msg:gsub("%s+", " "):sub(1, 70)
end

local function is_comment(s)
  local body = s:match("^%s*<!%-%-(.*)$")
  if not body then return false end
  local _, last = body:find("-->", 1, true)
  return last ~= nil and body:sub(last + 1):match("^%s*$") ~= nil
end

local function safe_url(u)
  if u == "" or u:find("[%c%s\\]") then return false end
  local l = u:lower()
  if l:match("^https?://") then return true end
  if l:sub(1, 1) == "#" then return true end
  if l:sub(1, 1) == "/" then return false end
  return l:match("^[^/?#]*:") == nil
end

local function raw(el, block)
  if is_comment(el.text) then return {} end
  fault("RAW_HTML", el.text)
  local text = el.text:gsub("%s+$", "")
  if not block then return pandoc.Str(text) end
  return pandoc.CodeBlock(text)
end

local function good_name(s) return s ~= "" and not s:find("[%c%s\"'<>`=]") end

local function clean(el)
  local classes = {}
  for _, c in ipairs(el.attr.classes) do
    if good_name(c) then classes[#classes + 1] = c end
  end
  local id = good_name(el.attr.identifier) and el.attr.identifier or ""
  el.attr = pandoc.Attr(id, classes)
  if id ~= "" then anchors[id] = true end
  return el
end

local function link(el)
  el = clean(el)
  if not safe_url(el.target) then
    fault("UNSAFE_LINK", el.target)
    return el.content
  end
  if el.target:sub(1, 1) == "#" then faults[#faults + 1] = { el.target:sub(2) } end
  return el
end

local function image(el)
  el = clean(el)
  if not safe_url(el.src) then
    fault("UNSAFE_LINK", el.src)
    return el.caption
  end
  return el
end

local neutralize = {
  RawBlock = function(el) return raw(el, true) end,
  RawInline = function(el) return raw(el, false) end,
  Link = link, Image = image,
  Header = clean, Div = clean, Span = clean, Code = clean, CodeBlock = clean,
  Table = clean, Figure = clean,
}

local function finish(doc)
  for i, b in ipairs(doc.blocks) do
    if b.t == "Header" and b.level == 1 then
      doc.meta.title = pandoc.MetaInlines(b.content)
      doc.meta.pagetitle = pandoc.utils.stringify(b.content)
      doc.blocks:remove(i)
      break
    end
  end
  local report = os.getenv("SCRIBE_REPORT")
  if report and report ~= "" then
    local f = assert(io.open(report, "w"))
    for _, x in ipairs(faults) do
      if type(x) == "string" then
        f:write(x, "\n")
      else
        local a = x[1]
        local decoded = a:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
        if not anchors[a] and not anchors[decoded] then f:write("ANCHOR no heading for #", decoded, "\n") end
      end
    end
    f:close()
  end
  return doc
end

return { neutralize, { Pandoc = finish } }
