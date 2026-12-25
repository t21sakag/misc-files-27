"""Production shortcut calls -> actual native engine: add, refuse, search, newest first."""
from engine_smoke import Engine, lib, unpack
from pathlib import Path
import json, subprocess, sys, tempfile, time

with tempfile.TemporaryDirectory() as directory:
    engine = Engine(Path(directory) / 'collection')
    child = subprocess.Popen([sys.argv[2]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def operate(payload):
        child.stdin.write(json.dumps(payload) + '\n'); child.stdin.flush()
        methods = []
        while True:
            line = child.stdout.readline()
            assert line, 'Swift shortcut adapter exited'
            value = json.loads(line)
            if 'done' in value: return value, methods
            methods.append(value['method'])
            result = unpack(lib.ap_call(engine.handle, value['method'].encode(), json.dumps(value['args']).encode()))
            child.stdin.write(json.dumps({'ok': result['ok']} if 'ok' in result else {'error': result['error'], 'kind': result.get('errorKind')}) + '\n')
            child.stdin.flush()
    def count(): return len(engine.call('SearchService.SearchNotes', {'search': ''}).get('ids', []))
    try:
        # Stock names follow the language, so choose by shape.
        kinds = [engine.call('NotetypesService.GetNotetype', {'ntid': entry['id']}) for entry in engine.call('NotetypesService.GetNotetypeNames')['entries']]
        basic = next(kind['id'] for kind in kinds if len(kind['fields']) == 2 and len(kind['templates']) == 1 and kind['config'].get('kind') != 'KIND_CLOZE')
        added, _ = operate({'fields': ['一', '<b>two</b>'], 'tags': ['a', 'b::c']})
        assert added['done'], added
        stored = engine.call('NotesService.GetNote', {'nid': added['id']})
        assert stored['fields'] == ['一', '<b>two</b>'] and sorted(stored['tags']) == ['a', 'b::c'], stored
        engine.call('CollectionService.Undo'); assert count() == 0
        # Missing trailing fields stay empty; a chosen type and deck are used.
        deck = engine.call('DecksService.AddDeck', dict(engine.call('DecksService.NewDeck'), name='Shortcut deck'))['id']
        time.sleep(0.01)
        first, _ = operate({'type': basic, 'deck': deck, 'fields': ['front only']})
        cards = engine.call('NotesService.CardsOfNote', {'nid': first['id']})['cids']
        assert engine.call('CardsService.GetCard', {'cid': cards[0]})['deckId'] == deck
        assert engine.call('NotesService.GetNote', {'nid': first['id']})['fields'] == ['front only', '']
        for refused in [{'fields': []}, {'fields': ['  ']}, {'type': basic, 'fields': ['1', '2', '3']}, {'type': '12345', 'fields': ['x']}, {'deck': '12345', 'fields': ['x']}]:
            before = count(); result, methods = operate(refused)
            assert not result['done'] and result['error'] and count() == before and 'NotesService.AddNote' not in methods, (refused, result, methods)
        filtered = engine.call('DecksService.GetOrCreateFilteredDeck', {'did': '0'}); filtered['name'] = 'Filtered'
        filtered['config']['searchTerms'] = [{'search': 'deck:"Shortcut deck"', 'limit': 5}]
        filtered_id = engine.call('DecksService.AddOrUpdateFilteredDeck', filtered)['id']
        result, methods = operate({'deck': filtered_id, 'fields': ['x']})
        assert not result['done'] and 'NotesService.AddNote' not in methods, result
        time.sleep(0.01)
        second, _ = operate({'type': basic, 'deck': deck, 'fields': ['later', 'x']})
        found, _ = operate({'search': 'deck:"Shortcut deck"', 'limit': 20})
        assert [note['id'] for note in found['notes']][0] == second['id'], found
        limited, _ = operate({'search': '', 'limit': 1})
        assert [note['fields'][0] for note in limited['notes']] == ['later'], limited
        nothing, _ = operate({'search': 'tag:missing', 'limit': 20}); assert nothing == {'done': True, 'notes': []}, nothing
        broken, _ = operate({'search': '(', 'limit': 20}); assert not broken['done'], broken
        print('PASS: shortcut notes are added, refused before any write, undoable, and found newest first')
    finally:
        child.kill(); engine.close()
