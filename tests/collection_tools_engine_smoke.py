"""Production Swift collection tools -> actual C ABI, with undo and unrelated data checks."""
from pathlib import Path
import json,subprocess,sys,tempfile
from engine_smoke import Engine

with tempfile.TemporaryDirectory() as temporary:
    root=Path(temporary)/'tools';engine=Engine(root)
    # Stock names follow the engine language, so identify the types by structure.
    names={}
    for item in engine.call('NotetypesService.GetNotetypeNames')['entries']:
        value=engine.call('NotetypesService.GetNotetype',{'ntid':item['id']});stock_kind=value['config'].get('originalStockKind')
        for label,kind in [('Basic','BASIC'),('Reversed','BASIC_AND_REVERSED'),('Cloze','CLOZE')]:
            if str(stock_kind).endswith('STOCK_KIND_'+kind):names[label]=item['id']
    child=subprocess.Popen([sys.argv[2]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
    def operate(op,ids=(),**options):
        child.stdin.write(json.dumps(dict(op=op,ids=list(ids),**options))+'\n');child.stdin.flush();calls=[]
        while True:
            line=child.stdout.readline();assert line,'Swift adapter exited'
            message=json.loads(line)
            if 'done' in message:return message['done'],message.get('result',message.get('error')),calls
            method=message['method'];calls.append(method)
            try:
                if method=='_backup':
                    folder=root/'backups';folder.mkdir(exist_ok=True)
                    response=engine.call('CollectionService.CreateBackup',{'backupFolder':str(folder),'force':True,'waitForCompletion':True})
                else:response=engine.call(method,message['args'])
                reply={'ok':response}
            except AssertionError:reply={'error':True}
            child.stdin.write(json.dumps(reply)+'\n');child.stdin.flush()
    def ok(*args,**kwargs):
        success,result,calls=operate(*args,**kwargs);assert success,(args,result,calls);return result,calls
    def add(kind,fields,deck='1'):
        note=engine.call('NotesService.NewNote',{'ntid':names[kind]});note['fields']=fields
        engine.call('NotesService.AddNote',{'note':note,'deckId':deck})
        nid=max(engine.call('SearchService.SearchNotes',{'search':''})['ids'],key=int)
        return nid,engine.call('NotesService.CardsOfNote',{'nid':nid})['cids']
    def card(cid):return engine.call('CardsService.GetCard',{'cid':cid})
    def tags(nid):return engine.call('NotesService.GetNote',{'nid':nid}).get('tags',[])
    def undo():engine.call('CollectionService.Undo')
    try:
        one,(first,)=add('Basic',['one <b>bold</b>','1']);two,(second,)=add('Basic',['two','2'])

        # Empty cards: one note loses one of two cards, another loses its only card.
        result,_=ok('empty');assert result['empty'] and result['lines']==[],result
        pair,(front,back)=add('Reversed',['pair','back'])
        value=engine.call('NotesService.GetNote',{'nid':pair});value['fields']=['pair',''];engine.call('NotesService.UpdateNotes',{'notes':[value]})
        lone,(only,)=add('Cloze',['{{c1::text}}',''])
        value=engine.call('NotesService.GetNote',{'nid':lone});value['fields']=['no deletion',''];engine.call('NotesService.UpdateNotes',{'notes':[value]})
        result,_=ok('empty')
        assert not result['empty'] and set(result['all'])=={back,only} and result['kept']==[back],result
        assert {line['nid'] for line in result['lines'] if line['nid']}=={pair,lone},result['lines']
        assert all('<' not in line['text'] and '[anki' not in line['text'] for line in result['lines']),result['lines']
        result,calls=ok('removeEmpty',preserve=True);assert result['count']==1 and calls.index('_backup')<calls.index('CardsService.RemoveCards')
        assert engine.call('NotesService.CardsOfNote',{'nid':pair})['cids']==[front] and engine.call('NotesService.CardsOfNote',{'nid':lone})['cids']==[only]
        undo();assert set(engine.call('NotesService.CardsOfNote',{'nid':pair})['cids'])=={front,back}
        result,_=ok('removeEmpty',preserve=False);assert result['count']==2
        assert lone not in engine.call('SearchService.SearchNotes',{'search':''})['ids'],'A note without any card is removed'
        undo();assert lone in engine.call('SearchService.SearchNotes',{'search':''})['ids']
        assert card(first)['noteId']==one and list((root/'backups').glob('*.colpkg'))

        # Grade now: exactly the selected cards, one undo step, all four ratings.
        before=[card(first),card(second)]
        for rating in range(4):
            ok('grade',[first],rating=rating);after=card(first)
            assert after.get('reps',0)==1 and after.get('ctype',0)!=0 and card(second)==before[1],(rating,after)
            undo();restored=card(first)
            assert {k:v for k,v in restored.items() if k!='mtimeSecs'}=={k:v for k,v in before[0].items() if k!='mtimeSecs'},(rating,restored)
        success,_,calls=operate('grade',[first],rating=4);assert not success and calls==[]

        # Mixed selections turn on; a uniform selection turns off.
        for op,queues in [('suspend',{-1}),('bury',{-2,-3})]:
            ok(op,[first]);assert card(first)['queue'] in queues
            ok(op,[first,second]);assert {card(first)['queue'],card(second)['queue']}<=queues,op
            ok(op,[first,second]);assert card(first).get('queue',0)==0 and card(second).get('queue',0)==0,op
        ok('mark',[one]);ok('mark',[one,two]);assert tags(one)==['marked'] and tags(two)==['marked']
        ok('mark',[one,two]);assert tags(one)==[] and tags(two)==[]

        # Unbury affects the selected deck and its children only.
        for name in ['Parent','Parent::Child','Other']:
            deck=engine.call('DecksService.NewDeck');deck['name']=name;engine.call('DecksService.AddDeck',deck)
        decks={item['name']:item['id'] for item in engine.call('DecksService.GetDeckNames')['entries']}
        child_note,(child_card,)=add('Basic',['child','c'],decks['Parent::Child']);other_note,(other_card,)=add('Basic',['other','o'],decks['Other'])
        engine.call('SchedulerService.BuryOrSuspendCards',{'cardIds':[child_card,other_card],'mode':'BURY_USER'})
        ok('unbury',[decks['Parent']]);assert card(child_card).get('queue',0)==0 and card(other_card)['queue']!=0
        engine.call('SchedulerService.RestoreBuriedAndSuspendedCards',{'cids':[other_card]})

        # Deck option targets: selected deck, home deck, filtered deck last.
        filtered=engine.call('DecksService.GetOrCreateFilteredDeck',{'did':'0'});filtered['name']='Filtered'
        filtered['config']['searchTerms']=[{'search':'deck:Other','limit':10,'order':'OLDEST_REVIEWED_FIRST'}]
        filtered_id=engine.call('DecksService.AddOrUpdateFilteredDeck',filtered)['id']
        assert card(other_card)['deckId']==filtered_id
        result,_=ok('targets',[other_card,filtered_id])
        assert [(t['id'],t['filtered']) for t in result['targets']]==[(decks['Other'],False),(filtered_id,True)],result
        result,_=ok('targets',[child_card,decks['Parent']])
        assert [t['name'] for t in result['targets']]==['Parent','Parent::Child'],result

        # Restore a stock note type without touching notes or another type.
        kind=engine.call('NotetypesService.GetNotetype',{'ntid':names['Basic']});stock=kind['templates'][0]['config']['qFormat']
        cloze=engine.call('NotetypesService.GetNotetype',{'ntid':names['Cloze']})
        kind['templates'][0]['config']['qFormat']='changed '+stock;engine.call('NotetypesService.UpdateNotetype',kind)
        fields=engine.call('NotesService.GetNote',{'nid':one})['fields']
        _,calls=ok('restore',[names['Basic']]);assert calls==['_backup','NotetypesService.RestoreNotetypeToStock']
        assert engine.call('NotetypesService.GetNotetype',{'ntid':names['Basic']})['templates'][0]['config']['qFormat']==stock
        assert engine.call('NotesService.GetNote',{'nid':one})['fields']==fields
        assert engine.call('NotetypesService.GetNotetype',{'ntid':names['Cloze']})==cloze
        ok('restore',[names['Basic']],kind='KIND_BASIC_TYPING')
        assert 'type:' in engine.call('NotetypesService.GetNotetype',{'ntid':names['Basic']})['templates'][0]['config']['qFormat']

        # Missing media tagging is limited to the reported notes.
        value=engine.call('NotesService.GetNote',{'nid':two});value['fields']=['<img src="absent.png">','2'];engine.call('NotesService.UpdateNotes',{'notes':[value]})
        check=engine.call('MediaService.CheckMedia');assert check['missingMediaNotes']==[two],check
        result,_=ok('missing',check['missingMediaNotes']);assert result['count']==1 and tags(two)==['missing-media'] and tags(one)==[]
        result,calls=ok('missing',[]);assert result['count']==0 and calls==[]
        # Repositioning: numbers follow the order of selection, and cards which were
        # not chosen keep their position unless shifting was asked for.
        a,(ca,)=add('Basic',['pos a','']);b,(cb,)=add('Basic',['pos b','']);c,(cc,)=add('Basic',['pos c',''])
        def due(cid):return card(cid).get('due',0)
        before=due(ca)
        request,_=ok('repositionRequest',[cc,cb])
        assert request['shift'] is False and request['random'] is False and request['skipped']==0,request
        assert request['first']<=due(ca)<=request['last'],request
        result,_=ok('reposition',[cc,cb],start=1,step=1,random=request['random'],shift=request['shift'])
        assert (due(cc),due(cb))==(1,2) and result['count']==2,(due(cc),due(cb),result)
        assert due(ca)==before,'an unselected card moved'
        undo()
        engine.call('SchedulerService.SetDueDate',{'cardIds':[cb],'days':'3'})
        request,_=ok('repositionRequest',[cc,cb]);assert request['skipped']==1,request
        request,_=ok('repositionRequest',[cb]);assert request['none'],request

        # Removing a card template: the affected cards, and notes left without any card.
        result,_=ok('templateUse',[names['Reversed']],ordinals=[1]);assert result=={'cards':1,'orphaned':0,'notes':1},result
        result,_=ok('templateUse',[names['Reversed']],ordinals=[0,1]);assert result=={'cards':2,'orphaned':1,'notes':1},result
        result,_=ok('templateUse',[names['Reversed']],ordinals=[]);assert result['cards']==0

        # A selection export holds the selection only.
        for kind in ['package','notes','cards']:
            path=Path(temporary)/('selection.'+kind);result,_=ok('export',[ca,cb],format=kind,path=str(path))
            assert result['count']==2 and path.stat().st_size>0,(kind,result)
        assert 'pos a' in (Path(temporary)/'selection.notes').read_text() and 'pos c' not in (Path(temporary)/'selection.notes').read_text()
        child.stdin.close();assert child.wait(timeout=10)==0
    finally:
        if child.poll() is None:child.kill();child.wait()
        engine.close()
print('PASS: production Swift + CABI empty cards/keep notes, grade now, toggles, deck-scoped unbury, option targets, stock restore, missing-media tags, repositioning, card template use, selection export, backups and undo')
