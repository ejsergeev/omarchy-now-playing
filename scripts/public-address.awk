# Reads IP addresses, one per line (getent ahosts' first column), and prints
# the first one only if every address is a public unicast one: never
# loopback, private, shared (CGNAT), link-local, multicast, reserved or
# documentation space, in IPv4 or IPv6. Prints nothing otherwise, so a name
# that resolves to one private address among public ones is refused too.
# IPv6 is held to global unicast (2000::/3), less the documentation, 6to4 and
# IETF protocol blocks; addresses that embed IPv4 (::ffff:a.b.c.d) are
# refused. Plain awk: no gawk extensions.

function hexvalue(s,   i, c, v) {
  v = 0
  s = tolower(s)
  if (s == "" || length(s) > 4) return -1
  for (i = 1; i <= length(s); i++) {
    c = index("0123456789abcdef", substr(s, i, 1))
    if (!c) return -1
    v = v * 16 + c - 1
  }
  return v
}

function public4(a,   p, i, a1, a2, a3) {
  if (split(a, p, ".") != 4) return 0
  for (i = 1; i <= 4; i++) if (p[i] !~ /^[0-9]+$/ || p[i] + 0 > 255) return 0
  a1 = p[1] + 0; a2 = p[2] + 0; a3 = p[3] + 0
  if (a1 == 0 || a1 == 10 || a1 == 127 || a1 >= 224) return 0
  if (a1 == 100 && a2 >= 64 && a2 <= 127) return 0
  if (a1 == 169 && a2 == 254) return 0
  if (a1 == 172 && a2 >= 16 && a2 <= 31) return 0
  if (a1 == 192 && a2 == 168) return 0
  if (a1 == 192 && a2 == 0 && (a3 == 0 || a3 == 2)) return 0
  if (a1 == 198 && (a2 == 18 || a2 == 19)) return 0
  if (a1 == 198 && a2 == 51 && a3 == 100) return 0
  if (a1 == 203 && a2 == 0 && a3 == 113) return 0
  return 1
}

function public6(a,   head, g, n, h1, h2) {
  if (a ~ /[^0-9a-fA-F:]/) return 0   # a zone, or embedded IPv4
  if (substr(a, 1, 1) == ":") return 0  # ::, ::1, ::ffff:0:0/96 and the rest of 0::/8
  head = a
  sub(/::.*/, "", head)
  n = split(head, g, ":")
  h1 = hexvalue(g[1])
  h2 = n >= 2 ? hexvalue(g[2]) : 0
  if (h1 < 0 || h2 < 0) return 0
  if (int(h1 / 8192) != 1) return 0             # 2000::/3 only
  if (h1 == 8193 && (h2 < 512 || h2 == 3512)) return 0  # 2001::/23, 2001:db8::/32
  if (h1 == 8194) return 0                      # 2002::/16, 6to4
  if (h1 == 16383 && h2 < 4096) return 0        # 3fff::/20, documentation
  return 1
}

NF {
  if (!(index($1, ":") ? public6($1) : public4($1))) refused = 1
  if (first == "") first = $1
}

END {
  if (!refused && first != "") print first
}
