function result = verify_eva(topModel)
%VERIFY_EVA Verify saved models with MAB, SLDV, MC/DC, Property Proving, black-box scenarios, SIL and PIL in one fresh run.
%   verify_eva                 verifies eva_top and all referenced models.
%   result = verify_eva(name)  verifies another top model in models/.
% Save chart/model edits first. This function never saves production models.
% The PIL stage runs on the Raspberry Pi of the ROV only when EVA_PIL_HOST is set (see
% tools/verification/run_pil.m); otherwise it is reported as not_configured.
if nargin==0, topModel='eva_top'; end
topModel=char(topModel);
assert(isvarname(topModel),'EVA:ModelName','Pass a model name without its extension');
root=fileparts(mfilename('fullpath'));
stamp=char(datetime('now','TimeZone','Europe/Rome','Format','yyyyMMdd_HHmmss_SSS'));
directory=fullfile(root,'artifacts','verification',topModel,stamp);
assert(~isfolder(directory),'Run directory already exists'); mkdir(directory);
oldPath=path; oldFolder=pwd; cfg=Simulink.fileGenControl('getConfig');
oldCache=cfg.CacheFolder; oldCode=cfg.CodeGenFolder; oldStructure=cfg.CodeGenFolderStructure;
oldDiary=get(0,'Diary'); oldDiaryFile=get(0,'DiaryFile');
originalModels=find_system('Type','block_diagram');
cleanup=onCleanup(@()restoreEnvironment(oldPath,oldFolder,oldCache,oldCode, ...
    oldStructure,oldDiary,oldDiaryFile,originalModels));
addpath(fullfile(root,'models'),fullfile(root,'models','types'), ...
    fullfile(root,'tools','verification'),'-begin');
% Some Model Advisor checks launch SLDV with output paths relative to pwd.
% Keep those auxiliary outputs in this run as well as the explicit reports.
cd(directory);
Simulink.fileGenControl('set','CacheFolder',fullfile(directory,'cache'), ...
    'CodeGenFolder',fullfile(directory,'codegen'),'createDir',true);
diary(fullfile(directory,'verification.log'));
result=struct('status','running','topModel',topModel,'startedAt', ...
    char(datetime('now','TimeZone','Europe/Rome')), ...
    'matlab',version,'directory',directory,'coverageObjective','MCDC', ...
    'update',struct('status','skipped'),'mab',struct('status','skipped'), ...
    'sldv',struct('status','skipped'),'proving',struct('status','skipped'), ...
    'scenarios',struct('status','skipped'),'sil',struct('status','skipped'), ...
    'pil',struct('status','skipped'),'modelsUnchanged',true);
fprintf('EVA_VERIFY_START model=%s\nRESULTS %s\n',topModel,directory);
try
    if bdIsLoaded(topModel)
        assert(strcmp(get_param(topModel,'Dirty'),'off'),'EVA:UnsavedModel', ...
            'Save %s before running verify_eva.',topModel);
    end
    load_system(fullfile(root,'models',[topModel '.slx']));
    hierarchy=discover_hierarchy(topModel);
    % A saved model may already be open in the GUI. Reload its file so the
    % analysis and the recorded file hashes refer to the same revision.
    for k=numel(hierarchy.models):-1:1, close_system(hierarchy.models{k},0); end
    load_system(fullfile(root,'models',[topModel '.slx']));
    hierarchy=discover_hierarchy(topModel);
    result.hierarchy=hierarchy;
    fingerprints=repmat(struct('model','','file','','sha256',''),numel(hierarchy.models),1);
    for k=1:numel(fingerprints)
        fingerprints(k)=struct('model',hierarchy.nodes(k).name, ...
            'file',hierarchy.nodes(k).file,'sha256',fileHash(hierarchy.nodes(k).file));
    end
    % The enumerations of models/types are sources of the models too.
    fingerprints=[fingerprints; type_sources(root)];
    result.sources=fingerprints;
    codeFiles={fullfile(root,'verify_eva.m'), ...
        fullfile(root,'tools','verification','discover_hierarchy.m'), ...
        fullfile(root,'tools','verification','type_sources.m'), ...
        fullfile(root,'tools','verification','run_mab_checks.m'), ...
        fullfile(root,'tools','verification','run_sldv.m'), ...
        fullfile(root,'tools','verification','run_acceptance_objectives.m'), ...
        fullfile(root,'tools','verification','run_power_acceptance_objectives.m'), ...
        fullfile(root,'tools','verification','run_native_acceptance_goals.m'), ...
        fullfile(root,'tools','verification','run_property_proving.m'), ...
        fullfile(root,'tools','verification','run_scenarios.m'), ...
        fullfile(root,'tools','verification','load_scenario.m'), ...
        fullfile(root,'tools','verification','check_scenario.m'), ...
        fullfile(root,'tools','verification','run_sil.m'), ...
        fullfile(root,'tools','verification','run_xil.m'), ...
        fullfile(root,'tools','verification','run_pil.m'), ...
        fullfile(root,'tools','verification','eva_pil_target.m'), ...
        fullfile(root,'tools','verification','mab_checks.txt')};
    result.verificationCode=struct('file',codeFiles,'sha256',cellfun(@fileHash,codeFiles,'UniformOutput',false));
    scenarioFiles=dir(fullfile(root,'tests','scenarios','S*.yaml'));
    scenarioFiles=fullfile({scenarioFiles.folder},{scenarioFiles.name});
    result.scenarioFiles=struct('file',scenarioFiles,'sha256',cellfun(@fileHash,scenarioFiles,'UniformOutput',false));
    writeJson(fullfile(directory,'manifest.json'),result);
    updates=repmat(struct('model','','status','','warning','','error',''),numel(hierarchy.models),1);
    for k=1:numel(updates)
        updates(k).model=hierarchy.models{k};
        try
            lastwarn(''); set_param(hierarchy.models{k},'SimulationCommand','update');
            [message,id]=lastwarn;
            updates(k).status='passed';
            if ~isempty(message)
                updates(k).status='passed_with_warnings'; updates(k).warning=[id ': ' message];
            end
        catch exception
            updates(k).status='failed'; updates(k).error=exception.message;
        end
        fprintf('MODEL_UPDATE %s %s\n',updates(k).model,updates(k).status);
    end
    result.update=struct('status',aggregate({updates.status}),'models',updates);
    % Each stage returns its own findings; a failed check does not suppress
    % the independent diagnostics of the other tools.
    try
        result.mab=run_mab_checks(hierarchy,fullfile(directory,'mab'));
    catch exception
        result.mab=failedStage(exception);
    end
    if ~strcmp(result.update.status,'failed')
        try
            result.sldv=run_sldv(hierarchy,fullfile(directory,'sldv'));
        catch exception
            result.sldv=failedStage(exception);
        end
    else
        result.sldv=struct('status','skipped','reason','Model update failed');
    end
    % Property Proving: universal proof of the docs/FSM.md section 7
    % properties, independent of the coverage-oriented SLDV stage.
    if ~strcmp(result.update.status,'failed')
        try
            result.proving=run_property_proving(hierarchy,fullfile(directory,'proving'));
        catch exception
            result.proving=failedStage(exception);
        end
    else
        result.proving=struct('status','skipped','reason','Model update failed');
    end
    % Black-box scenarios (tests/scenarios/*.yaml) run with Simulink Test.
    if ~strcmp(result.update.status,'failed')
        try
            result.scenarios=run_scenarios(hierarchy,fullfile(directory,'scenarios'));
        catch exception
            result.scenarios=failedStage(exception);
        end
    else
        result.scenarios=struct('status','skipped','reason','Model update failed');
    end
    % SIL: the generated C++ runs back-to-back with the model on the SLDV
    % test cases of this run and on the scenarios, with code coverage.
    if ~strcmp(result.update.status,'failed')
        sldvData='';
        if isfield(result.sldv,'testGeneration'), sldvData=result.sldv.testGeneration.files.DataFile; end
        try
            result.sil=run_sil(hierarchy,fullfile(directory,'sil'),sldvData);
        catch exception
            result.sil=failedStage(exception);
        end
    else
        result.sil=struct('status','skipped','reason','Model update failed');
    end
    % PIL: the same stimuli and comparison as the SIL, with the generated code
    % compiled and executed on the Raspberry Pi 5 of EVA.
    if ~strcmp(result.update.status,'failed')
        try
            result.pil=run_pil(hierarchy,fullfile(directory,'pil'),sldvData);
        catch exception
            result.pil=failedStage(exception);
        end
    else
        result.pil=struct('status','skipped','reason','Model update failed');
    end
catch exception
    result.setup=failedStage(exception);
    fprintf('EVA_SETUP_ERROR %s\n',exception.message);
end
if isfield(result,'sources')
    for k=1:numel(result.sources)
        source=result.sources(k);
        try
            if ~strcmp(source.sha256,fileHash(source.file)), result.modelsUnchanged=false; end
        catch exception
            result.modelsUnchanged=false;
            result.integrityError=getReport(exception,'extended','hyperlinks','off');
        end
    end
end
states={result.update.status,result.mab.status,result.sldv.status};
if ~strcmp(result.proving.status,'not_applicable'), states{end+1}=result.proving.status; end
if ~strcmp(result.scenarios.status,'not_applicable'), states{end+1}=result.scenarios.status; end
if ~strcmp(result.sil.status,'not_applicable'), states{end+1}=result.sil.status; end
% A run without a configured board is still a complete MIL/SIL run; the
% summary shows the PIL as not_configured.
if ~ismember(result.pil.status,{'not_applicable','not_configured'}), states{end+1}=result.pil.status; end
if isfield(result,'setup'), states{end+1}=result.setup.status; end
if ~result.modelsUnchanged, states{end+1}='failed'; end
result.status=aggregate(states);
result.finishedAt=char(datetime('now','TimeZone','Europe/Rome'));
save(fullfile(directory,'summary.mat'),'result');
writeJson(fullfile(directory,'summary.json'),result);
writeSummary(fullfile(directory,'summary.html'),result);
fprintf('EVA_VERIFY_FINISHED status=%s\nREPORT %s\n',result.status,fullfile(directory,'summary.html'));
if ismember(result.status,{'failed','incomplete'})
    error('EVA:VerificationFailed','Verification %s. See %s',result.status,fullfile(directory,'summary.html'));
end
end

function status=aggregate(states)
if any(strcmp(states,'failed'))
    status='failed';
elseif any(ismember(states,{'incomplete','skipped'}))
    status='incomplete';
elseif any(strcmp(states,'passed_with_warnings'))
    status='passed_with_warnings';
else
    status='passed';
end
end

function result=failedStage(exception)
result=struct('status','failed','identifier',exception.identifier, ...
    'error',getReport(exception,'extended','hyperlinks','off'));
end

function hash=fileHash(file)
fid=fopen(file,'rb'); assert(fid>=0,'Cannot read %s',file);
cleanup=onCleanup(@()fclose(fid));
bytes=fread(fid,Inf,'*uint8');
digest=java.security.MessageDigest.getInstance('SHA-256'); digest.update(bytes);
hash=lower(reshape(dec2hex(typecast(digest.digest(),'uint8'),2).',1,[]));
end

function writeJson(file,value)
fid=fopen(file,'w'); assert(fid>=0,'Cannot write %s',file);
cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end

function writeSummary(file,r)
fid=fopen(file,'w'); assert(fid>=0,'Cannot write %s',file);
cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'<!doctype html><html lang="it"><meta charset="utf-8"><title>Verifica EVA</title>');
fprintf(fid,'<style>body{font:16px system-ui;max-width:1100px;margin:40px auto;padding:0 20px;color:#17212b}table{border-collapse:collapse;width:100%%;margin:20px 0}td,th{border:1px solid #ccd3da;padding:9px;text-align:left}pre{white-space:pre-wrap}code{overflow-wrap:anywhere}a{color:#0758a5}</style>');
fprintf(fid,'<h1>Verifica %s</h1><p><strong>Esito: %s</strong></p>',esc(r.topModel),esc(r.status));
fprintf(fid,'<p>%s — %s<br>%s</p>',esc(r.startedAt),esc(r.finishedAt),esc(r.matlab));
fprintf(fid,'<p><a href="summary.json">Dati completi JSON</a> · <a href="verification.log">Log</a></p>');
fprintf(fid,'<table><tr><th>Fase</th><th>Esito</th></tr>');
for name={'update','mab','sldv','proving','scenarios','sil','pil'}
    stage=r.(name{1}); fprintf(fid,'<tr><td>%s</td><td>%s</td></tr>',name{1},esc(stage.status));
end
fprintf(fid,'</table>');
if isfield(r.update,'models')
    for u=r.update.models(:)'
        if ~isempty(u.warning), fprintf(fid,'<p>%s: %s</p>',esc(u.model),esc(u.warning)); end
    end
end
if isfield(r,'sources')
    fprintf(fid,'<h2>Modelli verificati</h2><table><tr><th>Modello</th><th>SHA-256 del file</th></tr>');
    for s=r.sources(:)', fprintf(fid,'<tr><td>%s</td><td><code>%s</code></td></tr>',esc(s.model),s.sha256); end
    fprintf(fid,'</table><p>File dei modelli invariati durante il run: %d</p>',r.modelsUnchanged);
end
if isfield(r.mab,'scopes')
    fprintf(fid,'<h2>MAB/MAAB per ambito</h2><p>I conteggi sono per ambito; lo stesso CheckID può essere eseguito su più ambiti.</p><table><tr><th>Ambito</th><th>Esito</th><th>Passed</th><th>Warning</th><th>Failed</th><th>Incompleti/mancanti</th></tr>');
    for s=r.mab.scopes(:)'
        fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td></tr>', ...
            reportLink(s.target,s.report,r.directory),esc(s.status),s.passed,s.warnings,s.failed,s.incomplete);
        for c=s.checks(:)'
            if ~strcmp(c.status,'Passed'), fprintf(fid,'<tr><td colspan="6">%s — %s: %s</td></tr>',esc(c.id),esc(c.status),esc(c.text)); end
        end
        if ~isempty(s.error), fprintf(fid,'<tr><td colspan="6"><pre>%s</pre></td></tr>',esc(s.error)); end
    end
    fprintf(fid,'</table><p><a href="mab/results.json">Dettagli e percorsi dei report nativi MAB</a></p>');
end
if isfield(r.sldv,'testGeneration')
    t=r.sldv.testGeneration;
    fprintf(fid,'<h2>Generazione SLDV MC/DC</h2><p>%d test generati — %s</p>',t.testCount,esc(t.status));
    for o=t.objectives(:)', fprintf(fid,'<p>%s: %d obiettivi</p>',esc(o.status),o.count); end
    fprintf(fid,'<p>%s</p>',reportLink('Report nativo di generazione',t.files.Report,r.directory));
end
if isfield(r.sldv,'logic')
    l=r.sldv.logic;
    fprintf(fid,'<h2>Analisi Dead Logic / Active Logic</h2><p>Esito: %s</p>',esc(l.status));
    if isfield(l,'objectives')
        proven=0; if isfield(l,'designErrorsProven'), proven=l.designErrorsProven; end
        fprintf(fid,'<p>Active Logic: %d · Range n/a: %d · Errori di progetto dimostrati assenti (Valid): %d · Altri obiettivi: %d</p>', ...
            l.active,l.rangeNotApplicable,proven,l.otherObjectives);
        if proven>0
            fprintf(fid,'<ul>');
            for k=1:numel(l.provenObjectives), fprintf(fid,'<li>%s</li>',esc(l.provenObjectives{k})); end
            fprintf(fid,'</ul>');
        end
        fprintf(fid,'<p>%s</p>',reportLink('Report nativo della logica',l.files.Report,r.directory));
    end
end
if isfield(r.sldv,'replay')
    fprintf(fid,'<h2>Copertura del replay SLDV</h2><table><tr><th>Modello</th><th>Esito</th><th>Decision</th><th>Condition</th><th>MC/DC</th></tr>');
    for m=r.sldv.replay.metrics(:)'
        fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', ...
            esc(m.model),esc(m.status),metric(m.decision),metric(m.condition),metric(m.mcdc));
    end
    fprintf(fid,'</table><p><a href="sldv/coverage.html">Report di copertura</a> · <a href="sldv/results.json">Obiettivi e report SLDV</a></p>');
end
if isfield(r.sldv,'acceptance')
    a=r.sldv.acceptance;
    fprintf(fid,'<h2>Scenari di accettazione generati con SLDV</h2><p>Esito: %s</p>',esc(a.status));
    if isfield(a,'goalCount')
        fprintf(fid,'<p>%d obiettivi di scenario, %d test generati. Sono verifiche di raggiungibilità, non Property Proving.</p>',a.goalCount,a.testCount);
        fprintf(fid,'<p>%s</p>',reportLink('Report nativo di accettazione',a.files.Report,r.directory));
    else
        fprintf(fid,'<pre>%s</pre>',esc(jsonencode(a,PrettyPrint=true)));
    end
end
if isfield(r.proving,'properties') && ~isempty(r.proving.properties)
    fprintf(fid,'<h2>Property Proving SLDV</h2><p>Esito: %s. Una proprietà è dimostrata solo con esito Valid, per ogni sequenza di ingressi e senza ipotesi sugli ingressi.</p>',esc(r.proving.status));
    fprintf(fid,'<table><tr><th>Proprietà</th><th>Modello</th><th>Enunciato</th><th>Origine</th><th>Esito</th></tr>');
    for p=r.proving.properties(:)'
        fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', ...
            esc(p.name),esc(p.model),esc(p.statement),esc(p.origin),esc(p.status));
    end
    fprintf(fid,'</table>');
    for h=r.proving.harnesses(:)'
        fprintf(fid,'<p>%s</p>',reportLink(['Report nativo di Property Proving — ' h.model],h.report,r.directory));
    end
end
if isfield(r.scenarios,'scenarios') && ~isempty(r.scenarios.scenarios)
    fprintf(fid,'<h2>Scenari black-box (Simulink Test)</h2><p>Esito: %s. Scenari scritti in tests/scenarios a partire da specifica e FMEA; le attese non derivano dal modello.</p>',esc(r.scenarios.status));
    fprintf(fid,'<table><tr><th>Scenario</th><th>Titolo</th><th>Esito</th><th>Dettaglio</th></tr>');
    for c=r.scenarios.scenarios(:)'
        fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>',esc(c.id),esc(c.title),esc(c.status),esc(c.summary));
    end
    fprintf(fid,'</table><p>%s</p>',reportLink('Report Simulink Test',r.scenarios.report,r.directory));
end
writeInTheLoop(fid,r.sil,'SIL back-to-back (codice C++ generato)','sul codice compilato per l''host',r.directory);
writeInTheLoop(fid,r.pil,'PIL back-to-back (codice C++ sul Raspberry Pi 5)','sul codice compilato ed eseguito sul Raspberry Pi 5',r.directory);
for name={'setup','update','mab','sldv','proving','scenarios','sil','pil'}
    if isfield(r,name{1}) && ~ismember(r.(name{1}).status,{'passed','passed_with_warnings','not_applicable','not_configured'})
        fprintf(fid,'<h2>Dettagli %s</h2><pre>%s</pre>',name{1},esc(jsonencode(r.(name{1}),PrettyPrint=true)));
    end
end
fprintf(fid,'<p>Copertura e controlli di modellazione non costituiscono validazione hardware o prova di tutti i requisiti del veicolo.</p></html>');
end


function writeInTheLoop(fid,x,title,where,directory)
% SIL and PIL sections of the summary: same stimuli, comparison and coverage.
if ~isfield(x,'stimuli') || isempty(x.stimuli)
    if strcmp(x.status,'not_configured'), fprintf(fid,'<h2>%s</h2><p>Non eseguita: %s</p>',esc(title),esc(x.reason)); end
    return;
end
fprintf(fid,'<h2>%s</h2><p>Esito: %s. Stessi stimoli eseguiti sul modello e %s: %d/%d con uscite identiche; scenari black-box superati anche dal codice: %d/%d.</p>', ...
    esc(title),esc(x.status),where,x.equivalence.passed,x.equivalence.total,x.scenarios.passed,x.scenarios.total);
if isfield(x,'target'), fprintf(fid,'<p>Target: %s, %s</p><pre>%s</pre>',esc(x.target.board),esc(x.target.host),esc(x.target.remote.output)); end
fprintf(fid,'<table><tr><th>Stimolo</th><th>Origine</th><th>Esito</th><th>Dettaglio</th></tr>');
for c=x.stimuli(:)'
    fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>',esc(c.id),esc(c.kind),esc(c.status),esc(c.detail));
end
fprintf(fid,'</table>');
if isfield(x.codeCoverage,'models')
    fprintf(fid,'<h3>Copertura del codice generato</h3><p>I conteggi includono gli elementi giustificati (regole Justify, mai Exclude), elencati sotto con la motivazione.</p><table><tr><th>Modello</th><th>Statement</th><th>Decision</th><th>Condition</th><th>MC/DC</th><th>Statement giustificati</th></tr>');
    for m=x.codeCoverage.models(:)'
        fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%d</td></tr>', ...
            esc(m.model),metric(m.statement),metric(m.decision),metric(m.condition),metric(m.mcdc),m.justifiedStatements);
    end
    fprintf(fid,'</table>');
    if isfield(x.codeCoverage,'justifications')
        fprintf(fid,'<table><tr><th>File</th><th>Funzione giustificata</th><th>Motivazione</th></tr>');
        for j=x.codeCoverage.justifications(:)'
            fprintf(fid,'<tr><td>%s</td><td>%s</td><td>%s</td></tr>',esc(j.file),esc(j.function),esc(j.rationale));
        end
        fprintf(fid,'</table>');
    end
    fprintf(fid,'<p>%s</p>',reportLink('Report di copertura del codice',x.codeCoverage.report,directory));
elseif strcmp(x.codeCoverage.status,'not_supported')
    fprintf(fid,'<p>Copertura del codice non misurata qui: %s.</p>',esc(x.codeCoverage.reason));
end
end

function text=reportLink(label,file,directory)
text=esc(label);
if isempty(file) || ~isfile(file), return; end
relative=erase(file,[directory filesep]);
relative=strrep(relative,filesep,'/');
text=sprintf('<a href="%s">%s</a>',esc(relative),text);
end

function text=metric(values)
if isempty(values), text='n/a'; else, text=sprintf('%d / %d',values(1),values(2)); end
end

function text=esc(text)
text=char(string(text));
text=strrep(text,'&','&amp;'); text=strrep(text,'<','&lt;');
text=strrep(text,'>','&gt;'); text=strrep(text,'"','&quot;');
end

function restoreEnvironment(oldPath,oldFolder,cache,code,structure,oldDiary,oldDiaryFile,originalModels)
diary('off');
loaded=find_system('Type','block_diagram');
for k=1:numel(loaded)
    if bdIsLoaded(loaded{k}) && ~ismember(loaded{k},originalModels) && ...
            strcmp(get_param(loaded{k},'BlockDiagramType'),'model')
        close_system(loaded{k},0);
    end
end
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',code,'CodeGenFolderStructure',structure);
path(oldPath); cd(oldFolder);
if strcmp(oldDiary,'on'), diary(oldDiaryFile); diary('on'); end
end
