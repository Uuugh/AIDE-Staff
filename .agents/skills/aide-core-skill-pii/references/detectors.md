# Detectors and exit codes

Layer 1 uses Python standard library regexes. Layer 2 uses Presidio, spaCy and the `en_core_web_sm` model. Both layers read stdin and write redacted text to stdout.

## Layer 1 detectors

| Detector | Matches |
|---|---|
| `private_key_block` | PEM private key blocks with matching begin and end labels. |
| `aws_access_key` | `AKIA` and `ASIA` access key ids. |
| `github_token` | `ghp_`, `gho_`, `ghu_`, `ghs_` and `ghr_` tokens. |
| `github_pat` | Fine-grained `github_pat_` tokens. |
| `slack_token` | `xoxb`, `xoxp`, `xoxa`, `xoxr` and `xoxs` tokens. |
| `stripe_key` | `sk_live`, `sk_test`, `rk_live` and `rk_test` keys. |
| `google_api_key` | `AIza` API keys. |
| `anthropic_key` | `sk-ant-` keys. |
| `openai_key` | `sk-` keys, except `sk-ant-` keys. |
| `cloudflare_token` | `cfat_` tokens. |
| `jwt` | Three-part base64url tokens with `eyJ` header and payload. |
| `email` | Addresses with an at sign and a dotted domain. |
| `phone` | Separated North American numbers and compact E.164 numbers. |
| `ipv4_private` | `10/8`, `127/8`, `169.254/16`, `172.16/12` and `192.168/16`. |
| `credit_card` | 13 to 19 digit numbers with separators, a common prefix and a Luhn check. |
| `us_ssn` | Hyphenated Social Security numbers with valid area, group and serial. |
| `iban` | Compact or spaced strings with country lengths and ISO 7064 mod 97 checks. |
| `assignment` | Quoted or bare values after `password`, `secret`, `api_key` or `token`. |
| `detect_secrets:*` | Findings from detect-secrets when that optional package imports. |

## Layer 2 detectors

Layer 2 calls Presidio with English text and replaces every result with `REDACTED`. It reports Presidio entity types such as `PERSON`, `LOCATION`, `EMAIL_ADDRESS` and `PHONE_NUMBER`.

## Exit codes

| Exit | Meaning |
|---|---|
| 0 | No finding. Clean bytes are unchanged. |
| 10 | At least one finding was redacted. |
| 2 | Usage error, such as unexpected arguments. |
| 3 | The layer 2 engine is not installed. |
| 1 | An unexpected scan error occurred. |

`pii-check.sh FILE` runs layer 1 and then layer 2 on `FILE`. It returns 0 only when both layers are clean. A missing layer 2 engine gives a warning on stderr and still returns 0. Any finding returns 10. An absent or unreadable `FILE` returns 2.

## Decoys

The filters do not flag a 40 character git hash, a `UUID`, `john@example` without a dot, or a 12 digit order number. A 13 to 19 digit number must pass the Luhn check. An `IBAN` must pass the mod 97 check and its country length.

## Rules

- Print detector names and character offsets on stderr, never matched text. Reason: stderr must stay safe to log.
- Preserve input bytes for clean text, including `CRLF` and invalid UTF-8 bytes. Reason: callers compare exact bytes.
- Reject weak assignment values such as `REDACTED` and placeholders. Reason: a second pass must change nothing.
- Keep both layers optional and offline. Reason: the scripts must run without new packages or network access.
