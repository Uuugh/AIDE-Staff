#!/bin/sh
# test-pii.sh - known inputs and attacks for the local PII filters.
# Shell: POSIX sh. Needs: python3, cmp, grep, mktemp, shellcheck for lint.
set -eu

here=$(dirname -- "$0")
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT INT TERM
fails=0
passes=0

fail() {
  printf 'FAIL  %s\n' "$*"
  fails=$((fails + 1))
}

ok() {
  passes=$((passes + 1))
}

assert() { # name command [args...]
  name=$1
  shift
  if "$@"; then
    ok
  else
    fail "$name"
  fi
}

expect() { # name script infile want_exit
  code=0
  python3 "$here/$2" < "$3" > "$tmp/out" 2> "$tmp/err" || code=$?
  if [ "$code" -ne "$4" ]; then
    fail "$1: exit $code, want $4"
    return 1
  fi
  ok
  return 0
}

no_leak() { # name secret
  if grep -Fq -- "$2" "$tmp/out" || grep -Fq -- "$2" "$tmp/err"; then
    fail "$1: leaked a matched value"
  else
    ok
  fi
}

# Each fake secret on its own line, with its detector name.
while IFS='|' read -r name secret detector; do
  printf '%s\n' "$secret" | sed 's/@@//g' > "$tmp/case"   # the markers keep token-shaped text out of the repo
  expect "layer 1 $name" pii-secrets.py "$tmp/case" 10 || continue
  if ! grep -Fq 'REDACTED' "$tmp/out"; then
    fail "layer 1 $name: no placeholder in stdout"
  else
    ok
  fi
  if ! grep -Fq "$detector" "$tmp/err"; then
    fail "layer 1 $name: missing detector $detector in stderr"
  else
    ok
  fi
  no_leak "layer 1 $name" "$secret"
  cp "$tmp/out" "$tmp/first"
  expect "layer 1 $name second pass" pii-secrets.py "$tmp/first" 0 || continue
  if cmp -s "$tmp/first" "$tmp/out"; then
    ok
  else
    fail "layer 1 $name: second pass changed text"
  fi
done <<'EOF'
aws|AKIAIOSFODNN7EXAMPLE|aws_access_key
github|ghp_@@123456789012345678901234567890123456|github_token
github_pat|gith@@ub_pat_11ABCDEFG0abcdefghijklmnopqrstuvwxyz_123456789012345678|github_pat
slack|xoxb@@-123456789012-123456789012-abcdefghijklmnopqrstuvwx|slack_token
stripe|sk_l@@ive_1234567890abcdefghijklmnop|stripe_key
google|AIza@@SyD-1234567890abcdefghijklmnopqrstuvwxyz12|google_api_key
anthropic|sk-a@@nt-api03-abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ|anthropic_key
openai|sk-abcdefghijklmnopqrstuvwxyz0123456789|openai_key
cloudflare|cfat@@_abcdefghijklmnopqrstuvwxyz0123456789|cloudflare_token
jwt|eyJh@@bGciOiJIUzI1NiJ9.eyJz@@dWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U|jwt
email|alice.smith@example.co.uk|email
phone|+1 (415) 555-2671|phone
ipv4|10.0.0.42|ipv4_private
card|4111 1111 1111 1111|credit_card
ssn|123-45-6789|us_ssn
iban|DE89370400440532013000|iban
assignment|password = hunter2|assignment
quoted|secret: "my secret value"|assignment
EOF

cat > "$tmp/keyblock" <<'EOF'
-----BEGI@@N RSA PRIVATE KEY-----
MIIEpAIBAAKCAQEA123456789012345678901234567890
-----END RSA PRIVATE KEY-----
EOF
sed -i 's/@@//g' "$tmp/keyblock"
expect 'layer 1 private key block' pii-secrets.py "$tmp/keyblock" 10 || true
if grep -Fq 'private_key_block' "$tmp/err" && grep -Fq 'REDACTED' "$tmp/out"; then
  ok
else
  fail 'layer 1 private key block: not redacted'
fi
no_leak 'layer 1 private key block' 'MIIEpAIBAAKCAQEA123456789012345678901234567890'
no_leak 'layer 1 private key block' "$(printf '%s' 'BEGI@@N RSA PRIVATE KEY' | sed 's/@@//g')"

cat > "$tmp/clean" <<'EOF'
The quick brown fox jumps over the lazy dog.
git sha: 9f86d081884c7d659a2feaa0c55ad015a3bf4f1b
uuid: 550e8400-e29b-41d4-a716-446655440000
no dot: john@example
order: 123456789012
bad luhn: 4111111111111112
bad iban: DE89370400440532013001
bad ssn: 000-12-3456
password = REDACTED
EOF
expect 'layer 1 clean and decoys' pii-secrets.py "$tmp/clean" 0
if cmp -s "$tmp/clean" "$tmp/out" && [ ! -s "$tmp/err" ]; then
  ok
else
  fail 'layer 1 clean and decoys: changed or wrote findings'
fi

# Byte-for-byte preservation on unicode, empty input, CRLF and 5 MB.
printf 'café 日本語 köp 你好\r\nplain line\r\n' > "$tmp/unicode"
expect 'layer 1 unicode and CRLF' pii-secrets.py "$tmp/unicode" 0
assert 'layer 1 unicode changed bytes' cmp -s "$tmp/unicode" "$tmp/out"

: > "$tmp/empty"
expect 'layer 1 empty input' pii-secrets.py "$tmp/empty" 0
assert 'layer 1 empty input wrote bytes' test ! -s "$tmp/out"

python3 -c 'import sys; sys.stdout.write(("café 日本語\r\nplain 123456789012\r\n") * 145000)' > "$tmp/big"
expect 'layer 1 5 MB clean' pii-secrets.py "$tmp/big" 0
assert 'layer 1 5 MB clean changed bytes' cmp -s "$tmp/big" "$tmp/out"

cat "$tmp/big" > "$tmp/bigkey"
printf 'AKIAIOSFODNN7EXAMPLE\r\n' >> "$tmp/bigkey"
expect 'layer 1 5 MB with a key' pii-secrets.py "$tmp/bigkey" 10
no_leak 'layer 1 5 MB with a key' 'AKIAIOSFODNN7EXAMPLE'
cp "$tmp/out" "$tmp/first"
expect 'layer 1 5 MB second pass' pii-secrets.py "$tmp/first" 0
assert 'layer 1 5 MB second pass changed text' cmp -s "$tmp/first" "$tmp/out"

# Layer 2 absent.
printf 'Ada Lovelace visited London.\n' > "$tmp/names"
expect 'layer 2 absent' pii-names.py "$tmp/names" 3
if [ "$(cat "$tmp/err")" = 'presidio not installed' ] && cmp -s "$tmp/names" "$tmp/out"; then
  ok
else
  fail 'layer 2 absent: wrong stderr or stdout'
fi

# Fake Presidio modules prove the installed-engine path without installing anything.
mkdir -p "$tmp/fake/presidio_analyzer" "$tmp/fake/presidio_anonymizer"
cat > "$tmp/fake/spacy.py" <<'EOF'
class _Util:
    @staticmethod
    def is_package(name):
        return name == 'en_core_web_sm'
util = _Util()
EOF
cat > "$tmp/fake/presidio_analyzer/__init__.py" <<'EOF'
class RecognizerResult:
    def __init__(self, entity_type, start, end):
        self.entity_type, self.start, self.end = entity_type, start, end

class AnalyzerEngine:
    def __init__(self, nlp_engine=None, supported_languages=None):
        pass
    def analyze(self, text, language='en'):
        out = []
        for name in ('Ada Lovelace', 'London'):
            start = text.find(name)
            if start >= 0:
                kind = 'PERSON' if 'Ada' in name else 'LOCATION'
                out.append(RecognizerResult(kind, start, start + len(name)))
        return out
EOF
cat > "$tmp/fake/presidio_analyzer/nlp_engine.py" <<'EOF'
class NlpEngineProvider:
    def __init__(self, nlp_configuration=None):
        self.cfg = nlp_configuration
    def create_engine(self):
        return object()
EOF
cat > "$tmp/fake/presidio_anonymizer/__init__.py" <<'EOF'
class AnonymizerEngine:
    def anonymize(self, text, analyzer_results, operators=None):
        parts, pos = [], 0
        for r in sorted(analyzer_results, key=lambda x: x.start):
            if r.start < pos:
                continue
            parts.append(text[pos:r.start])
            new = 'REDACTED'
            if operators and operators.get('DEFAULT'):
                new = operators['DEFAULT'].new_value
            parts.append(new)
            pos = r.end
        parts.append(text[pos:])
        class Out:
            pass
        o = Out()
        o.text = ''.join(parts)
        return o
EOF
cat > "$tmp/fake/presidio_anonymizer/entities.py" <<'EOF'
class OperatorConfig:
    def __init__(self, operator, params):
        self.operator, self.params = operator, params
        self.new_value = params.get('new_value', 'REDACTED')
EOF

code=0
PYTHONPATH="$tmp/fake" python3 "$here/pii-names.py" < "$tmp/names" > "$tmp/out" 2> "$tmp/err" || code=$?
if [ "$code" -eq 10 ]; then ok; else fail "layer 2 fake presidio: exit $code want 10"; fi
if grep -Fq 'PERSON' "$tmp/err" && grep -Fq 'LOCATION' "$tmp/err" && grep -Fq 'REDACTED' "$tmp/out"; then
  ok
else
  fail 'layer 2 fake presidio: missing findings or placeholder'
fi
no_leak 'layer 2 fake presidio' 'Ada Lovelace'
no_leak 'layer 2 fake presidio' 'London'
cp "$tmp/out" "$tmp/first"
code=0
PYTHONPATH="$tmp/fake" python3 "$here/pii-names.py" < "$tmp/first" > "$tmp/out" 2> "$tmp/err" || code=$?
if [ "$code" -eq 0 ] && cmp -s "$tmp/first" "$tmp/out"; then
  ok
else
  fail 'layer 2 fake presidio: second pass changed text'
fi

# Optional detect-secrets integration with a fake engine.
mkdir -p "$tmp/fake-ds/detect_secrets/core"
: > "$tmp/fake-ds/detect_secrets/__init__.py"
: > "$tmp/fake-ds/detect_secrets/core/__init__.py"
cat > "$tmp/fake-ds/detect_secrets/core/scan.py" <<'EOF'
class Plugin:
    __name__ = 'fake_plugin'

class Finding:
    secret_value = 'FAKE_SECRET_98765'
    plugin = Plugin()

def scan_line(line):
    if Finding.secret_value in line:
        return [Finding()]
    return []
EOF
printf 'Login with FAKE_SECRET_98765 now\n' > "$tmp/ds"
code=0
PYTHONPATH="$tmp/fake-ds" python3 "$here/pii-secrets.py" < "$tmp/ds" > "$tmp/out" 2> "$tmp/err" || code=$?
if [ "$code" -eq 10 ] && grep -Fq 'detect_secrets:fake_plugin' "$tmp/err"; then
  ok
else
  fail "optional detect-secrets: exit $code or missing detector"
fi
no_leak 'optional detect-secrets' 'FAKE_SECRET_98765'

# pii-check.sh: clean, secret, bad arguments and the optional layer 2.
code=0
sh "$here/pii-check.sh" "$tmp/clean" > "$tmp/out" 2> "$tmp/err" || code=$?
if [ "$code" -eq 0 ] && grep -Fq 'warning: presidio not installed' "$tmp/err"; then
  ok
else
  fail "pii-check clean: exit $code or missing warning"
fi
code=0
sh "$here/pii-check.sh" "$tmp/keyblock" > "$tmp/out" 2> "$tmp/err" || code=$?
if [ "$code" -eq 10 ] && grep -Fq 'private_key_block' "$tmp/err"; then
  ok
else
  fail "pii-check secret: exit $code"
fi
for case_name in absent missing extra; do
  code=0
  case $case_name in
    absent) sh "$here/pii-check.sh" > /dev/null 2> "$tmp/err" || code=$? ;;
    missing) sh "$here/pii-check.sh" "$tmp/nope" > /dev/null 2> "$tmp/err" || code=$? ;;
    extra) sh "$here/pii-check.sh" "$tmp/clean" extra > /dev/null 2> "$tmp/err" || code=$? ;;
  esac
  if [ "$code" -eq 2 ]; then ok; else fail "pii-check usage $case_name: exit $code want 2"; fi
done
code=0
PYTHONPATH="$tmp/fake" sh "$here/pii-check.sh" "$tmp/names" > /dev/null 2> "$tmp/err" || code=$?
if [ "$code" -eq 10 ] && grep -Fq 'PERSON' "$tmp/err"; then
  ok
else
  fail "pii-check with fake presidio: exit $code"
fi

# Usage errors and help on both layers.
for script in pii-secrets.py pii-names.py; do
  code=0
  python3 "$here/$script" --help > /dev/null 2> "$tmp/err" || code=$?
  if [ "$code" -eq 0 ]; then ok; else fail "$script --help: exit $code"; fi
  code=0
  python3 "$here/$script" unexpected > /dev/null 2> "$tmp/err" || code=$?
  if [ "$code" -eq 2 ]; then ok; else fail "$script unexpected arg: exit $code"; fi
done

# 15-format adversarial matrix for every secret type plus hard leaks and decoys.
code=0
python3 "$here/attack-pii.py" || code=$?
if [ "$code" -eq 0 ]; then
  ok
else
  fail 'adversarial format matrix'
fi

printf 'pass=%d fail=%d\n' "$passes" "$fails"
[ "$fails" -eq 0 ]
