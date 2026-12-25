"""The engine's per-type deck ignores "add to the current deck", so the app must check it."""
from engine_smoke import Engine
from pathlib import Path
import re
import tempfile

with tempfile.TemporaryDirectory() as directory:
    engine = Engine(Path(directory) / 'collection')
    basic = engine.call('NotetypesService.GetNotetypeNames')['entries'][0]['id']
    deck = engine.call('DecksService.NewDeck'); deck['name'] = 'Other'
    other = engine.call('DecksService.AddDeck', deck)['id']
    note = engine.call('NotesService.NewNote', {'ntid': basic}); note['fields'] = ['front', 'back']
    engine.call('NotesService.AddNote', {'note': note, 'deckId': other})
    preferences = engine.call('ConfigService.GetPreferences')
    assert preferences['editing'].get('addingDefaultsToCurrentDeck') is True, 'On is the engine default'
    assert engine.call('NotesService.DefaultDeckForNotetype', {'ntid': basic})['did'] == other
    preferences['editing']['addingDefaultsToCurrentDeck'] = False
    engine.call('ConfigService.SetPreferences', preferences)
    # JSON omits false, so a missing value must be read as off.
    assert not engine.call('ConfigService.GetPreferences')['editing'].get('addingDefaultsToCurrentDeck')
    assert engine.call('NotesService.DefaultDeckForNotetype', {'ntid': basic})['did'] == other
    engine.close()
source = (Path(__file__).resolve().parents[1] / 'ios/AnkiPad/CollectionEngine.swift').read_text()
body = re.search(r'func defaultDeck\(forType id: String\).*?\n    }\n', source, re.S).group()
assert 'addingDefaultsToCurrentDeck' in body, 'defaultDeck(forType:) moves the note although it goes to the current deck'
print('PASS: a note type only chooses its deck when notes are not added to the current deck')
