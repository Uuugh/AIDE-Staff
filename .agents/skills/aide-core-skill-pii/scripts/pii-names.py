#!/usr/bin/env python3
"""Layer 2: redact names, locations and other entities using Presidio.

Needs presidio_analyzer, presidio_anonymizer and spaCy en_core_web_sm.
Exit: 0 clean, 10 when text was redacted, 2 usage error, 3 engine not installed.
Each stderr line names an entity type and character offsets, never the matched text.
"""
import sys

PLACEHOLDER = 'REDACTED'


def load_engines():
    """Return (analyzer, anonymizer), or None when local engine is absent."""
    try:
        from presidio_analyzer import AnalyzerEngine
        from presidio_anonymizer import AnonymizerEngine
        import spacy
    except Exception:
        return None
    if hasattr(spacy, 'util') and hasattr(spacy.util, 'is_package'):
        if not spacy.util.is_package('en_core_web_sm'):
            return None
    try:
        from presidio_analyzer.nlp_engine import NlpEngineProvider
        provider = NlpEngineProvider(nlp_configuration={
            'nlp_engine_name': 'spacy',
            'models': [{'lang_code': 'en', 'model_name': 'en_core_web_sm'}],
        })
        analyzer = AnalyzerEngine(nlp_engine=provider.create_engine(),
                                  supported_languages=['en'])
    except ImportError:
        analyzer = AnalyzerEngine()
    except Exception:
        return None
    return analyzer, AnonymizerEngine()


def spans_of(results):
    """Extract (entity_type, start, end) tuples from Presidio results."""
    out = []
    for r in results:
        if isinstance(r, dict):
            kind, start, end = r.get('entity_type'), r.get('start'), r.get('end')
        else:
            kind = getattr(r, 'entity_type', None)
            start = getattr(r, 'start', None)
            end = getattr(r, 'end', None)
        if isinstance(kind, str) and isinstance(start, int) and isinstance(end, int):
            if 0 <= start < end:
                out.append((kind, start, end))
    return sorted(set(out), key=lambda x: (x[1], -(x[2] - x[1])))


def replace_spans(text, spans):
    """Replace chosen non-overlapping spans with the placeholder."""
    out, pos, last = [], 0, 0
    for _, start, end in spans:
        if start < last:
            continue
        out.append(text[pos:start])
        out.append(PLACEHOLDER)
        pos, last = end, end
    out.append(text[pos:])
    return ''.join(out)


def anonymize(text, results, anonymizer):
    """Call presidio_anonymizer and make sure the placeholder wins."""
    try:
        from presidio_anonymizer.entities import OperatorConfig
        config = OperatorConfig('replace', {'new_value': PLACEHOLDER})
        out = anonymizer.anonymize(text=text, analyzer_results=results,
                                   operators={'DEFAULT': config}).text
        if not results or PLACEHOLDER in out:
            return out
    except Exception:
        pass
    try:
        out = anonymizer.anonymize(text=text, analyzer_results=results).text
        if not results or PLACEHOLDER in out:
            return out
    except Exception:
        pass
    return replace_spans(text, spans_of(results))


def run(text):
    engines = load_engines()
    if engines is None:
        return None, []
    analyzer, anonymizer = engines
    results = analyzer.analyze(text=text, language='en')
    spans = spans_of(results)
    return anonymize(text, results, anonymizer), spans


def main(a):
    if a in ([], ['--help']):
        sys.stdout.write('Usage: pii-names.py < stdin > stdout\nRedacts Presidio entities. Exit 0 clean, 10 found, 2 usage, 3 absent.\n')
        return 0
    sys.stderr.write('pii-names.py: usage error\n')
    return 2


if __name__ == '__main__':
    if len(sys.argv) > 1:
        sys.exit(main(sys.argv[1:]))
    try:
        raw = sys.stdin.buffer.read().decode('utf-8', 'surrogateescape')
        clean, spans = run(raw)
        if clean is None:
            sys.stderr.write('presidio not installed\n')
            sys.stdout.buffer.write(raw.encode('utf-8', 'surrogateescape'))
            sys.exit(3)
        for kind, start, end in spans:
            sys.stderr.write('%s %d:%d\n' % (kind, start, end))
        sys.stdout.buffer.write(clean.encode('utf-8', 'surrogateescape'))
        sys.exit(10 if spans else 0)
    except Exception:
        sys.stderr.write('presidio not installed\n')
        sys.exit(3)
