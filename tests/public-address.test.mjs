// scripts/public-address.awk: which resolved addresses a cover download may
// go to.
import { test } from "node:test"
import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { fileURLToPath } from "node:url"

const script = fileURLToPath(new URL("../scripts/public-address.awk", import.meta.url))
const pick = (...addresses) => execFileSync("awk", ["-f", script], { input: addresses.join("\n") + "\n" }).toString().trim()

test("public addresses pass", () => {
  for (const a of ["8.8.8.8", "142.250.74.46", "172.32.0.1", "100.128.0.1", "2a00:1450:4001:82a::200e", "2606:4700::1111"])
    assert.equal(pick(a), a, a)
})

test("loopback, private, link-local, multicast and reserved space is refused", () => {
  for (const a of ["127.0.0.1", "10.1.2.3", "172.16.0.1", "192.168.1.1", "169.254.169.254", "100.64.0.1",
    "0.0.0.0", "224.0.0.1", "255.255.255.255", "192.0.2.1", "198.18.0.1", "203.0.113.1", "1.2.3",
    "::1", "::", "::ffff:127.0.0.1", "::ffff:7f00:1", "64:ff9b::7f00:1", "fe80::1", "fe80::1%eth0",
    "fc00::1", "fd12::1", "ff02::1", "2001:db8::1", "2002:7f00:1::1", "2001::1", "3fff::1"])
    assert.equal(pick(a), "", a)
})

test("one refused address refuses the name; the first address is the one used", () => {
  assert.equal(pick("8.8.8.8", "10.0.0.1"), "")
  assert.equal(pick("2606:4700::1111", "8.8.8.8"), "2606:4700::1111")
  assert.equal(pick(), "")
})
