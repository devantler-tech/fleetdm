# Prints each declared value that Fleet stored differently, and nothing when all match.
# Arguments: $declared and $stored; $kind is "list" for objects keyed by name, which must hold the
# same names, and "values" for settings, where Fleet also returns ones that are not declared.
def trimmed: if type == "string" then sub("\\s+$"; "") else . end;

(if $kind == "list" and ($declared | keys) != ($stored | keys)
 then "names: declared \($declared | keys), stored \($stored | keys)"
 else empty end),
($declared
 | paths(type | . != "object" and . != "array") as $path
 | select((getpath($path) | trimmed) != ($stored | getpath($path) | trimmed))
 | "\($path | map(tostring) | join(".")): declared \(getpath($path)), stored \($stored | getpath($path))")
