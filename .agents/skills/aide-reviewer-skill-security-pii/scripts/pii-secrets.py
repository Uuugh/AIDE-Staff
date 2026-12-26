#!/usr/bin/env python3
"""Layer 1: redact secrets and personal data from stdin with the standard library.

Exit: 0 clean, 10 when text was redacted, 2 usage error.
Each stderr line names a detector and character offsets, never the matched text.
"""
import re
import sys

PLACEHOLDER = 'REDACTED'
SEP = r'(?:[ \t.-]|\r?\n|%20)'

IBAN_LENGTH = {
    'AD': 24, 'AE': 23, 'AL': 28, 'AT': 20, 'AU': 23, 'BA': 20, 'BE': 16,
    'BG': 22, 'BH': 22, 'BR': 29, 'BY': 28, 'CH': 21, 'CR': 22, 'CY': 28,
    'CZ': 24, 'DE': 22, 'DK': 18, 'DO': 28, 'EE': 20, 'EG': 29, 'ES': 24,
    'FI': 18, 'FO': 18, 'FR': 27, 'GB': 22, 'GE': 22, 'GI': 23, 'GL': 18,
    'GR': 27, 'GT': 28, 'HR': 21, 'HU': 28, 'IE': 22, 'IL': 23, 'IQ': 23,
    'IS': 26, 'IT': 27, 'JO': 30, 'KW': 30, 'KZ': 20, 'LB': 28, 'LI': 21,
    'LT': 20, 'LU': 20, 'LV': 21, 'LY': 25, 'MC': 27, 'MD': 24, 'ME': 22,
    'MK': 19, 'MR': 27, 'MT': 31, 'MU': 30, 'NL': 18, 'NO': 15, 'OM': 23,
    'PK': 24, 'PL': 28, 'PS': 29, 'PT': 25, 'QA': 29, 'RO': 24, 'RS': 22,
    'SA': 24, 'SE': 24, 'SI': 19, 'SK': 24, 'SM': 27, 'ST': 25, 'SV': 28,
    'TL': 23, 'TN': 24, 'TR': 26, 'UA': 29, 'VA': 22, 'VG': 24, 'XK': 20,
}

WEAK_VALUES = {'redacted', 'changeme', 'change_me', 'placeholder', 'example',
               'none', 'null', 'true', 'false', 'xxxxxx', 'xxxxxxxx'}


def digit(ch):
    return '0' <= ch <= '9'


def valid_ipv4_private(raw):
    return all(0 <= int(o) <= 255 for o in raw.split('.'))


def luhn(digits):
    if not 13 <= len(digits) <= 19 or len(set(digits)) < 2:
        return False
    parity = len(digits) % 2
    total = 0
    for i, ch in enumerate(digits):
        value = ord(ch) - 48
        if i % 2 == parity:
            value *= 2
            if value > 9:
                value -= 9
        total += value
    return total % 10 == 0


def separated_token(text, pos, backwards):
    """Return the digit token next to the separator starting at pos."""
    if backwards:
        i = pos - 1
        while i >= 0 and digit(text[i]):
            i -= 1
        return text[i + 1:pos]
    i = pos + 2 if text[pos:pos + 2] == '\r\n' else pos + 1
    j = i
    while j < len(text) and digit(text[j]):
        j += 1
    return text[i:j]


def valid_card(text, start, end, raw):
    digits = re.sub(r'[ \t.-]|\r?\n|%20', '', raw)
    if digits[0] not in '23456' or not luhn(digits):
        return False
    if start and digit(text[start - 1]):
        return False
    if end < len(text) and digit(text[end]):
        return False
    if len(digits) == len(raw):
        return True
    # For grouped numbers, avoid matching a slice of a longer digit group chain.
    if start and text[start - 1] in ' \t.-':
        if len(separated_token(text, start - 1, True)) >= 3:
            return False
    if start >= 2 and text[start - 2:start] == '\r\n':
        if len(separated_token(text, start - 2, True)) >= 3:
            return False
    if end < len(text) and text[end] in ' \t.-':
        if len(separated_token(text, end, False)) >= 3:
            return False
    if text[end:end + 2] == '\r\n':
        if len(separated_token(text, end, False)) >= 3:
            return False
    return True


def valid_ssn(raw):
    area, group, serial = (int(x) for x in re.split(r'(?:-\r?\n|-|\r?\n)', raw))
    return 1 <= area <= 899 and area != 666 and 1 <= group <= 99 and 1 <= serial <= 9999


def valid_iban(raw):
    raw = re.sub(r'[\s-]', '', raw).upper()
    if IBAN_LENGTH.get(raw[:2]) != len(raw):
        return False
    value = 0
    for ch in raw[4:] + raw[:4]:
        if '0' <= ch <= '9':
            value = (value * 10 + ord(ch) - 48) % 97
        else:
            value = (value * 100 + ord(ch) - 55) % 97
    return value == 1


def valid_assignment(raw):
    low = raw.lower()
    if low in WEAK_VALUES or low == PLACEHOLDER.lower():
        return False
    if raw.startswith(('<', '${', '***', 'xxx', 'XXX')):
        return False
    return True


def assignment_group(m):
    return 'q' if m.group('q') is not None else 'u'


# (kind, pattern, group, validator, needs_bounds).
# Specific tokens come before generic lines.
PATTERNS = [
    ('private_key_block', re.compile(
        r'(?i)-----BEGIN ([A-Z0-9 ]*)PRIVATE KEY-----[\s\S]{0,20000}?-----END \1PRIVATE KEY-----'), 0, None, False),
    ('aws_access_key', re.compile(r'(?i:akia|asia)[0-9A-Z]{16}'), 0, None, False),
    ('github_token', re.compile(r'(?i:gh[pousr]_)[A-Za-z0-9]{36}'), 0, None, False),
    ('github_pat', re.compile(r'(?i:github_pat_)[A-Za-z0-9_]{22,255}'), 0, None, False),
    ('slack_token', re.compile(r'(?i:xox[baprs])-[A-Za-z0-9-]{10,72}'), 0, None, False),
    ('stripe_key', re.compile(r'(?i:(?:sk|rk)_(?:live|test)_)[0-9A-Za-z]{24,}'), 0, None, False),
    ('google_api_key', re.compile(r'(?i:aiza)[0-9A-Za-z_-]{35,}'), 0, None, False),
    ('anthropic_key', re.compile(r'(?i:sk-ant-)[A-Za-z0-9_-]{20,}'), 0, None, False),
    ('openai_key', re.compile(r'(?i:sk-(?!ant-))[A-Za-z0-9_-]{20,}'), 0, None, False),
    ('cloudflare_token', re.compile(r'(?i:cfat_)[A-Za-z0-9_-]{20,}'), 0, None, False),
    ('jwt', re.compile(r'(?i:eyj)[A-Za-z0-9_-]{5,}\.(?i:eyj)[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}'), 0, None, False),
    ('email', re.compile(r'(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'), 0, None, False),
    ('phone', re.compile(
        r'(?<![0-9+])(?:\+[1-9][0-9]{0,2}' + SEP + r'?)?(?:\([0-9]{3}\)' + SEP + r'?|[0-9]{3}' + SEP + r')'
        r'[0-9]{3}' + SEP + r'[0-9]{4}(?![0-9])'), 0, None, False),
    ('phone', re.compile(r'(?<!\w)\+[1-9][0-9]{7,14}(?![0-9])'), 0, None, False),
    ('ipv4_private', re.compile(
        r'(?<![0-9.])(?:10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}'
        r'|127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}'
        r'|192\.168\.[0-9]{1,3}\.[0-9]{1,3}'
        r'|172\.(?:1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}'
        r'|169\.254\.[0-9]{1,3}\.[0-9]{1,3})(?![0-9.])'), 0, valid_ipv4_private, False),
    ('credit_card', re.compile(
        r'(?<![0-9])[0-9]{4}' + SEP + r'[0-9]{4}' + SEP + r'[0-9]{4}' + SEP + r'[0-9]{1,7}(?![0-9])'), 0, valid_card, True),
    ('credit_card', re.compile(
        r'(?<![0-9])[0-9]{4}' + SEP + r'[0-9]{6}' + SEP + r'[0-9]{5}(?![0-9])'), 0, valid_card, True),
    ('credit_card', re.compile(
        r'(?<![0-9])[0-9]{4}' + SEP + r'[0-9]{3,4}' + SEP + r'[0-9]{3,4}' + SEP + r'[0-9]{1,4}(?![0-9])'), 0, valid_card, True),
    ('credit_card', re.compile(
        r'(?<![0-9])[0-9]{4}' + SEP + r'[0-9]{4}' + SEP + r'[0-9]{4}' + SEP + r'[0-9]{4}' + SEP + r'[0-9]{1,3}(?![0-9])'), 0, valid_card, True),
    ('credit_card', re.compile(r'(?<![0-9])[0-9]{13,19}(?![0-9])'), 0, valid_card, True),
    ('us_ssn', re.compile(r'(?<![0-9])[0-9]{3}(?:-|\r?\n)[0-9]{2}(?:-|\r?\n)[0-9]{4}(?![0-9])'), 0, valid_ssn, False),
    ('iban', re.compile(r'(?i:[A-Z]{2})[0-9]{2}[A-Z0-9]{11,30}(?![A-Z0-9])'), 0, valid_iban, False),
    ('iban', re.compile(
        r'(?i:[A-Z]{2})[0-9]{2}(?:(?:[ \t-]|\r?\n)[A-Z0-9]{4}){2,7}'
        r'(?:(?:[ \t-]|\r?\n)[A-Z0-9]{1,4})?(?![A-Z0-9])'), 0, valid_iban, False),
    ('assignment', re.compile(
        r"(?i)[ \t]*[^#\n]{0,60}?(?:password|passwd|secret|api[_-]?key|token)\\?[\"']?\\?[ \t]*[:=]"
        r"(?:[ \t]*\r?\n)?[ \t]*"
        r"(?:\\?['\"](?P<q>[^'\"\n]{6,200}?)\\?['\"]|(?P<u>[^\s'\"#,;\n]{6,200}))"),
     assignment_group, valid_assignment, False),
]


def detect_secrets_hits(text):
    """Add findings from detect-secrets when it imports. Never require it."""
    try:
        from detect_secrets.core.scan import scan_line
    except Exception:
        return []
    out = []
    base = 0
    for line in text.splitlines(True):
        try:
            for finding in scan_line(line):
                val = getattr(finding, 'secret_value', None)
                if val is None:
                    val = getattr(finding, 'raw_secret', None)
                if not isinstance(val, str) or not val:
                    continue
                start = line.find(val)
                if start < 0:
                    continue
                plugin = getattr(finding, 'plugin', None)
                name = getattr(plugin, '__name__', 'secret')
                out.append((base + start, base + start + len(val), 'detect_secrets:' + str(name)))
        except Exception:
            pass
        base += len(line)
    return out


def redact(text):
    found = []
    for kind, regex, group, validator, bounds in PATTERNS:
        for m in regex.finditer(text):
            g = group(m) if callable(group) else group
            start, end = m.span(g)
            if start < 0:
                continue
            raw = m.group(g)
            if validator is not None:
                if bounds:
                    if not validator(text, start, end, raw):
                        continue
                elif not validator(raw):
                    continue
            found.append((start, end, kind))
    found.extend(detect_secrets_hits(text))
    found.sort(key=lambda f: (f[0], -(f[1] - f[0])))
    chosen, last = [], 0
    for start, end, kind in found:
        if start < last:
            continue
        chosen.append((start, end, kind))
        last = end
    out, pos = [], 0
    for start, end, kind in chosen:
        out.append(text[pos:start])
        out.append(PLACEHOLDER)
        sys.stderr.write('%s %d:%d\n' % (kind, start, end))
        pos = end
    out.append(text[pos:])
    return ''.join(out), bool(chosen)


def main(a):
    if a in ([], ['--help']):
        sys.stdout.write('Usage: pii-secrets.py < stdin > stdout\nRedacts secrets and personal data. Exit 0 clean, 10 found, 2 usage.\n')
        return 0
    sys.stderr.write('pii-secrets.py: usage error\n')
    return 2


if __name__ == '__main__':
    if len(sys.argv) > 1:
        sys.exit(main(sys.argv[1:]))
    try:
        raw = sys.stdin.buffer.read().decode('utf-8', 'surrogateescape')
        clean, hit = redact(raw)
        sys.stdout.buffer.write(clean.encode('utf-8', 'surrogateescape'))
        sys.exit(10 if hit else 0)
    except Exception:
        sys.stderr.write('pii-secrets.py: scan error\n')
        sys.exit(1)
