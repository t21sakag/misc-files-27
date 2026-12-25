"""Keeping a field's value is saved with the type and never forces a one-way sync."""
from engine_smoke import Engine
from pathlib import Path
import sqlite3
import tempfile

with tempfile.TemporaryDirectory() as directory:
    root = Path(directory) / 'collection'
    engine = Engine(root)
    basic = engine.call('NotetypesService.GetNotetypeNames')['entries'][0]['id']
    engine.close()
    def schema_time():
        with sqlite3.connect(root / 'collection.anki2') as db: value = db.execute('select scm from col').fetchone()[0]
        db.close()
        return value
    before = schema_time()
    engine = Engine(root)
    for value in (True, False):
        schema = engine.call('NotetypesService.GetNotetype', {'ntid': basic})
        schema['fields'][1]['config']['sticky'] = value
        engine.call('NotetypesService.UpdateNotetype', schema)
        saved = engine.call('NotetypesService.GetNotetype', {'ntid': basic})['fields']
        assert saved[1]['config'].get('sticky', False) is value and not saved[0]['config'].get('sticky')
    engine.close()
    assert schema_time() == before, 'Pinning a field must not change the schema'
print('PASS: pinning and releasing a field is stored without a schema change')
