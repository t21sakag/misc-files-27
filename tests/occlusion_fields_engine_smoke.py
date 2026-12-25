"""Record what the engine reports as mask fields for ordinary and occlusion note types."""
from engine_smoke import Engine
from pathlib import Path
import json
import sys
import tempfile

cases = []
with tempfile.TemporaryDirectory() as directory:
    engine = Engine(Path(directory) / 'collection')
    def case(name, type_id, expected):
        schema = engine.call('NotetypesService.GetNotetype', {'ntid': type_id})
        try:
            fields = engine.call('ImageOcclusionService.GetImageOcclusionFields', {'notetypeId': type_id}).get('fields')
        except Exception:
            fields = None
        cases.append({'name': name, 'noteType': schema, 'engineFields': fields, 'expected': expected})
        return fields
    basic = engine.call('NotetypesService.GetNotetypeNames')['entries'][0]['id']
    assert case('Basic', basic, None) is None
    schema = engine.call('NotetypesService.GetNotetype', {'ntid': basic})
    schema['id'] = '0'; schema['name'] = 'Vocabulary'
    for name in ('Example', 'Reading', 'Audio'):
        field = json.loads(json.dumps(schema['fields'][0])); field['name'] = name
        for key in ('ord', 'id'): field.pop(key, None)
        field['config'].pop('id', None)
        schema['fields'].append(field)
    vocabulary = engine.call('NotetypesService.AddNotetype', schema)['id']
    # The engine falls back to the first fields of any type with four or more,
    # so its answer alone does not identify an occlusion type.
    assert case('Vocabulary', vocabulary, None) is not None, 'The engine no longer falls back; simplify OcclusionFields'
    engine.call('ImageOcclusionService.AddImageOcclusionNotetype')
    occlusion = next(entry['id'] for entry in engine.call('NotetypesService.GetNotetypeNames')['entries']
                     if 'ORIGINAL_STOCK_KIND_IMAGE_OCCLUSION' == engine.call('NotetypesService.GetNotetype', {'ntid': entry['id']})['config'].get('originalStockKind'))
    assert case('Occlusion', occlusion, [0, 1]) is not None
    engine.close()
Path(sys.argv[2]).write_text(json.dumps(cases))
print('PASS: engine mask field answers for basic, five-field and occlusion note types')
