"""Read real offline sync state; no network access or user data."""
from engine_smoke import Engine
from pathlib import Path
import sqlite3
import tempfile

with tempfile.TemporaryDirectory() as directory:
    engine = Engine(Path(directory) / 'collection')
    state = engine.call('_droid/local_sync_status')
    assert state['neverSynced'] and not state['hasChanges'] and state['modification'].isdigit(), state
    note = engine.call('NotesService.NewNote', {'ntid': engine.call('NotetypesService.GetNotetypeNames')['entries'][0]['id']})
    note['fields'] = ['Unsynced note', 'Offline sync indicator']
    engine.call('NotesService.AddNote', {'note': note, 'deckId': '1'})
    state = engine.call('_droid/local_sync_status')
    assert state['neverSynced'] and state['hasChanges'], state
    engine.close()
    engine = Engine(Path(directory) / 'collection')
    assert engine.call('_droid/local_sync_status') == state
    engine.close()

    # A schema change after the last sync forces a one-way sync; ordinary edits do not.
    def status_after(modified, schema, synced):
        with sqlite3.connect(Path(directory) / 'collection' / 'collection.anki2') as db:
            db.execute('update col set mod=?, scm=?, ls=?', (modified, schema, synced))
        db.close()
        reopened = Engine(Path(directory) / 'collection')
        result = reopened.call('_droid/local_sync_status')
        reopened.close()
        return result

    for modified, schema, changed, schema_changed in [(1000, 1000, False, False), (3000, 1000, True, False), (3000, 3000, True, True)]:
        status = status_after(modified, schema, 2000)
        assert not status['neverSynced'] and status['hasChanges'] == changed, status
        assert status['schemaChanged'] == schema_changed, status
    print('PASS: empty first-sync state, unsynced card, offline state after reopen and schema changes')
