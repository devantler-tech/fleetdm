# Prints each declared value that Fleet stored differently, and nothing when all match.
# Arguments: $declared and $stored; $kind is "list" for objects keyed by name, which must hold the
# same names, and "values" for settings, where Fleet also returns ones that are not declared.
def trimmed: walk(if type == "string" then sub("\\s+$"; "") else . end);
# A value is anything but a non-empty object, so an array is compared as a whole.
def values_of($stored; $path):
  if type == "object" and length > 0
  then to_entries[] | .key as $key | .value
    | values_of($stored | if type == "object" then .[$key] else null end; $path + [$key])
  else {path: ($path | join(".")), declared: ., stored: $stored}
  end;

(if $kind == "list" and ($declared | keys) != ($stored | keys)
 then "names: declared \($declared | keys), stored \($stored | keys)"
 else empty end),
($declared
 | values_of($stored; [])
 | select((.declared | trimmed) != (.stored | trimmed))
 | "\(.path): declared \(.declared), stored \(.stored)")
