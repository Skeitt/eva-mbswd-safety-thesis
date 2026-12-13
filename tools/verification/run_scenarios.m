function result = run_scenarios(hierarchy, directory)
%RUN_SCENARIOS Run the black-box scenarios of tests/scenarios with Simulink Test.
%   One Simulink Test test file is built at every run: one simulation test
%   case per YAML scenario on eva_top, with the scenario inputs as external
%   inputs (one Dataset per scenario, mapped by inport name) and a custom
%   criteria that calls CHECK_SCENARIO on the logged outputs. The YAML files
%   are the only source of the scenarios; the test file is an output of the
%   run, saved with the evidence. Expectations are never derived from the model.
mkdir(directory);
result = struct('status', 'passed', 'directory', directory, 'scenarios', [], ...
    'testFile', '', 'report', '');
if ~strcmp(hierarchy.topModel, 'eva_top')
    result.status = 'not_applicable';
    fprintf('SCENARIOS not_applicable for %s\n', hierarchy.topModel);
    writeJson(fullfile(directory, 'results.json'), result);
    return;
end
root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
files = dir(fullfile(root, 'tests', 'scenarios', 'S*.yaml'));
assert(~isempty(files), 'EVA:NoScenarios', 'No scenario found in tests/scenarios');
scenarios = repmat(struct('id', '', 'title', '', 'file', '', 'status', '', ...
    'summary', '', 'steps', []), numel(files), 1);
loaded = cell(numel(files), 1);
for k = 1:numel(files)
    scenarios(k).file = fullfile(files(k).folder, files(k).name);
    try
        loaded{k} = load_scenario(scenarios(k).file);
        scenarios(k).id = loaded{k}.id; scenarios(k).title = loaded{k}.title;
    catch exception
        scenarios(k).status = 'invalid'; scenarios(k).summary = exception.message;
        fprintf('SCENARIO_INVALID %s\n', exception.message);
    end
end

inputsDir = fullfile(directory, 'inputs'); checksDir = fullfile(directory, 'checks');
mkdir(inputsDir); mkdir(checksDir);
sltest.testmanager.clear; sltest.testmanager.clearResults;
cleanup = onCleanup(@() sltest.testmanager.clear); %#ok<NASGU>
testFile = fullfile(directory, 'eva_scenarios.mldatx');
tf = sltest.testmanager.TestFile(testFile);
suites = getTestSuites(tf); suite = suites(1); suite.Name = 'Black-box scenarios';
placeholder = getTestCases(suite);
cases = cell(numel(files), 1);
for k = find(~strcmp({scenarios.status}, 'invalid'))
    sc = loaded{k};
    % External inputs: one timeseries per root inport, exactly on the sample hits.
    t = (0:sc.samples-1)' * sc.sampleTime;
    inputs = Simulink.SimulationData.Dataset;
    for name = {'health_status', 'leak_detected', 'host_fault', 'operator_cmd', 'power_feedback'}
        series = timeseries(sc.inputs.(name{1}), t, 'Name', name{1});
        series = setinterpmethod(series, 'zoh');
        inputs = inputs.addElement(series, name{1});
    end
    inputFile = fullfile(inputsDir, [sc.id '.mat']);
    save(inputFile, 'inputs');
    specFile = fullfile(checksDir, [sc.id '_scenario.mat']);
    checkFile = fullfile(checksDir, [sc.id '_check.mat']);
    save(specFile, 'sc');
    tc = createTestCase(suite, 'simulation', sprintf('%s %s', sc.id, sc.title));
    setProperty(tc, 'Model', 'eva_top');
    setProperty(tc, 'OverrideStopTime', true, 'StopTime', (sc.samples-1) * sc.sampleTime);
    input = addInput(tc, inputFile);
    map(input, 0); % map Dataset elements to inports by block name
    criteria = getCustomCriteria(tc);
    criteria.Enabled = true;
    criteria.Callback = sprintf([ ...
        'spec = load(''%s'');\n' ...
        'r = check_scenario(spec.sc, test.sltest_simout.get(''yout''));\n' ...
        'save(''%s'', ''r'');\n' ...
        'test.verifyTrue(r.passed, r.summary);'], specFile, checkFile);
    cases{k} = tc;
end
remove(placeholder);
saveToFile(tf);
result.testFile = testFile;

runResult = run(tf);
report = fullfile(directory, 'scenario_report.pdf');
try
    sltest.testmanager.report(runResult, report, 'Title', 'EVA black-box scenarios', ...
        'IncludeTestResults', 0, 'LaunchReport', false);
    result.report = report;
catch exception
    fprintf('SCENARIO_REPORT_ERROR %s\n', exception.message);
end
caseResults = getTestCaseResults(getTestSuiteResults(getTestFileResults(runResult)));
outcomes = containers.Map;
for c = 1:numel(caseResults)
    outcomes(caseResults(c).Name) = char(string(caseResults(c).Outcome));
end
for k = find(~strcmp({scenarios.status}, 'invalid'))
    name = sprintf('%s %s', scenarios(k).id, scenarios(k).title);
    outcome = 'Missing'; if isKey(outcomes, name), outcome = outcomes(name); end
    checkFile = fullfile(checksDir, [scenarios(k).id '_check.mat']);
    if isfile(checkFile)
        check = load(checkFile); check = check.r;
        scenarios(k).summary = check.summary;
        scenarios(k).steps = rmfield(check.steps, {});
    else
        scenarios(k).summary = 'The custom criteria did not run (see the Simulink Test report).';
    end
    if strcmp(outcome, 'Passed') && isfile(checkFile) && check.passed
        scenarios(k).status = 'passed';
    else
        scenarios(k).status = 'failed';
    end
    fprintf('SCENARIO %s %s - %s\n', scenarios(k).id, scenarios(k).status, scenarios(k).summary);
end
result.scenarios = scenarios;
if any(~strcmp({scenarios.status}, 'passed')), result.status = 'failed'; end
save(fullfile(directory, 'results.mat'), 'result');
writeJson(fullfile(directory, 'results.json'), result);
fprintf('SCENARIOS status=%s passed=%d/%d\n', result.status, ...
    nnz(strcmp({scenarios.status}, 'passed')), numel(scenarios));
end

function writeJson(file, value)
fid = fopen(file, 'w'); assert(fid >= 0, 'Cannot write %s', file);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid, '%s\n', jsonencode(value, PrettyPrint=true));
end
