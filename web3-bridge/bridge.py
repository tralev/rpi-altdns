#!/usr/bin/env python3
"""web3-bridge: DNS + HTTP front for blockchain names.

  .eth                 ENS, read through Helios (verified light client)
  Unstoppable endings  Ethereum L1 names through Helios (verified);
                       Base names proven with storage proofs against the
                       Base output root that Base posts on Ethereum, read
                       through Helios (verified, up to ~1 h old);
                       Polygon names: several independent RPC providers
                       must return identical data (majority, not proof)
  .sol                 Solana Name Service: several independent RPC
                       providers must return identical data

Every answer carries how it was checked ("trust"): a TXT record on the name
and an X-Web3-Verify header. If providers disagree, the name gets SERVFAIL
and a warning is logged; no guess is served.

DNS (port 53): a name with its own A/AAAA records gets them; a name that
points at web content (IPFS / IPNS / redirect) gets GATEWAY_IP, the Pi.
HTTP (port 8080, behind Caddy on :80): serves that content from the local
IPFS node, or redirects.

Usage: bridge.py serve | lookup <name>... | selftest
"""
import base64
import concurrent.futures
import hashlib
import http.server
import ipaddress
import json
import logging
import os
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

try:                                   # Debian's python3-pycryptodome
    from Cryptodome.Hash import keccak
except ImportError:
    from Crypto.Hash import keccak

log = logging.getLogger("web3-bridge")

def url_list(var: str, default: str):
    return os.environ.get(var, default).split()


ETH_RPC = os.environ.get("ETH_RPC", "http://172.30.53.13:8545")      # Helios
# independent operators (checked Dec 2026); answers must agree byte for byte
POLYGON_RPCS = url_list("POLYGON_RPCS", "https://polygon-bor-rpc.publicnode.com "
                        "https://polygon.gateway.tenderly.co https://polygon.drpc.org")
BASE_RPCS = url_list("BASE_RPCS", "https://base.gateway.tenderly.co https://base.drpc.org")
SOLANA_RPCS = url_list("SOLANA_RPCS", "https://solana-rpc.publicnode.com "
                       "https://api.mainnet-beta.solana.com")
QUORUM_MIN = int(os.environ.get("QUORUM_MIN", "2"))   # providers that must answer (and agree)
# Base's SystemConfig on Ethereum: leads to its dispute game factory (output roots)
BASE_SYSTEM_CONFIG = os.environ.get("BASE_SYSTEM_CONFIG", "0x73a79Fab69143498Ed3712e519A88a918e1f4072")
BASE_UNS_REGISTRY = os.environ.get("BASE_UNS_REGISTRY", "0xf6c1b83977de3deffc476f5048a0a84d3375d498")
KUBO = os.environ.get("KUBO_GATEWAY", "http://172.30.53.14:8080").rstrip("/")
GATEWAY_IP = os.environ["GATEWAY_IP"]  # this machine's LAN address (LAN_IP in .env)
UNS_POL_TLDS = set(filter(None, os.environ.get("UNS_POL_TLDS", "crypto").split("/")))
UNS_BASE_TLDS = set(filter(None, os.environ.get("UNS_BASE_TLDS", "").split("/")))
TTL = int(os.environ.get("DNS_TTL", "300"))
NEG_TTL = 60
RPC_TIMEOUT = 25

# ---------------------------------------------------------------- helpers

def k256(b: bytes) -> bytes:
    h = keccak.new(digest_bits=256)
    h.update(b)
    return h.digest()


def selector(sig: str) -> bytes:
    return k256(sig.encode())[:4]


def u256(n: int) -> bytes:
    return n.to_bytes(32, "big")


def rd_u256(b: bytes, off: int) -> int:
    return int.from_bytes(b[off:off + 32], "big")


B58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"


def b58encode(b: bytes) -> str:
    n = int.from_bytes(b, "big")
    out = ""
    while n:
        n, r = divmod(n, 58)
        out = B58[r] + out
    pad = len(b) - len(b.lstrip(b"\0"))
    return "1" * pad + out


def b58decode(s: str) -> bytes:
    n = 0
    for c in s:
        n = n * 58 + B58.index(c)
    body = n.to_bytes((n.bit_length() + 7) // 8, "big") if n else b""
    pad = len(s) - len(s.lstrip("1"))
    return b"\0" * pad + body


def rpc(url: str, method: str, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(url, data=body, headers={
        "content-type": "application/json", "user-agent": "web3-bridge"})
    with urllib.request.urlopen(req, timeout=RPC_TIMEOUT) as r:
        res = json.load(r)
    if "error" in res:
        raise RuntimeError(f"{method}: {res['error']}")
    return res["result"]


class Reverted(Exception):
    pass


TRANSIENT = ("4444", "proof window", "out of sync", "timed out", "temporarily", "429")


def eth_call(url: str, to: str, data: bytes, block: str = "latest") -> bytes:
    for attempt in range(3):
        try:
            out = rpc(url, "eth_call", [{"to": to, "data": "0x" + data.hex()}, block])
            return bytes.fromhex(out[2:]) if out and out != "0x" else b""
        except Exception as e:
            msg = str(e).lower()
            if "revert" in msg:
                raise Reverted(str(e))
            if attempt < 2 and any(t in msg for t in TRANSIENT):
                time.sleep(1 + attempt)
                continue
            raise


def host_of(url: str) -> str:
    return urllib.parse.urlsplit(url).hostname or url


class Disagree(Exception):
    pass


_REVERT = object()


def quorum(fn, urls, what: str):
    """Runs fn(url) on every provider at once. Returns (value, "a/b") when at
    least QUORUM_MIN answered and all answers are identical; a revert counts
    as an answer. Raises Disagree (and logs it) otherwise."""
    results, errors = {}, {}
    with concurrent.futures.ThreadPoolExecutor(len(urls)) as ex:
        futs = {ex.submit(fn, u): u for u in urls}
        for f, u in futs.items():
            try:
                results[u] = f.result()
            except Reverted:
                results[u] = _REVERT
            except Exception as e:
                errors[host_of(u)] = str(e)[:80]
    distinct = {repr(v) for v in results.values()}
    if len(distinct) > 1:
        log.warning("DISAGREE %s: %s", what, {host_of(u): hashlib.sha256(repr(v).encode()).hexdigest()[:10]
                                              for u, v in results.items()})
        raise Disagree(f"providers disagree on {what}")
    need = min(QUORUM_MIN, len(urls))
    if len(results) < need:
        raise RuntimeError(f"{what}: only {len(results)} of {len(urls)} providers answered {errors}")
    if errors:
        log.info("%s: %d of %d providers answered %s", what, len(results), len(urls), errors)
    value = next(iter(results.values()))
    if value is _REVERT:
        raise Reverted(what)
    return value, f"{len(results)}/{len(urls)}"


# ------------------------------------------------- RLP and Merkle proofs

def _rlp(b: bytes, i: int):
    c = b[i]
    if c < 0x80:
        return b[i:i + 1], i + 1
    if c < 0xB8:
        n = c - 0x80
        return b[i + 1:i + 1 + n], i + 1 + n
    if c < 0xC0:
        ll = c - 0xB7
        n = int.from_bytes(b[i + 1:i + 1 + ll], "big")
        s = i + 1 + ll
        return b[s:s + n], s + n
    if c < 0xF8:
        n, s = c - 0xC0, i + 1
    else:
        ll = c - 0xF7
        n, s = int.from_bytes(b[i + 1:i + 1 + ll], "big"), i + 1 + ll
    out, j = [], s
    while j < s + n:
        item, j = _rlp(b, j)
        out.append(item)
    if j != s + n:
        raise ValueError("bad rlp")
    return out, s + n


def rlp_decode(b: bytes):
    item, end = _rlp(b, 0)
    if end != len(b):
        raise ValueError("bad rlp length")
    return item


EMPTY_TRIE = bytes.fromhex("56e81f171bcc55a6ff8345e692c0f86e5b48e01b996cadc001622fb5e363b421")


class ProofError(Exception):
    pass


def nibbles(b: bytes):
    return [x for c in b for x in (c >> 4, c & 15)]


def mpt_get(root: bytes, key: bytes, proof):
    """Value stored under keccak(key) in the Merkle-Patricia trie with this
    root, using only the proof nodes; None if the proof shows it is absent.
    Raises ProofError if the nodes do not lead from the root."""
    if root == EMPTY_TRIE:
        return None
    db = {k256(n): n for n in proof}
    path, i, ref = nibbles(k256(key)), 0, root
    for _ in range(80):
        if isinstance(ref, list):                 # small node embedded in its parent
            node = ref
        else:
            raw = db.get(ref) if len(ref) == 32 else ref
            if raw is None:
                raise ProofError("proof node missing")
            node = rlp_decode(raw)
        if len(node) == 17:
            if i == len(path):
                return node[16] or None
            ref = node[path[i]]
            i += 1
            if ref == b"":
                return None
        elif len(node) == 2:
            hp = nibbles(node[0])
            rest = hp[2:] if hp[0] % 2 == 0 else hp[1:]
            if hp[0] >= 2:                         # leaf
                return node[1] if path[i:] == rest else None
            if path[i:i + len(rest)] != rest:      # extension that diverges
                return None
            i += len(rest)
            ref = node[1]
        else:
            raise ProofError("bad trie node")
    raise ProofError("trie too deep")


def namehash(name: str) -> bytes:
    node = b"\0" * 32
    if name:
        for label in reversed(name.split(".")):
            node = k256(node + k256(label.encode("utf-8")))
    return node


def normalize(name: str) -> str:
    name = name.strip().rstrip(".").lower()
    labels = []
    for lab in name.split("."):
        if lab.startswith("xn--"):
            try:
                lab = lab.encode("ascii").decode("idna")
            except Exception:
                pass
        labels.append(lab)
    return ".".join(labels)


def parse_ips(value: str, version: int):
    if not value:
        return []
    try:
        items = json.loads(value)
        if isinstance(items, str):
            items = [items]
    except ValueError:
        items = value.replace(",", " ").split()
    out = []
    for it in items:
        try:
            ip = ipaddress.ip_address(str(it).strip())
            if ip.version == version:
                out.append(str(ip))
        except ValueError:
            pass
    return out


def clean_cid(v: str):
    v = (v or "").strip()
    for p in ("ipfs://", "/ipfs/"):
        if v.startswith(p):
            v = v[len(p):]
    v = v.strip("/")
    return v or None


# ------------------------------------------------------------- ENS (.eth)

# ENS Universal Resolver: one call that follows the registry, wildcard
# resolvers and newer ENS setups. Off-chain (CCIP-read) names are not
# supported: they revert and are treated as unknown.
ENS_UNIVERSAL = "0xeEeEEEeE14D718C2B47D9923Deab1335E144EeEe"


def read_varint(b: bytes, i: int):
    n = shift = 0
    while True:
        c = b[i]
        i += 1
        n |= (c & 0x7F) << shift
        shift += 7
        if not c & 0x80:
            return n, i


def cid_text(c: bytes) -> str:
    if len(c) == 34 and c[0] == 0x12 and c[1] == 0x20:      # CIDv0 (Qm...)
        return b58encode(c)
    return "b" + base64.b32encode(c).decode().lower().rstrip("=")


def decode_contenthash(b: bytes):
    if not b:
        return None
    codec, i = read_varint(b, 0)
    c = b[i:]
    if codec == 0xE3:
        return {"ipfs": cid_text(c)}
    if codec == 0xE5:
        # old style: CIDv1 dag-pb + identity multihash wrapping a DNS name
        if len(c) > 4 and c[0] == 1 and c[1] == 0x70 and c[2] == 0:
            return {"ipns": c[4:4 + c[3]].decode("utf-8", "replace")}
        return {"ipns": cid_text(c)}
    return None


def abi_bytes(ret: bytes) -> bytes:
    if len(ret) < 64:
        return b""
    off = rd_u256(ret, 0)
    ln = rd_u256(ret, off)
    return ret[off + 32:off + 32 + ln]


def abi_enc_bytes(x: bytes) -> bytes:
    return u256(len(x)) + x + b"\0" * (-len(x) % 32)


def dns_wire(name: str) -> bytes:
    out = b""
    for label in name.split("."):
        lb = label.encode("utf-8")
        out += bytes([len(lb)]) + lb
    return out + b"\0"


def ens_lookup(name: str):
    inner = selector("contenthash(bytes32)") + namehash(name)
    dn = abi_enc_bytes(dns_wire(name))
    data = (selector("resolve(bytes,bytes)") + u256(64) + u256(64 + len(dn))
            + dn + abi_enc_bytes(inner))
    try:
        ret = eth_call(ETH_RPC, ENS_UNIVERSAL, data)
    except Reverted:                      # no resolver, or off-chain name
        return None
    out = {"source": "ens", "trust": "proof: Ethereum, checked by Helios"}
    out.update(decode_contenthash(abi_bytes(abi_bytes(ret))) or {})
    return out


# --------------------------------------------------- Unstoppable Domains

UNS_READERS = {
    "eth": "0x578853aa776Eef10CeE6c4dd2B5862bdcE767A8B",
    "polygon": "0x91EDd8708062bd4233f4Dd0FCE15A7cb4d500091",
    "base": "0x78c4b414e1abdf0de267deda01dffd4cd0817a16",
}
UNS_KEYS = ["dns.A", "dns.AAAA", "ipfs.html.value", "dweb.ipfs.hash",
            "browser.redirect_url", "forwarding.url"]


def abi_string_array(items):
    head, tail = [], b""
    for s in items:
        head.append(u256(32 * len(items) + len(tail)))
        sb = s.encode()
        tail += u256(len(sb)) + sb + b"\0" * (-len(sb) % 32)
    return u256(len(items)) + b"".join(head) + tail


def getdata_call(token: int) -> bytes:
    return (selector("getData(string[],uint256)") + u256(64) + u256(token)
            + abi_string_array(UNS_KEYS))


def decode_getdata(ret: bytes):
    if len(ret) < 96:
        return None
    owner = ret[44:64]
    if owner == b"\0" * 20:
        return None
    off = rd_u256(ret, 64)
    n = rd_u256(ret, off)
    base = off + 32
    vals = []
    for i in range(n):
        p = base + rd_u256(ret, base + 32 * i)
        ln = rd_u256(ret, p)
        vals.append(ret[p + 32:p + 32 + ln].decode("utf-8", "replace"))
    return dict(zip(UNS_KEYS, vals))


def evm_head_pin(urls, back: int) -> int:
    """A block a little behind the tip, so every provider has it."""
    errs = []
    for u in urls:
        try:
            return int(rpc(u, "eth_blockNumber", []), 16) - back
        except Exception as e:
            errs.append(f"{host_of(u)}: {e}")
    raise RuntimeError("no provider answered eth_blockNumber: " + "; ".join(errs))


def uns_majority(urls, chain: str, token: int):
    pin = hex(evm_head_pin(urls, 30))
    ret, count = quorum(lambda u: eth_call(u, UNS_READERS[chain], getdata_call(token), pin),
                        urls, f"UNS {chain} token {hex(token)[:12]}")
    return decode_getdata(ret), f"majority: {count} independent {chain.capitalize()} providers agree (not a proof)"


# Base: storage proofs against the output root Base posts on Ethereum.
# Chain of trust: Helios (Ethereum light client) -> Base SystemConfig ->
# dispute game factory -> latest proper game -> output root = keccak(0 ||
# stateRoot || messagePasserStorageRoot || blockHash) of a Base block ->
# Merkle proofs of the UNS registry's storage slots at that block.

class ProofUnavailable(Exception):
    pass


MESSAGE_PASSER = "0x4200000000000000000000000000000000000016"
UNS_SLOT_OWNER, UNS_SLOT_PRESET, UNS_SLOT_UNKNOWN, UNS_SLOT_EXPIRY, UNS_SLOT_RECORDS = 103, 203, 311, 313, 202
_base_state = {}
_base_lock = threading.Lock()


def l1_call(to: str, sig: str, args: bytes = b"") -> bytes:
    return eth_call(ETH_RPC, to, selector(sig) + args)


def addr_word(ret: bytes) -> str:
    return "0x" + ret[12:32].hex()


def base_anchor():
    """Latest Base output root on Ethereum that its anchor registry treats as
    proper (not blacklisted, retired or lost), read through Helios."""
    portal = addr_word(l1_call(BASE_SYSTEM_CONFIG, "optimismPortal()"))
    factory = addr_word(l1_call(BASE_SYSTEM_CONFIG, "disputeGameFactory()"))
    registry = addr_word(l1_call(portal, "anchorStateRegistry()"))
    want = rd_u256(l1_call(registry, "respectedGameType()"), 0)
    count = rd_u256(l1_call(factory, "gameCount()"), 0)
    for i in range(count - 1, max(count - 11, -1), -1):
        g = l1_call(factory, "gameAtIndex(uint256)", u256(i))
        gtype, created, game = rd_u256(g, 0), rd_u256(g, 32), addr_word(g[64:96])
        if gtype != want:
            continue
        arg = b"\0" * 12 + bytes.fromhex(game[2:])
        if not rd_u256(l1_call(registry, "isGameProper(address)", arg), 0):
            continue
        if rd_u256(l1_call(game, "status()"), 0) == 1:          # CHALLENGER_WINS
            continue
        try:
            l2 = rd_u256(l1_call(game, "l2SequenceNumber()"), 0)
        except Reverted:
            l2 = rd_u256(l1_call(game, "l2BlockNumber()"), 0)
        return {"game": game, "created": created, "l2": l2, "root": l1_call(game, "rootClaim()")[:32]}
    raise ProofUnavailable("no proper Base output root among the latest 10 games")


def base_state(max_age: int = 300):
    """Anchor plus the Base block it commits to, checked against the root."""
    with _base_lock:
        if _base_state and time.time() - _base_state["at"] < max_age:
            return _base_state
        a = base_anchor()
        forged = False
        for u in BASE_RPCS:
            try:
                blk = rpc(u, "eth_getBlockByNumber", [hex(a["l2"]), False])
                mp = rpc(u, "eth_getProof", [MESSAGE_PASSER, [], hex(a["l2"])])
            except Exception as e:
                log.info("Base provider %s: %s", host_of(u), e)
                continue
            state_root = bytes.fromhex(blk["stateRoot"][2:])
            root = k256(b"\0" * 32 + state_root + bytes.fromhex(mp["storageHash"][2:])
                        + bytes.fromhex(blk["hash"][2:]))
            ts = int(blk["timestamp"], 16)
            if root != a["root"]:
                log.warning("Base provider %s gives a block that does not match the output root", host_of(u))
                forged = True
                continue
            if not a["created"] - 6 * 3600 <= ts <= a["created"] + 60:
                log.warning("Base provider %s gives an implausible block time", host_of(u))
                forged = True
                continue
            _base_state.clear()
            _base_state.update(a, state_root=state_root, ts=ts, at=time.time())
            log.info("Base anchor: block %d, %d min old, game %s", a["l2"], (time.time() - ts) // 60, a["game"])
            return _base_state
        if forged:
            raise Disagree("Base providers contradict the output root posted on Ethereum")
    raise ProofUnavailable("no Base provider answered")


def map_slot(key: int, base: int) -> int:
    return int.from_bytes(k256(u256(key) + u256(base)), "big")


def proven_slots(st, addr: str, slots):
    """Reads storage slots at the anchored block and checks each against the
    state root; the provider's own claimed values are ignored."""
    slots = list(dict.fromkeys(slots))
    last, forged = None, False
    for u in BASE_RPCS:
        try:
            pf = rpc(u, "eth_getProof", [addr, [hex(s) for s in slots], hex(st["l2"])])
            acct = mpt_get(st["state_root"], bytes.fromhex(addr[2:]),
                           [bytes.fromhex(x[2:]) for x in pf["accountProof"]])
            if acct is None:
                raise ProofUnavailable("registry account absent")
            storage_root = rlp_decode(acct)[2]
            got = {}
            for sp in pf["storageProof"]:
                s = int(sp["key"], 16)
                v = mpt_get(storage_root, u256(s), [bytes.fromhex(x[2:]) for x in sp["proof"]])
                got[s] = int.from_bytes(rlp_decode(v), "big") if v else 0
            if set(got) != set(slots):
                raise ProofError("proof is missing slots")
            return got
        except (ProofError, ValueError, IndexError) as e:
            log.warning("Base provider %s sent a bad proof: %s", host_of(u), e)
            last, forged = e, True
        except ProofUnavailable:
            raise
        except Exception as e:
            log.info("Base provider %s: %s", host_of(u), e)
            last = e
    if forged:      # invalid proofs are evidence of tampering: answer nothing
        raise Disagree("Base providers sent invalid proofs")
    raise ProofUnavailable(f"no storage proof ({last})")


def proven_string(st, addr: str, slot: int, word: int) -> str:
    if word & 1 == 0:                                   # short string, in the slot
        raw = word.to_bytes(32, "big")[:(word & 0xFF) // 2]
    else:
        ln = (word - 1) // 2
        if ln > 4096:
            raise ProofUnavailable("record too long")
        first = int.from_bytes(k256(u256(slot)), "big")
        idx = [first + i for i in range((ln + 31) // 32)]
        got = proven_slots(st, addr, idx)
        raw = b"".join(got[s].to_bytes(32, "big") for s in idx)[:ln]
    return raw.decode("utf-8", "replace")


def uns_base_proven(token: int):
    st = base_state()
    reg = BASE_UNS_REGISTRY
    head = {name: map_slot(token, s) for name, s in (
        ("owner", UNS_SLOT_OWNER), ("preset", UNS_SLOT_PRESET),
        ("unknown", UNS_SLOT_UNKNOWN), ("expiry", UNS_SLOT_EXPIRY))}
    v = proven_slots(st, reg, head.values())
    owner, expiry = v[head["owner"]], v[head["expiry"]]
    if v[head["unknown"]]:
        raise ProofUnavailable("registry field 311 is set; layout not understood")
    if owner == 0 or (expiry and expiry <= st["ts"]):
        rec = None
    else:
        preset = v[head["preset"]] or token
        kslots = [map_slot(int.from_bytes(k256(k.encode()), "big"), map_slot(preset, UNS_SLOT_RECORDS))
                  for k in UNS_KEYS]
        words = proven_slots(st, reg, kslots)
        rec = {k: proven_string(st, reg, s, words[s]) for k, s in zip(UNS_KEYS, kslots)}
    # cross-check the storage reading with the official reader at the same block:
    # catches a registry upgrade that moved its storage
    try:
        official = decode_getdata(eth_call(BASE_RPCS[0], UNS_READERS["base"], getdata_call(token), hex(st["l2"])))
    except Reverted:
        official = None
    if official != rec:
        raise ProofUnavailable("proven storage differs from the reader's answer (registry layout changed?)")
    age = int(time.time() - st["ts"]) // 60
    return rec, f"proof: Base block {st['l2']} ({age} min old), anchored on Ethereum, checked by Helios"


def uns_get(chain: str, token: int):
    """Returns (records or None, trust)."""
    if chain == "eth":
        try:
            ret = eth_call(ETH_RPC, UNS_READERS["eth"], getdata_call(token))
        except Reverted:
            ret = b""
        return decode_getdata(ret), "proof: Ethereum, checked by Helios"
    if chain == "base":
        try:
            return uns_base_proven(token)
        except (ProofUnavailable, Reverted, RuntimeError, OSError, ValueError, KeyError) as e:
            log.warning("Base proof unavailable for %s, using provider majority: %s", hex(token)[:12], e)
            return uns_majority(BASE_RPCS, "base", token)
    return uns_majority(POLYGON_RPCS, "polygon", token)


def uns_lookup(name: str):
    tld = name.rsplit(".", 1)[-1]
    token = int.from_bytes(namehash(name), "big")
    chains = ["base"] if tld in UNS_BASE_TLDS else ["polygon", "eth"]
    for chain in chains:              # L2 first, like the official library
        try:
            rec, trust = uns_get(chain, token)
        except Reverted:
            rec = None
        if rec is None:
            continue
        out = {"source": f"uns-{chain}", "trust": trust,
               "a": parse_ips(rec["dns.A"], 4), "aaaa": parse_ips(rec["dns.AAAA"], 6)}
        cid = clean_cid(rec["ipfs.html.value"] or rec["dweb.ipfs.hash"])
        if cid:
            out["ipfs"] = cid
        red = rec["browser.redirect_url"] or rec["forwarding.url"]
        if red:
            out["redirect"] = red if "://" in red else "http://" + red
        return out
    return None


# ------------------------------------------------- Solana Name Service

ED_P = 2 ** 255 - 19
ED_D = (-121665 * pow(121666, ED_P - 2, ED_P)) % ED_P


def on_curve(b: bytes) -> bool:
    y = (int.from_bytes(b, "little") & ((1 << 255) - 1)) % ED_P
    u = (y * y - 1) % ED_P
    v = (ED_D * y * y + 1) % ED_P
    w = u * pow(v, ED_P - 2, ED_P) % ED_P
    return w == 0 or pow(w, (ED_P - 1) // 2, ED_P) == 1


def find_pda(seeds, program: bytes) -> bytes:
    for bump in range(255, -1, -1):
        h = hashlib.sha256(b"".join(seeds) + bytes([bump]) + program
                           + b"ProgramDerivedAddress").digest()
        if not on_curve(h):
            return h
    raise ValueError("no PDA")


NAME_PROGRAM = b58decode("namesLPneVptA9Z5rqUDD9tMTWEJwofgaYwp8cawRkX")
SOL_ROOT = b58decode("58PwtjSDuFHuUkYjH9BYnnQKHfwo9reZhC2zMJv9JPkx")
SNS_RECORDS = b58decode("HP3D4D1ZCmohQGFVms2SS4LCANgJyksBf5s1F77FuFjZ")
RECORDS_CENTRAL_STATE = find_pda([SNS_RECORDS], SNS_RECORDS)
Z32 = b"\0" * 32
SNS_RECORD_NAMES = ["IPFS", "url", "A"]


def sns_hash(s: str) -> bytes:
    return hashlib.sha256(b"SPL Name Service" + s.encode("utf-8")).digest()


def sns_key(label: str, parent: bytes, cls: bytes = Z32) -> bytes:
    return find_pda([sns_hash(label), cls, parent], NAME_PROGRAM)


def sns_domain_key(name: str) -> bytes:
    labels = name[:-len(".sol")].split(".")
    key = sns_key(labels[-1], SOL_ROOT)
    for sub in reversed(labels[:-1]):
        key = sns_key("\0" + sub, key)
    return key


def sol_accounts_one(url: str, keys):
    res = rpc(url, "getMultipleAccounts",
              [[b58encode(k) for k in keys], {"encoding": "base64", "commitment": "finalized"}])
    return [base64.b64decode(a["data"][0]) if a else None for a in res["value"]]


def sol_accounts(keys):
    """Account data that the Solana providers agree on, finalized only.
    Returns (accounts, "a/b"). Providers may sit a slot apart, so a
    disagreement is retried once before it counts."""
    for attempt in (0, 1):
        try:
            return quorum(lambda u: sol_accounts_one(u, keys), SOLANA_RPCS, f"SNS accounts {b58encode(keys[0])[:10]}")
        except Disagree:
            if attempt:
                raise
            time.sleep(2)


def sns_lookup(name: str):
    dk = sns_domain_key(name)
    v2 = [sns_key("\x02" + r, dk, RECORDS_CENTRAL_STATE) for r in SNS_RECORD_NAMES]
    v1 = [sns_key("\x01" + r, dk) for r in SNS_RECORD_NAMES]
    accts, count = sol_accounts([dk] + v2 + v1)
    domain = accts[0]
    if not domain:
        return None
    owner = domain[32:64]
    vals = {}
    for i, rname in enumerate(SNS_RECORD_NAMES):
        d2, d1 = accts[1 + i], accts[1 + len(SNS_RECORD_NAMES) + i]
        if d2 and len(d2) >= 104:          # records v2, only if not stale
            stale = int.from_bytes(d2[96:98], "little")
            roa = int.from_bytes(d2[98:100], "little")
            clen = int.from_bytes(d2[100:104], "little")
            lens = {0: 0, 1: 32, 2: 20, 3: 32}
            sl, rl = lens.get(stale, 0), lens.get(roa, 0)
            if stale == 1 and d2[104:104 + sl] == owner:
                start = 104 + sl + rl
                vals[rname] = d2[start:start + clen] if clen else d2[start:]
                continue
        if d1 and len(d1) > 96:            # records v1
            vals[rname] = d1[96:].rstrip(b"\0")
    out = {"source": "sns", "a": [], "aaaa": [],
           "trust": f"majority: {count} independent Solana providers agree (not a proof)"}
    a = vals.get("A")
    if a:
        if len(a) == 4:
            out["a"] = [str(ipaddress.IPv4Address(a))]
        else:
            out["a"] = parse_ips(a.decode("utf-8", "replace"), 4)
    cid = clean_cid(vals.get("IPFS", b"").decode("utf-8", "replace"))
    if cid:
        out["ipfs"] = cid
    url = vals.get("url", b"").decode("utf-8", "replace").strip()
    if url:
        out["redirect"] = url if "://" in url else "https://" + url
    return out


# ---------------------------------------------------------------- lookup

_cache = {}
_cache_lock = threading.Lock()


def backend_for(name: str):
    tld = name.rsplit(".", 1)[-1]
    if tld == "eth":
        return ens_lookup
    if tld == "sol":
        return sns_lookup
    if tld in UNS_POL_TLDS or tld in UNS_BASE_TLDS:
        return uns_lookup
    return None


def lookup(name: str):
    """Returns a dict (a, aaaa, ipfs, ipns, redirect) or None if unknown."""
    name = normalize(name)
    now = time.time()
    with _cache_lock:
        hit = _cache.get(name)
        if hit and hit[0] > now:
            return hit[1]
    fn = backend_for(name)
    if fn is None or "." not in name:
        return None
    res = fn(name)
    if (res is None or not has_answer(res)) and name.startswith("www."):
        res2 = fn(name[4:])
        if res2 and has_answer(res2):
            res = res2
    with _cache_lock:
        _cache[name] = (now + (TTL if res else NEG_TTL), res)
        if len(_cache) > 5000:
            _cache.clear()
    log.info("lookup %s -> %s", name, res)
    return res


def has_answer(r) -> bool:
    return bool(r.get("a") or r.get("aaaa") or r.get("ipfs") or r.get("ipns") or r.get("redirect"))


# ------------------------------------------------------------ DNS side

def run_dns():
    from dnslib import AAAA, QTYPE, RCODE, RR, TXT, A
    from dnslib.server import BaseResolver, DNSLogger, DNSServer

    class Resolver(BaseResolver):
        def resolve(self, request, handler):
            reply = request.reply()
            qname = request.q.qname
            name = str(qname).rstrip(".").lower()
            if backend_for(name) is None:
                reply.header.rcode = RCODE.REFUSED
                return reply
            try:
                r = lookup(name)
            except Exception as e:                       # backend down etc.
                log.warning("lookup %s failed: %s", name, e)
                reply.header.rcode = RCODE.SERVFAIL
                return reply
            if not r:
                reply.header.rcode = RCODE.NXDOMAIN
                return reply
            web = r.get("ipfs") or r.get("ipns") or r.get("redirect")
            qt = request.q.qtype
            if qt in (QTYPE.A, QTYPE.ANY):
                for ip in r.get("a") or ([GATEWAY_IP] if web else []):
                    reply.add_answer(RR(qname, QTYPE.A, rdata=A(ip), ttl=TTL))
            if qt in (QTYPE.AAAA, QTYPE.ANY) and not (web and not r.get("a")):
                for ip in r.get("aaaa") or []:
                    reply.add_answer(RR(qname, QTYPE.AAAA, rdata=AAAA(ip), ttl=TTL))
            if qt in (QTYPE.TXT, QTYPE.ANY) and r.get("trust"):
                reply.add_answer(RR(qname, QTYPE.TXT, rdata=TXT("web3-bridge " + r["trust"]), ttl=TTL))
            return reply

    quiet = DNSLogger(log="-request,-reply,-truncated,-data,-recv,-send", prefix=False)
    for tcp in (False, True):
        DNSServer(Resolver(), address="0.0.0.0", port=53, tcp=tcp, logger=quiet).start_thread()


# ----------------------------------------------------------- HTTP side

HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization",
       "te", "trailers", "transfer-encoding", "upgrade"}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


_opener = urllib.request.build_opener(NoRedirect)


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "web3-bridge"

    def log_message(self, fmt, *args):
        log.debug("http %s %s", self.address_string(), fmt % args)

    def _text(self, code, msg):
        body = (msg + "\n").encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        host = (self.headers.get("Host") or "").split(":")[0].strip().rstrip(".").lower()
        if self.path == "/health" and backend_for(host) is None:
            return self._text(200, "ok")
        if backend_for(host) is None:
            return self._text(404, f"web3-bridge: {host or '?'} is not a web3 name")
        try:
            r = lookup(host)
        except Exception as e:
            return self._text(502, f"web3-bridge: lookup of {host} failed: {e}")
        if not r:
            return self._text(404, f"web3-bridge: {host} is not registered")
        self.trust = r.get("trust", "")
        if r.get("ipfs") or r.get("ipns"):
            kind = "ipfs" if r.get("ipfs") else "ipns"
            return self._proxy(f"/{kind}/{r[kind]}")
        red = r.get("redirect", "")
        # the record is written by the name's owner: refuse anything that
        # could break out of the Location header (control characters)
        if red.startswith(("http://", "https://")) and red.isprintable():
            self.send_response(302)
            self.send_header("X-Web3-Verify", self.trust)
            self.send_header("Location", red)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None
        return self._text(404, f"web3-bridge: {host} has no website record")

    def _proxy(self, prefix):
        url = KUBO + prefix + self.path
        fwd = {k: v for k, v in self.headers.items()
               if k.lower() in ("accept", "accept-language", "range", "if-none-match",
                                "if-modified-since", "user-agent")}
        req = urllib.request.Request(url, headers=fwd, method=self.command)
        try:
            resp = _opener.open(req, timeout=180)
        except urllib.error.HTTPError as e:
            resp = e                     # 3xx/4xx/5xx from the gateway
        except Exception as e:
            return self._text(504, f"web3-bridge: IPFS gateway: {e}")
        with resp:
            self.send_response(resp.status if hasattr(resp, "status") else resp.code)
            for k, v in resp.headers.items():
                if k.lower() in HOP:
                    continue
                if k.lower() == "location" and v.startswith(prefix):
                    v = v[len(prefix):] or "/"
                self.send_header(k, v)
            self.send_header("X-Web3-Verify", getattr(self, "trust", ""))
            self.send_header("Connection", "close")
            self.end_headers()
            if self.command == "HEAD":
                return None
            while True:
                chunk = resp.read(65536)
                if not chunk:
                    break
                self.wfile.write(chunk)
        return None


def keep_base_anchor():
    """Refreshes the Base output root in the background, so a lookup rarely
    waits for the ~10 Helios calls it takes."""
    while True:
        try:
            base_state(max_age=200)
        except Exception as e:
            log.warning("Base anchor refresh failed: %s", e)
        time.sleep(240)


def serve():
    run_dns()
    if UNS_BASE_TLDS:
        threading.Thread(target=keep_base_anchor, daemon=True).start()
    srv = http.server.ThreadingHTTPServer(("0.0.0.0", 8080), Handler)
    srv.daemon_threads = True
    log.info("web3-bridge up: dns :53, http :8080; %d Polygon + %d Base UNS endings",
             len(UNS_POL_TLDS), len(UNS_BASE_TLDS))
    srv.serve_forever()


def selftest():
    ok = True
    def check(label, got, want):
        nonlocal ok
        good = got == want
        ok &= good
        print(f"{'OK ' if good else 'BAD'} {label}: {got}" + ("" if good else f" (want {want})"))
    check("namehash(eth)", namehash("eth").hex(),
          "93cdeb708b7545dc668eb9280176169d1c33cfd8ed6f04690a0bcc88a93fc4ae")
    check("b58 roundtrip", b58encode(b58decode("namesLPneVptA9Z5rqUDD9tMTWEJwofgaYwp8cawRkX")),
          "namesLPneVptA9Z5rqUDD9tMTWEJwofgaYwp8cawRkX")
    acct = sol_accounts([sns_domain_key("bonfida.sol")])[0][0]
    check("bonfida.sol account parent is .sol root",
          b58encode(acct[0:32]) if acct else None,
          "58PwtjSDuFHuUkYjH9BYnnQKHfwo9reZhC2zMJv9JPkx")
    # a Merkle proof that is tampered with must not verify
    st = base_state()
    slot = map_slot(1, UNS_SLOT_OWNER)
    pf = rpc(BASE_RPCS[0], "eth_getProof", [BASE_UNS_REGISTRY, [hex(slot)], hex(st["l2"])])
    nodes = [bytes.fromhex(x[2:]) for x in pf["accountProof"]]
    good = mpt_get(st["state_root"], bytes.fromhex(BASE_UNS_REGISTRY[2:]), nodes)
    check("Base registry account proven against the output root", good is not None, True)
    bad = nodes[:-1] + [nodes[-1][:-1] + bytes([nodes[-1][-1] ^ 1])]
    try:
        mpt_get(st["state_root"], bytes.fromhex(BASE_UNS_REGISTRY[2:]), bad)
        tampered = "accepted"
    except ProofError:
        tampered = "rejected"
    check("tampered proof", tampered, "rejected")
    # libp2p-key IPNS contenthash (identity multihash) must give a base32 CID
    got = decode_contenthash(bytes.fromhex(
        "e50101720024080112200102030405060708090a0b0c0d0e0f10"
        "1112131415161718191a1b1c1d1e1f20"))
    check("ipns contenthash decode is a base32 CID",
          got["ipns"].startswith("b") and got["ipns"].isalnum(), True)
    return ok


if __name__ == "__main__":
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"),
                        format="%(asctime)s %(levelname)s %(message)s")
    cmd = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if cmd == "lookup":
        for n in sys.argv[2:]:
            try:
                print(n, json.dumps(lookup(n)))
            except Exception as e:
                print(n, "ERROR", e)
    elif cmd == "selftest":
        sys.exit(0 if selftest() else 1)
    else:
        serve()
