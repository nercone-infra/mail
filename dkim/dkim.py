"""Rotates the DKIM (RFC 6376) keys of rspamd and publishes them in DNS
through the Cloudflare API.

Keys are files DOMAIN.SELECTOR.key in DKIM_DIRECTORY, the selector being the
UTC date of creation (YYYYMMDD); selectors.map holds the signing selector of
each domain (rspamd reloads it when it changes). For every domain of
DKIM_DOMAINS, every DKIM_CHECK_INTERVAL:

1. A domain without a signing key, or whose key is DKIM_ROTATE_INTERVAL old,
   gets a new key, and its TXT record SELECTOR._domainkey.DOMAIN is created.
2. Once the new key is DKIM_PUBLISH_DELAY old and its record is published,
   it becomes the signing key. The previous key is now retired.
3. DKIM_RETIRE_DELAY after that, retired keys and their records are removed
   (messages signed with them are delivered and verified by then).

The age of a key is the modification time of its file.

    dkim.py run      the loop above
    dkim.py check    one pass
    dkim.py print    prints the TXT records of the keys
"""

import base64
import os
import pwd
import re
import subprocess
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Dict, List, Optional

from cloudflare import CloudflareDNS, CloudflareError


class TXTContent:
    """TXT RDATA as character strings of at most 255 octets (RFC 1035 section
    3.3.14), in the quoted presentation format."""

    MAX_LENGTH = 255
    QUOTED = re.compile(r'"((?:[^"\\]|\\.)*)"')

    @classmethod
    def format(cls, text: str) -> str:
        chunks = [text[index:index + cls.MAX_LENGTH] for index in range(0, len(text), cls.MAX_LENGTH)] or [""]
        return " ".join('"' + chunk.replace("\\", "\\\\").replace('"', '\\"') + '"' for chunk in chunks)

    @classmethod
    def parse(cls, content: str) -> str:
        """The concatenated strings (RFC 6376 section 3.6.2.2)."""
        strings = cls.QUOTED.findall(content)
        if not strings:
            return content
        return "".join(re.sub(r"\\(.)", r"\1", string) for string in strings)


@dataclass
class DKIMKey:
    domain: str
    selector: str
    path: Path

    def created(self) -> datetime:
        return datetime.fromtimestamp(self.path.stat().st_mtime, timezone.utc)

    def record_name(self) -> str:
        return f"{self.selector}._domainkey.{self.domain}"

    def record_text(self, openssl: str = "openssl") -> str:
        public_key = subprocess.run(
            [openssl, "pkey", "-in", str(self.path), "-pubout", "-outform", "DER"],
            check=True,
            capture_output=True,
        ).stdout
        return "v=DKIM1; k=rsa; p=" + base64.b64encode(public_key).decode()


@dataclass
class DKIMKeyStore:
    directory: Path
    bits: int = 2048
    owner: Optional[str] = "_rspamd"
    openssl: str = "openssl"

    SELECTOR = re.compile(r"^[0-9]{8}$")

    @property
    def map_path(self) -> Path:
        return self.directory / "selectors.map"

    def keys(self, domain: str) -> List[DKIMKey]:
        """The keys of a domain, oldest first."""
        keys: List[DKIMKey] = []
        prefix = domain + "."
        for path in self.directory.iterdir():
            name = path.name
            if not (name.startswith(prefix) and name.endswith(".key")):
                continue
            selector = name[len(prefix):-len(".key")]
            if self.SELECTOR.match(selector):
                keys.append(DKIMKey(domain, selector, path))
        return sorted(keys, key=lambda key: key.selector)

    def activated(self) -> Optional[datetime]:
        """The last change of selectors.map: no domain switched keys later."""
        if not self.map_path.exists():
            return None
        return datetime.fromtimestamp(self.map_path.stat().st_mtime, timezone.utc)

    def selectors(self) -> Dict[str, str]:
        selectors: Dict[str, str] = {}
        if self.map_path.exists():
            for line in self.map_path.read_text().splitlines():
                fields = line.split()
                if len(fields) == 2 and not line.startswith("#"):
                    selectors[fields[0]] = fields[1]
        return selectors

    def active(self, domain: str) -> Optional[DKIMKey]:
        selector = self.selectors().get(domain)
        if selector is None:
            return None
        key = DKIMKey(domain, selector, self.directory / f"{domain}.{selector}.key")
        return key if key.path.exists() else None

    def activate(self, key: DKIMKey) -> None:
        lines = [line for line in (self.map_path.read_text().splitlines() if self.map_path.exists() else []) if line.split()[:1] != [key.domain]]
        lines.append(f"{key.domain} {key.selector}")
        temporary = self.map_path.with_name(self.map_path.name + ".tmp")
        temporary.write_text("\n".join(lines) + "\n")
        self.chown(temporary)
        temporary.rename(self.map_path)

    def generate(self, domain: str, now: datetime) -> DKIMKey:
        key = DKIMKey(domain, f"{now.astimezone(timezone.utc):%Y%m%d}", Path())
        key.path = self.directory / f"{domain}.{key.selector}.key"
        if key.path.exists():
            raise FileExistsError(key.path)
        temporary = key.path.with_name(key.path.name + ".tmp")
        old_umask = os.umask(0o077)
        try:
            subprocess.run(
                [self.openssl, "genpkey", "-algorithm", "RSA", "-pkeyopt", f"rsa_keygen_bits:{self.bits}", "-out", str(temporary)],
                check=True,
                capture_output=True,
            )
        finally:
            os.umask(old_umask)
        self.chown(temporary)
        temporary.rename(key.path)
        return key

    def remove(self, key: DKIMKey) -> None:
        key.path.unlink()

    def chown(self, path: Path) -> None:
        if self.owner:
            user = pwd.getpwnam(self.owner)
            os.chown(path, user.pw_uid, user.pw_gid)


@dataclass
class DKIMRotator:
    store: DKIMKeyStore
    dns: CloudflareDNS
    domains: List[str]
    ttl: int = 3600
    rotate_interval: timedelta = timedelta(days=90)
    publish_delay: timedelta = timedelta(days=1)
    retire_delay: timedelta = timedelta(days=7)

    def publish(self, key: DKIMKey) -> None:
        text = key.record_text(self.store.openssl)
        records = self.dns.records(key.record_name(), "TXT")
        matching = [record for record in records if TXTContent.parse(record.content) == text]
        if matching:
            keep = matching[0]
        elif records:
            keep = records[0]
            self.dns.update(keep, content=TXTContent.format(text))
            log(f"updated the TXT record of {key.record_name()}")
        else:
            self.dns.create(key.record_name(), "TXT", self.ttl, content=TXTContent.format(text), comment="DKIM")
            log(f"created the TXT record of {key.record_name()}")
            return
        # A selector must have one key record (RFC 6376 section 3.6.2.2).
        for record in records:
            if record is not keep:
                self.dns.delete(record)
                log(f"deleted an extra TXT record of {key.record_name()}")

    def unpublish(self, key: DKIMKey) -> None:
        for record in self.dns.records(key.record_name(), "TXT"):
            self.dns.delete(record)
            log(f"deleted the TXT record of {key.record_name()}")

    def check_domain(self, domain: str, now: datetime) -> None:
        active = self.store.active(domain)
        keys = self.store.keys(domain)
        newer = [key for key in keys if active is None or key.selector > active.selector]
        if newer:
            pending = newer[-1]
            self.publish(pending)
            if now - pending.created() >= self.publish_delay:
                self.store.activate(pending)
                log(f"{domain} is signed with {pending.selector}")
            return
        if active is None:
            key = self.store.generate(domain, now)
            log(f"generated {key.path.name}")
            self.publish(key)
            return
        self.publish(active)
        age = now - active.created()
        # Retire DKIM_RETIRE_DELAY after the switch, which was at least
        # DKIM_PUBLISH_DELAY after the creation (later if it was delayed).
        switched = max(active.created() + self.publish_delay, self.store.activated() or now)
        if now - switched >= self.retire_delay:
            for key in keys:
                if key.selector < active.selector:
                    self.unpublish(key)
                    self.store.remove(key)
                    log(f"removed {key.path.name}")
        if age >= self.rotate_interval and f"{now.astimezone(timezone.utc):%Y%m%d}" != active.selector:
            key = self.store.generate(domain, now)
            log(f"generated {key.path.name}")
            self.publish(key)

    def check(self, now: datetime) -> bool:
        complete = True
        for domain in self.domains:
            try:
                self.check_domain(domain, now)
            except Exception as error:  # the other domains and the next pass go on
                log(f"{domain}: {error!r}")
                complete = False
        return complete

    def records(self) -> List[str]:
        lines: List[str] = []
        selectors = self.store.selectors()
        for domain in self.domains:
            for key in self.store.keys(domain):
                state = "signing" if selectors.get(domain) == key.selector else "not signing"
                lines.append(f'{key.record_name()}. TXT {TXTContent.format(key.record_text(self.store.openssl))} ; {state}')
        return lines


def log(message: str) -> None:
    print(f"dkim: {message}", file=sys.stderr, flush=True)


def seconds(name: str, default: int) -> timedelta:
    return timedelta(seconds=int(os.environ.get(name, str(default))))


def main(arguments: List[str]) -> int:
    command = arguments[0] if arguments else "run"
    rotator = DKIMRotator(
        store=DKIMKeyStore(
            directory=Path(os.environ.get("DKIM_DIRECTORY", "/var/lib/rspamd/dkim")),
            bits=int(os.environ.get("DKIM_KEY_BITS", "2048")),
            owner=os.environ.get("DKIM_KEY_OWNER", "_rspamd") or None,
        ),
        dns=CloudflareDNS(os.environ.get("CLOUDFLARE_API_TOKEN", "")),
        domains=os.environ.get("DKIM_DOMAINS", "").split(),
        ttl=int(os.environ.get("DKIM_TXT_TTL", "3600")),
        rotate_interval=seconds("DKIM_ROTATE_INTERVAL", 90 * 86400),
        publish_delay=seconds("DKIM_PUBLISH_DELAY", 86400),
        retire_delay=seconds("DKIM_RETIRE_DELAY", 7 * 86400),
    )
    check_interval = seconds("DKIM_CHECK_INTERVAL", 3600)
    if command == "print":
        print("\n".join(rotator.records()))
        return 0
    if command not in ("run", "check"):
        print(f"Usage: {sys.argv[0]} [run|check|print]", file=sys.stderr)
        return 2
    if not rotator.dns.token:
        log("CLOUDFLARE_API_TOKEN is required")
        return 1
    while True:
        complete = rotator.check(datetime.now(timezone.utc))
        if command == "check":
            return 0 if complete else 1
        time.sleep(check_interval.total_seconds())


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
