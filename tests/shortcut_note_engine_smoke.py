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
        # Updating keeps whatever was not named.
        engine.call('NotesService.UpdateNotes', {'notes': [dict(engine.call('NotesService.GetNote', {'nid': second['id']}), tags=['keep'])]})
        changed, _ = operate({'update': second['id'], 'fields': ['<b>new</b> front']})
        assert changed['done'] and changed['fields'] == ['<b>new</b> front', 'x'] and changed['tags'] == ['keep'], changed
        assert engine.call('NotesService.GetNote', {'nid': second['id']})['fields'] == ['<b>new</b> front', 'x']
        changed, _ = operate({'update': second['id'], 'tags': ['one', 'two']})
        stored = engine.call('NotesService.GetNote', {'nid': second['id']})
        assert stored['fields'] == ['<b>new</b> front', 'x'] and sorted(stored['tags']) == ['one', 'two'], stored
        for refused in [{'fields': ['']}, {'fields': ['1', '2', '3']}]:
            result, methods = operate(dict(refused, update=second['id']))
            assert not result['done'] and 'NotesService.UpdateNotes' not in methods, result
        assert not operate({'update': '12345', 'tags': ['x']})[0]['done']
        # The next card of another deck, without selecting that deck.
        engine.call('SchedulerService.EmptyFilteredDeck', {'did': filtered_id})
        engine.call('DecksService.SetCurrentDeck', {'did': '1'})
        def current(): return engine.call('DecksService.GetCurrentDeck')['id']
        nothing, _ = operate({'next': True}); assert nothing == {'done': True, 'card': None}, nothing
        card = operate({'next': True, 'deck': deck})[0]['card']
        assert current() == '1' and card['note'] in (first['id'], second['id']), card
        operate({'answer': card['id'], 'choice': 'easy', 'seconds': 7})
        answered = engine.call('CardsService.GetCard', {'cid': card['id']})
        assert answered['reps'] == 1 and answered['ctype'] == 2 and answered['deckId'] == deck, answered
        review = engine.call('StatsService.CardStats', {'cid': card['id']})['revlog'][0]
        assert round(review['takenSecs']) == 7 and review['buttonChosen'] == 4, review
        other = operate({'next': True, 'deck': deck})[0]['card']
        assert other['id'] != card['id']
        texts = {c['note']: (c['question'], c['answer']) for c in (card, other)}
        assert texts[second['id']] == ('new front', 'x') and texts[first['id']][0] == 'front only', texts
        operate({'answer': other['id'], 'choice': 'bury'})
        assert engine.call('CardsService.GetCard', {'cid': other['id']})['queue'] == -3
        assert operate({'next': True, 'deck': deck})[0]['card'] is None and current() == '1'
        operate({'answer': other['id'], 'choice': 'suspend'})
        assert engine.call('CardsService.GetCard', {'cid': other['id']})['queue'] == -1
        assert not operate({'next': True, 'deck': '12345'})[0]['done'] and current() == '1'
        assert not operate({'answer': '12345', 'choice': 'good'})[0]['done']
        media, _ = operate({'media': 'shortcut sound.mp3', 'content': 'abc'})
        assert media['done'] and media['name'].endswith('.mp3'), media
        again, _ = operate({'media': 'shortcut sound.mp3', 'content': 'other'})
        assert again['name'] != media['name'], again
        assert not operate({'media': 'empty.mp3', 'content': ''})[0]['done']
        # A new deck and a new note type can be used at once by the other actions.
        nested, _ = operate({'newDeck': 'Made::Inside'})
        assert engine.call('DecksService.GetDeck', {'did': nested['id']})['name'] == 'Made::Inside', nested
        for name in ['Made::Inside', 'Made', '  ']:
            result, methods = operate({'newDeck': name})
            assert not result['done'] and 'DecksService.AddDeck' not in methods, (name, result)
        plain, _ = operate({'newType': ' Words ', 'fields': ['Word', 'Meaning', 'Hint']})
        assert plain['done'] and plain['name'] == 'Words', plain
        stored = engine.call('NotetypesService.GetNotetype', {'ntid': plain['id']})
        assert [f['name'] for f in stored['fields']] == ['Word', 'Meaning', 'Hint'] and len(stored['templates']) == 1, stored
        assert [f.get('ord', {}).get('val', 0) if isinstance(f.get('ord'), dict) else f.get('ord', 0) for f in stored['fields']] == [0, 1, 2], stored['fields']
        ids = [f['config'].get('id') for f in stored['fields'] if f['config'].get('id')]
        assert len(ids) == len(set(ids)), ids
        note, _ = operate({'type': plain['id'], 'deck': nested['id'], 'fields': ['cat', 'animal']})
        card = operate({'next': True, 'deck': nested['id']})[0]['card']
        assert (card['note'], card['question'], card['answer']) == (note['id'], 'cat', 'animal'), card
        both, _ = operate({'newType': 'Two ways', 'fields': ['A', 'B'], 'fronts': ['{{A}}', '{{B}}'], 'backs': ['{{B}}', '{{A}}'], 'css': '.card { color: red }'})
        stored = engine.call('NotetypesService.GetNotetype', {'ntid': both['id']})
        assert [t['config']['qFormat'] for t in stored['templates']] == ['{{A}}', '{{B}}'] and stored['config']['css'] == '.card { color: red }', stored
        assert len({t['name'] for t in stored['templates']}) == 2, stored['templates']
        for refused in [{'newType': 'words', 'fields': ['A']}, {'newType': '', 'fields': ['A']}, {'newType': 'X', 'fields': []}, {'newType': 'X', 'fields': ['A', ' a ']},
                        {'newType': 'X', 'fields': ['A'], 'fronts': ['{{A}}'], 'backs': []}]:
            result, methods = operate(refused)
            assert not result['done'] and result['error'] and 'NotetypesService.AddNotetypeLegacy' not in methods, (refused, result, methods)
        # The engine itself refuses a front without any field.
        assert not operate({'newType': 'X', 'fields': ['A'], 'fronts': ['nothing'], 'backs': ['{{A}}']})[0]['done']
        print('PASS: shortcut notes are added, updated, refused before any write, undoable, and found newest first; cards are read, answered, buried and suspended without changing the selected deck; media is stored; decks and note types are created once and refused under a used name')
    finally:
        child.kill(); engine.close()
