#!/usr/bin/env python3
"""Adversarial format matrix for pii-secrets.py. Run from test-pii.sh.

Checks each fake secret in 15 formats plus decoys that must stay unredacted.
"""
import contextlib
import importlib.util
import io
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('pii_secrets', os.path.join(HERE, 'pii-secrets.py'))
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

CASES = [
    ('aws', 'AKIAIOSFODNN7EXAMPLE', 'aws_access_key'),
    ('github', 'ghp_' '123456789012345678901234567890123456', 'github_token'),
    ('github_pat', 'gith' 'ub_pat_11ABCDEFG0abcdefghijklmnopqrstuvwxyz_123456789012345678', 'github_pat'),
    ('slack', 'xoxb' '-123456789012-123456789012-abcdefghijklmnopqrstuvwx', 'slack_token'),
    ('stripe', 'sk_l' 'ive_1234567890abcdefghijklmnop', 'stripe_key'),
    ('google', 'AIza' 'SyD-1234567890abcdefghijklmnopqrstuvwxyz12', 'google_api_key'),
    ('anthropic', 'sk-a' 'nt-api03-abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'anthropic_key'),
    ('openai', 'sk-abcdefghijklmnopqrstuvwxyz0123456789', 'openai_key'),
    ('cloudflare', 'cfat' '_abcdefghijklmnopqrstuvwxyz0123456789', 'cloudflare_token'),
    ('jwt', 'eyJh' 'bGciOiJIUzI1NiJ9.eyJz' 'dWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U', 'jwt'),
    ('email', 'alice.smith@example.co.uk', 'email'),
    ('phone', '+1 (415) 555-2671', 'phone'),
    ('ipv4', '10.0.0.42', 'ipv4_private'),
    ('card', '4111 1111 1111 1111', 'credit_card'),
    ('ssn', '123-45-6789', 'us_ssn'),
    ('iban', 'DE89370400440532013000', 'iban'),
    ('assignment', 'password = hunter2', 'assignment'),
    ('keyblock', '-----BEGI' 'N RSA PRIVATE KEY-----\nMIIEpAIBAAKCAQEA123456789012345678901234567890\n-----END RSA PRIVATE KEY-----', 'private_key_block'),
]

GROUPED = {'card', 'phone', 'iban'}


def formats(name, secret):
    """15 format variants: (label, text, needle) for one fake secret."""
    yield 'bare', secret, secret
    yield 'word space', 'card ' + secret, secret
    yield 'glued word', 'prefix' + secret, secret
    yield 'key equals', 'api_key=' + secret, secret
    yield 'double quoted', '"' + secret + '"', secret
    yield 'single quoted', "'" + secret + "'", secret
    yield 'json', '{"field": "%s"}' % secret, secret
    yield 'url', 'https://example.org/v1/%s?x=1' % secret, secret
    upper = secret.upper()
    yield 'uppercase', upper, upper
    yield 'unicode neighbours', 'café ' + secret + ' 日本語', secret
    yield 'unicode glued', '日本' + secret + 'café', secret
    yield 'sentence', 'Please check %s before Friday.' % secret, secret
    yield 'crlf', 'line one\r\n%s\r\nline two' % secret, secret
    yield 'markdown', '`%s` and **%s**' % (secret, secret), secret
    if name in GROUPED:
        split = secret.replace(' ', '\n')
        yield 'split over lines', split, split
        hyph = secret.replace(' ', '-')
        yield 'hyphen groups', hyph, hyph
    elif name == 'assignment':
        yield 'split over lines', 'password =\n  hunter2', 'hunter2'
        yield 'hyphen groups', '--- %s ---' % secret, secret
    else:
        yield 'split over lines', 'first line\n%s\nlast line' % secret, secret
        yield 'with hyphens', '--- %s ---' % secret, secret


DECOYS = [
    '16-digit order id failing Luhn: 1234567890123456',
    '12-digit order id: 123456789012',
    'spaced digits failing Luhn: 4111 1111 1111 1112',
    'git sha: 9f86d081884c7d659a2feaa0c55ad015a3bf4f1b',
    'uuid: 550e8400-e29b-41d4-a716-446655440000',
    'no dot: john@example',
    'iban failing mod 97: DE89370400440532013001',
    'bad ssn: 000-12-3456',
    'password = REDACTED',
    'plain prose: The quick brown fox jumps over the lazy dog.',
]

CARD_DECOYS = [
    'phone not a card: +1 (415) 555-2671',
    'phone not a card: 415-555-2671',
    'phone not a card: (415) 555-2671',
    'phone not a card: 415 555 2671',
]

# Harder cases found while trying to break the filter, plus required card formats.
EXTRA = [
    ('spaced card glued to word', 'card 4111 1111 1111 1111', '4111 1111 1111 1111', 'credit_card'),
    ('hyphenated card', 'card 4111-1111-1111-1111', '4111-1111-1111-1111', 'credit_card'),
    ('plain card after numeric label', 'card plain 16 4111111111111111', '4111111111111111', 'credit_card'),
    ('13 digit card', 'card 13 4111111111119', '4111111111119', 'credit_card'),
    ('19 digit card', 'card 19 4111111111111111110', '4111111111111111110', 'credit_card'),
    ('amex card', '378282246310005', '378282246310005', 'credit_card'),
    ('amex spaced', '3782 822463 10005', '3782 822463 10005', 'credit_card'),
    ('dotted card', '4111.1111.1111.1111', '4111.1111.1111.1111', 'credit_card'),
    ('mixed separator card', '4111-1111 1111-1111', '4111-1111 1111-1111', 'credit_card'),
    ('card with unicode neighbours', '日本4111 1111 1111 1111café', '4111 1111 1111 1111', 'credit_card'),
    ('card split over CRLF', '4111 1111\r\n1111 1111', '4111 1111\r\n1111 1111', 'credit_card'),
    ('card in a sentence', 'Pay card 4111 1111 1111 1111 today.', '4111 1111 1111 1111', 'credit_card'),
    ('escaped JSON assignment', '"{\\"token\\": \\"supersecret99\\"}"', 'supersecret99', 'assignment'),
    ('multiline assignment', 'token =\n  supersecret99', 'supersecret99', 'assignment'),
    ('JSON password', '"password": "hunter2"', 'hunter2', 'assignment'),
    ('uppercase assignment', 'PASSWORD = HUNTER2', 'HUNTER2', 'assignment'),
    ('compact phone', '+14155552671', '+14155552671', 'phone'),
    ('dotted phone', '415.555.2671', '415.555.2671', 'phone'),
    ('spaced phone', '415 555 2671', '415 555 2671', 'phone'),
    ('parenthesized phone', '(+1) 415-555-2671', '(+1) 415-555-2671', 'phone'),
    ('phone unicode neighbours', '日本415-555-2671café', '415-555-2671', 'phone'),
    ('private ip in URL', 'http://10.0.0.42:8080/api', '10.0.0.42', 'ipv4_private'),
    ('private ip glued', 'prefix=10.0.0.42', '10.0.0.42', 'ipv4_private'),
    ('email plus addressing', 'alice+tag@EXAMPLE.COM', 'alice+tag@EXAMPLE.COM', 'email'),
    ('email in URL', 'mailto:alice.smith@example.co.uk', 'alice.smith@example.co.uk', 'email'),
    ('email unicode neighbours', '日本alice.smith@example.co.ukcafé', 'alice.smith@example.co.uk', 'email'),
    ('lowercase iban', 'de89370400440532013000', 'de89370400440532013000', 'iban'),
    ('iban split over CRLF', 'DE89 3704\r\n0044 0532 0130 00', 'DE89 3704\r\n0044 0532 0130 00', 'iban'),
    ('hyphenated iban', 'DE89-3704-0044-0532-0130-00', 'DE89-3704-0044-0532-0130-00', 'iban'),
    ('iban unicode neighbours', '日本DE89370400440532013000café', 'DE89370400440532013000', 'iban'),
    ('ssn Unicode neighbours', '日本123-45-6789café', '123-45-6789', 'us_ssn'),
    ('ssn split over CRLF', '123-45\r\n6789', '123-45\r\n6789', 'us_ssn'),
    ('key block CRLF', '-----BEGI' 'N RSA PRIVATE KEY-----\r\nMIIE\r\n-----END RSA PRIVATE KEY-----', 'MIIE', 'private_key_block'),
    ('key block Unicode neighbours', '日本-----BEGI' 'N RSA PRIVATE KEY-----\nMIIE\n-----END RSA PRIVATE KEY-----café', 'MIIE', 'private_key_block'),
    ('escaped JSON token', '"{\\"token\\": \\"ghp_' '123456789012345678901234567890123456\\"}"', 'ghp_' '123456789012345678901234567890123456', 'github_token'),
    ('AWS key in URL', 'https://example.org/?key=AKIAIOSFODNN7EXAMPLE&x=1', 'AKIAIOSFODNN7EXAMPLE', 'aws_access_key'),
]


def scan(text):
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        clean, hit = mod.redact(text)
    return clean, hit, err.getvalue()


def main():
    failed, checked = [], 0
    for name, secret, detector in CASES:
        for label, text, needle in formats(name, secret):
            checked += 1
            clean, hit, err = scan(text)
            if not hit or 'REDACTED' not in clean or detector not in err:
                failed.append('%s / %s: detector %s missing (stderr=%r, stdout=%r)'
                              % (name, label, detector, err[:120], clean[:120]))
                continue
            # The needle may appear twice in the markdown variant, so check it is gone.
            if needle in clean or needle in err:
                failed.append('%s / %s: leaked %r (stdout=%r, stderr=%r)'
                              % (name, label, needle[:40], clean[:120], err[:120]))
    for label, text, needle, detector in EXTRA:
        checked += 1
        clean, hit, err = scan(text)
        if not hit or 'REDACTED' not in clean or needle in clean or needle in err or detector not in err:
            failed.append('extra %s: detector %s missing or leaked (stdout=%r, stderr=%r)'
                          % (label, detector, clean[:120], err[:120]))
    for text in DECOYS:
        checked += 1
        clean, hit, err = scan(text + '\n')
        if hit or clean != text + '\n':
            failed.append('decoy triggered: %r -> %r (stderr=%r)' % (text, clean, err[:120]))
    for text in CARD_DECOYS:
        checked += 1
        clean, hit, err = scan(text + '\n')
        if 'credit_card' in err:
            failed.append('phone flagged as card: %r (stderr=%r)' % (text, err[:120]))
    print('attack cases=%d fail=%d' % (checked, len(failed)))
    for line in failed:
        print('  ' + line)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
