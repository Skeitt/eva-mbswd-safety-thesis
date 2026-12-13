function result = verify_pil(baseRun, topModel)
%VERIFY_PIL PIL stage alone, attached to a passed verify_eva run of the same models.
%   result = verify_pil('<run id>') runs the PIL back-to-back on
%   the Raspberry Pi of the ROV with the stimuli of that verify_eva run: its
%   SLDV MC/DC test cases and the black-box scenarios. MAB, SLDV, Property
%   Proving, MIL scenarios and SIL are not repeated: they stay valid because
%   the run only starts when the three .slx files and the scenario files are
%   byte-identical (SHA-256) to the ones recorded by the base run. Any
%   difference stops the run: then verify_eva is the only valid run.
%   result = verify_pil(baseRun, name) does the same for another top model.
%
%   The board comes from the EVA_PIL_* environment variables (see
%   tools/verification/run_pil.m); EVA_PIL_HOST is required here. The output
%   goes to artifacts/verification/<topModel>/<stamp>/ like verify_eva, with
%   manifest.json, summary.json/.mat/.html, verification.log and pil/.
%   This function never saves production models.
arguments
    baseRun {mustBeTextScalar}
    topModel {mustBeTextScalar} = 'eva_top'
end
baseRun = char(baseRun); topModel = char(topModel);
assert(isvarname(topModel), 'EVA:ModelName', 'Pass a model name without its extension');
assert(~isempty(getenv('EVA_PIL_HOST')), 'EVA:PilNotConfigured', ...
    'Set EVA_PIL_HOST (and EVA_PIL_USER if not pi) before verify_pil');
root = fileparts(mfilename('fullpath'));
runs = fullfile(root, 'artifacts', 'verification', topModel);
baseDirectory = fullfile(runs, baseRun);
baseFile = fullfile(baseDirectory, 'summary.json');
assert(isfile(baseFile), 'EVA:BaseRun', 'Base run %s not found (%s)', baseRun, baseFile);
base = jsondecode(fileread(baseFile));
assert(strcmp(base.status, 'passed'), 'EVA:BaseRun', ...
    'Base run %s is %s: only a passed verify_eva run can be the base', baseRun, base.status);
assert(isfield(base.sil, 'status') && strcmp(base.sil.status, 'passed'), 'EVA:BaseRun', ...
    'The SIL of base run %s did not pass', baseRun);
% The SLDV data are found inside the base run directory, not through the
% absolute path recorded there, so a moved checkout keeps working.
sldvData = fullfile(baseDirectory, 'sldv', 'test_generation', [topModel '_sldvdata.mat']);
assert(isfile(sldvData), 'EVA:BaseRun', 'SLDV test cases of base run %s not found (%s)', baseRun, sldvData);

stamp = char(datetime('now', 'TimeZone', 'Europe/Rome', 'Format', 'yyyyMMdd_HHmmss_SSS'));
directory = fullfile(runs, stamp);
assert(~isfolder(directory), 'Run directory already exists'); mkdir(directory);
oldPath = path; oldFolder = pwd; cfg = Simulink.fileGenControl('getConfig');
oldDiary = get(0, 'Diary'); oldDiaryFile = get(0, 'DiaryFile');
originalModels = find_system('Type', 'block_diagram');
cleanup = onCleanup(@() restoreEnvironment(oldPath, oldFolder, cfg.CacheFolder, cfg.CodeGenFolder, ...
    cfg.CodeGenFolderStructure, oldDiary, oldDiaryFile, originalModels));
addpath(fullfile(root, 'models'), fullfile(root, 'models', 'types'), ...
    fullfile(root, 'tools', 'verification'), '-begin');
cd(directory);
Simulink.fileGenControl('set', 'CacheFolder', fullfile(directory, 'cache'), ...
    'CodeGenFolder', fullfile(directory, 'codegen'), 'createDir', true);
diary(fullfile(directory, 'verification.log'));
result = struct('status', 'running', 'kind', 'pil_only', 'topModel', topModel, ...
    'baseRun', baseRun, 'baseDirectory', baseDirectory, 'baseStartedAt', base.startedAt, ...
    'startedAt', char(datetime('now', 'TimeZone', 'Europe/Rome')), 'matlab', version, ...
    'directory', directory, 'sldvData', sldvData, 'identity', struct('status', 'skipped'), ...
    'pil', struct('status', 'skipped'), 'modelsUnchanged', true);
fprintf('EVA_PIL_START model=%s base=%s\nRESULTS %s\n', topModel, baseRun, directory);
try
    if bdIsLoaded(topModel)
        assert(strcmp(get_param(topModel, 'Dirty'), 'off'), 'EVA:UnsavedModel', ...
            'Save %s before running verify_pil.', topModel);
    end
    load_system(fullfile(root, 'models', [topModel '.slx']));
    hierarchy = discover_hierarchy(topModel);
    % Reload from file, as verify_eva does, so the hashes and the run refer
    % to the same revision even if the model was open in the GUI.
    for k = numel(hierarchy.models):-1:1, close_system(hierarchy.models{k}, 0); end
    load_system(fullfile(root, 'models', [topModel '.slx']));
    hierarchy = discover_hierarchy(topModel);
    result.hierarchy = hierarchy;
    sources = repmat(struct('model', '', 'file', '', 'sha256', ''), numel(hierarchy.models), 1);
    for k = 1:numel(sources)
        sources(k) = struct('model', hierarchy.nodes(k).name, 'file', hierarchy.nodes(k).file, ...
            'sha256', fileHash(hierarchy.nodes(k).file));
    end
    % The enumerations of models/types are sources of the models too.
    sources = [sources; type_sources(root)];
    result.sources = sources;
    scenarioFiles = dir(fullfile(root, 'tests', 'scenarios', 'S*.yaml'));
    scenarioFiles = fullfile({scenarioFiles.folder}, {scenarioFiles.name});
    result.scenarioFiles = struct('file', scenarioFiles, ...
        'sha256', cellfun(@fileHash, scenarioFiles, 'UniformOutput', false));
    codeFiles = {fullfile(root, 'verify_pil.m'), ...
        fullfile(root, 'tools', 'verification', 'discover_hierarchy.m'), ...
        fullfile(root, 'tools', 'verification', 'type_sources.m'), ...
        fullfile(root, 'tools', 'verification', 'load_scenario.m'), ...
        fullfile(root, 'tools', 'verification', 'check_scenario.m'), ...
        fullfile(root, 'tools', 'verification', 'run_xil.m'), ...
        fullfile(root, 'tools', 'verification', 'run_pil.m'), ...
        fullfile(root, 'tools', 'verification', 'eva_pil_target.m')};
    result.verificationCode = struct('file', codeFiles, ...
        'sha256', cellfun(@fileHash, codeFiles, 'UniformOutput', false));
    result.identity = compareWithBase(base, sources, result.scenarioFiles);
    writeJson(fullfile(directory, 'manifest.json'), result);
    fprintf('EVA_PIL_IDENTITY %s - %s\n', result.identity.status, result.identity.detail);
    if strcmp(result.identity.status, 'passed')
        try
            result.pil = run_pil(hierarchy, fullfile(directory, 'pil'), sldvData);
        catch exception
            result.pil = failedStage(exception);
        end
    else
        result.pil = struct('status', 'skipped', 'reason', ...
            'Models or scenarios differ from the base run: run verify_eva');
    end
catch exception
    result.setup = failedStage(exception);
    fprintf('EVA_SETUP_ERROR %s\n', exception.message);
end
if isfield(result, 'sources')
    for k = 1:numel(result.sources)
        try
            if ~strcmp(result.sources(k).sha256, fileHash(result.sources(k).file)), result.modelsUnchanged = false; end
        catch
            result.modelsUnchanged = false;
        end
    end
end
states = {result.identity.status, result.pil.status};
if isfield(result, 'setup'), states{end+1} = result.setup.status; end
if ~result.modelsUnchanged, states{end+1} = 'failed'; end
if any(strcmp(states, 'failed')), result.status = 'failed';
elseif any(ismember(states, {'skipped', 'not_configured', 'incomplete'})), result.status = 'incomplete';
else, result.status = 'passed';
end
result.finishedAt = char(datetime('now', 'TimeZone', 'Europe/Rome'));
save(fullfile(directory, 'summary.mat'), 'result');
writeJson(fullfile(directory, 'summary.json'), result);
writeSummary(fullfile(directory, 'summary.html'), result);
fprintf('EVA_PIL_FINISHED status=%s\nREPORT %s\n', result.status, fullfile(directory, 'summary.html'));
if ~strcmp(result.status, 'passed')
    error('EVA:VerificationFailed', 'PIL verification %s. See %s', result.status, ...
        fullfile(directory, 'summary.html'));
end
end

function identity = compareWithBase(base, sources, scenarioFiles)
% Byte identity of models and scenarios with the base run, by name.
problems = {};
baseSources = base.sources;
for k = 1:numel(sources)
    match = baseSources(strcmp({baseSources.model}, sources(k).model));
    if isempty(match)
        problems{end+1} = sprintf('%s not in the base run', sources(k).model); %#ok<AGROW>
    elseif ~strcmp(match(1).sha256, sources(k).sha256)
        problems{end+1} = sprintf('%s changed', sources(k).model); %#ok<AGROW>
    end
end
if numel(baseSources) ~= numel(sources)
    problems{end+1} = 'different model hierarchy';
end
[~, names] = cellfun(@fileparts, {scenarioFiles.file}, 'UniformOutput', false);
[~, baseNames] = cellfun(@fileparts, {base.scenarioFiles.file}, 'UniformOutput', false);
if ~isequal(sort(names), sort(baseNames))
    problems{end+1} = 'different set of scenarios';
else
    for k = 1:numel(names)
        match = base.scenarioFiles(strcmp(baseNames, names{k}));
        if ~strcmp(match(1).sha256, scenarioFiles(k).sha256)
            problems{end+1} = sprintf('scenario %s changed', names{k}); %#ok<AGROW>
        end
    end
end
if isempty(problems)
    identity = struct('status', 'passed', 'detail', sprintf( ...
        '%d models and %d scenarios identical to the base run', numel(sources), numel(scenarioFiles)));
else
    identity = struct('status', 'failed', 'detail', strjoin(problems, '; '));
end
end

function result = failedStage(exception)
result = struct('status', 'failed', 'identifier', exception.identifier, ...
    'error', getReport(exception, 'extended', 'hyperlinks', 'off'));
end

function hash = fileHash(file)
fid = fopen(file, 'rb'); assert(fid >= 0, 'Cannot read %s', file);
cleanup = onCleanup(@() fclose(fid));
bytes = fread(fid, Inf, '*uint8');
digest = java.security.MessageDigest.getInstance('SHA-256'); digest.update(bytes);
hash = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', 1, []));
end

function writeJson(file, value)
fid = fopen(file, 'w'); assert(fid >= 0, 'Cannot write %s', file);
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', jsonencode(value, PrettyPrint=true));
end

function writeSummary(file, r)
fid = fopen(file, 'w'); assert(fid >= 0, 'Cannot write %s', file);
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '<!doctype html><html lang="it"><meta charset="utf-8"><title>Verifica PIL EVA</title>');
fprintf(fid, '<style>body{font:16px system-ui;max-width:1100px;margin:40px auto;padding:0 20px;color:#17212b}table{border-collapse:collapse;width:100%%;margin:20px 0}td,th{border:1px solid #ccd3da;padding:9px;text-align:left}pre{white-space:pre-wrap}a{color:#0758a5}</style>');
fprintf(fid, '<h1>PIL %s</h1><p><strong>Esito: %s</strong></p>', esc(r.topModel), esc(r.status));
fprintf(fid, '<p>%s — %s<br>%s</p>', esc(r.startedAt), esc(r.finishedAt), esc(r.matlab));
fprintf(fid, ['<p>Agganciata al run <code>%s</code> di verify_eva (%s): MAB, SLDV, Property Proving, ' ...
    'scenari sul modello e SIL valgono da quel run.</p>'], esc(r.baseRun), esc(r.baseStartedAt));
fprintf(fid, '<p>Identità di modelli e scenari con il run di base: %s — %s</p>', ...
    esc(r.identity.status), esc(r.identity.detail));
fprintf(fid, '<p><a href="summary.json">Dati completi JSON</a> · <a href="manifest.json">Manifest</a> · <a href="verification.log">Log</a></p>');
x = r.pil;
if isfield(x, 'stimuli') && ~isempty(x.stimuli)
    fprintf(fid, ['<h2>PIL back-to-back (codice C++ sul Raspberry del ROV)</h2><p>Esito: %s. Stessi stimoli ' ...
        'sul modello e sul codice eseguito sulla scheda: %d/%d con uscite identiche; scenari black-box ' ...
        'superati anche dal codice: %d/%d.</p>'], esc(x.status), x.equivalence.passed, ...
        x.equivalence.total, x.scenarios.passed, x.scenarios.total);
    if isfield(x, 'target')
        fprintf(fid, '<p>Target: %s, %s@%s</p><pre>%s</pre>', esc(x.target.board), ...
            esc(x.target.user), esc(x.target.host), esc(x.target.remote.output));
    end
    fprintf(fid, '<table><tr><th>Stimolo</th><th>Origine</th><th>Esito</th><th>Dettaglio</th></tr>');
    for c = x.stimuli(:)'
        fprintf(fid, '<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', ...
            esc(c.id), esc(c.kind), esc(c.status), esc(c.detail));
    end
    fprintf(fid, '</table>');
else
    fprintf(fid, '<h2>PIL</h2><p>Esito: %s</p>', esc(x.status));
    if isfield(x, 'reason'), fprintf(fid, '<p>%s</p>', esc(x.reason)); end
    if isfield(x, 'error'), fprintf(fid, '<pre>%s</pre>', esc(x.error)); end
end
if isfield(r, 'setup'), fprintf(fid, '<h2>Errore di preparazione</h2><pre>%s</pre>', esc(r.setup.error)); end
fprintf(fid, '</html>');
end

function text = esc(text)
text = char(string(text));
text = strrep(text, '&', '&amp;'); text = strrep(text, '<', '&lt;');
text = strrep(text, '>', '&gt;'); text = strrep(text, '"', '&quot;');
end

function restoreEnvironment(oldPath, oldFolder, cache, code, structure, oldDiary, oldDiaryFile, originalModels)
diary('off');
loaded = find_system('Type', 'block_diagram');
for k = 1:numel(loaded)
    if bdIsLoaded(loaded{k}) && ~ismember(loaded{k}, originalModels) && ...
            strcmp(get_param(loaded{k}, 'BlockDiagramType'), 'model')
        close_system(loaded{k}, 0);
    end
end
Simulink.fileGenControl('set', 'CacheFolder', cache, 'CodeGenFolder', code, 'CodeGenFolderStructure', structure);
path(oldPath); cd(oldFolder);
if strcmp(oldDiary, 'on'), diary(oldDiaryFile); diary('on'); end
end
