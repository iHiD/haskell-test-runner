# GHC 9.6's parser error codes, the "PsErr" and "PsHeader" entries in
# compiler/GHC/Types/Error/Codes.hs. An error with one of these codes is a syntax error.
def parser_codes: [
  "GHC-00482", "GHC-01239", "GHC-03790", "GHC-04584", "GHC-04807", "GHC-04924",
  "GHC-05380", "GHC-05661", "GHC-06074", "GHC-06446", "GHC-07626", "GHC-07636",
  "GHC-08195", "GHC-08382", "GHC-08451", "GHC-09009", "GHC-09550", "GHC-09646",
  "GHC-09848", "GHC-11861", "GHC-12178", "GHC-13248", "GHC-16849", "GHC-16863",
  "GHC-18208", "GHC-18910", "GHC-21231", "GHC-21926", "GHC-24180", "GHC-24342",
  "GHC-24737", "GHC-25037", "GHC-25078", "GHC-25742", "GHC-25955", "GHC-26204",
  "GHC-26832", "GHC-27207", "GHC-28021", "GHC-28985", "GHC-30670", "GHC-31574",
  "GHC-31623", "GHC-33856", "GHC-36952", "GHC-37475", "GHC-40280", "GHC-40845",
  "GHC-42569", "GHC-43080", "GHC-44524", "GHC-45054", "GHC-45106", "GHC-45696",
  "GHC-46537", "GHC-46574", "GHC-47007", "GHC-47171", "GHC-47568", "GHC-50396",
  "GHC-51179", "GHC-52095", "GHC-53786", "GHC-54089", "GHC-57342", "GHC-58481",
  "GHC-62330", "GHC-65536", "GHC-65719", "GHC-66043", "GHC-66228", "GHC-66418",
  "GHC-67630", "GHC-68686", "GHC-69925", "GHC-70526", "GHC-70712", "GHC-71614",
  "GHC-72516", "GHC-72744", "GHC-73413", "GHC-75254", "GHC-75725", "GHC-76176",
  "GHC-76595", "GHC-77182", "GHC-77808", "GHC-77878", "GHC-78892", "GHC-79767",
  "GHC-80236", "GHC-81284", "GHC-82135", "GHC-83653", "GHC-84077", "GHC-85314",
  "GHC-85316", "GHC-87429", "GHC-87491", "GHC-89515", "GHC-90355", "GHC-92971",
  "GHC-94426", "GHC-94863", "GHC-95644", "GHC-97005", "GHC-98980"];

# Turns the objects that ghc -ddump-json prints, one per line (read with jq -R), into one
# @error_raised event for each error. Warnings are left out.
#   {"span":{"file":"Main.hs","startLine":4,"startCol":12,"endLine":4,"endCol":13},
#    "doc":"• Couldn't match type ...","messageClass":"MCDiagnostic SevError ErrorWithoutFlag Just GHC-83865"}
def escape: gsub("\\\\"; "\\\\") | gsub("\t"; "\\t") | gsub("\n"; "\\n") | gsub("\r"; "\\r");

def code: (.messageClass | capture("(?<code>GHC-[0-9]+)").code) // "";

def message: .doc | split("\n") | map(sub("^\\s*•?\\s*"; "")) | map(select(. != "")) | (.[0] // "");

(fromjson? // empty)
| select(type == "object" and (.messageClass // "" | test("SevError")))
| ["@error_raised",
   (if (code as $c | parser_codes | index($c)) then "syntax" else "compile" end),
   (.span.startLine // "" | tostring),
   code,
   message,
   "file", (.span.file // ""),
   "start_column", (.span.startCol // "" | tostring),
   "end_line", (.span.endLine // "" | tostring),
   "end_column", (.span.endCol // "" | tostring),
   "raw", .doc]
| map(tostring | escape)
| join("\t")
