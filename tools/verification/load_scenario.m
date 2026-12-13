function sc = load_scenario(file)
%LOAD_SCENARIO Read one black-box scenario (YAML) and expand it per sample.
%   sc = load_scenario(file) validates the schema of tests/scenarios/README.md
%   and returns the scenario with one value per 10 ms sample:
%     sc.inputs    health_status (uint16), leak_detected, host_fault,
%                  operator_cmd (OperatorCmd), power_feedback (PowerFeedback) -
%                  the five root inputs of eva_top
%     sc.expected  safety_state, power_enable_cmd, power_state as double
%                  codes, NaN where the scenario does not check the output
%     sc.step      index of the step each sample belongs to
%   Encodings are written from docs/FSM.md section 2, not read from the model;
%   the coded inputs are then converted to the enumerations of models/types,
%   so a wrong code in either place makes the scenario fail. An undefined
%   numeric command (e.g. 255) becomes NONE: operator_cmd is an enumeration,
%   and the wrapper rejects an undefined request before the model (FSM 2).
assert(~isempty(which('yaml.loadFile')), 'EVA:YamlToolboxMissing', ...
    'Install the "yaml" toolbox by Martin Koch (File Exchange 106765) from the Add-On Explorer.');
raw = yaml.loadFile(file);
[~, base] = fileparts(file);
fail = @(varargin) error('EVA:InvalidScenario', '%s: %s', base, sprintf(varargin{:}));

for field = {'id', 'title', 'origin', 'description', 'steps'}
    if ~isfield(raw, field{1}), fail('missing field "%s"', field{1}); end
end
if ~startsWith(base, raw.id), fail('id "%s" does not match the file name', raw.id); end
if ~iscell(raw.steps) || isempty(raw.steps), fail('"steps" must be a non-empty list'); end

% Encodings from docs/FSM.md section 2 and section 3 (bit positions).
% The word carries only freshness and link evidence; the host fault is a
% measured event and a separate input (host_fault).
bitNames = [{'NUCLEO', 'PILOT', 'NAV', 'AUTONOMY', 'STATION'}, ...
    arrayfun(@(b) sprintf('UNDEFINED_%d', b), 5:15, 'UniformOutput', false)];
commands = containers.Map({'NONE', 'ARM', 'DISARM', 'RESET', 'AUTONOMY', 'TAKEOVER', ...
    'POWER_ON', 'POWER_OFF'}, {0, 1, 2, 3, 4, 5, 6, 7});
safetyStates = containers.Map({'INIT', 'DISARMED', 'TELEOPERATED', 'DEGRADED', ...
    'EMERGENCY', 'AUTONOMOUS'}, {0, 1, 2, 3, 4, 5});
powerStates = containers.Map({'OFF', 'ON', 'FAULT', 'INIT'}, {0, 1, 2, 3});
% power_enable_cmd: command of the power node (NONE = no command, line left as it is).
enableCommands = containers.Map({'NONE', 'OFF', 'ON'}, {0, 1, 2});
% power_feedback: what the power node reports about the 12 V line.
feedbacks = containers.Map({'NONE', 'OFF', 'ON', 'FAULT'}, {0, 1, 2, 3});

nSteps = numel(raw.steps);
steps = repmat(struct('name', '', 'note', '', 'first', 0, 'last', 0, 'checkFrom', 0), nSteps, 1);
health = []; leak = []; host = []; feedback = []; cmd = []; stepOf = [];
expState = []; expEnable = []; expPower = [];
level = struct('health', [], 'leak', [], 'host_fault', false, 'power_feedback', []);
for k = 1:nSteps
    s = raw.steps{k}; tag = sprintf('step %d', k);
    unknown = setdiff(fieldnames(s), {'name', 'note', 'set', 'command', 'hold', 'expect', 'within'});
    if ~isempty(unknown), fail('%s has unknown fields: %s', tag, strjoin(unknown, ', ')); end
    if ~isfield(s, 'name') || ~isfield(s, 'expect'), fail('%s needs "name" and "expect"', tag); end
    % Level inputs keep their value until a later step changes them.
    if isfield(s, 'set')
        if isfield(s.set, 'health'), level.health = encodeHealth(s.set.health, tag); end
        if isfield(s.set, 'leak'), level.leak = logicalField(s.set.leak, [tag ' leak']); end
        % host_fault is optional and false until a step sets it.
        if isfield(s.set, 'host_fault'), level.host_fault = logicalField(s.set.host_fault, [tag ' host_fault']); end
        unknown = setdiff(fieldnames(s.set), {'health', 'leak', 'host_fault', 'power_feedback'});
        if ~isempty(unknown), fail('%s sets unknown inputs: %s', tag, strjoin(unknown, ', ')); end
        if isfield(s.set, 'power_feedback')
            level.power_feedback = lookup(feedbacks, s.set.power_feedback, [tag ' power_feedback (quote "ON"/"OFF")']);
        end
    end
    if k == 1 && (isempty(level.health) || isempty(level.leak) || isempty(level.power_feedback))
        fail('the first step must set health, leak and power_feedback');
    end
    hold = 1; if isfield(s, 'hold'), hold = s.hold; end
    within = 0; if isfield(s, 'within'), within = s.within; end
    if ~isscalar(hold) || hold < 1 || hold ~= round(hold), fail('%s: hold must be a positive integer', tag); end
    if ~isscalar(within) || within < 0 || within >= hold, fail('%s: within must be in [0, hold)', tag); end
    command = 0;
    if isfield(s, 'command')
        if isnumeric(s.command)
            % Contract of the wrapper: an undefined code is rejected, no sample.
            command = s.command;
            if ~ismember(command, cell2mat(values(commands))), command = 0; end
        elseif isKey(commands, char(s.command)), command = commands(char(s.command));
        else, fail('%s: unknown command "%s"', tag, char(s.command)); end
    end
    e = s.expect;
    unknown = setdiff(fieldnames(e), {'safety_state', 'power_enable', 'power_state'});
    if ~isempty(unknown), fail('%s: unknown expectations: %s', tag, strjoin(unknown, ', ')); end
    st = NaN; en = NaN; pw = NaN;
    if isfield(e, 'safety_state'), st = lookup(safetyStates, e.safety_state, [tag ' safety_state']); end
    if isfield(e, 'power_enable'), en = lookup(enableCommands, e.power_enable, [tag ' power_enable (quote "NONE"/"OFF"/"ON")']); end
    if isfield(e, 'power_state'), pw = lookup(powerStates, e.power_state, [tag ' power_state (quote "ON"/"OFF")']); end

    first = numel(health) + 1;
    health(end+1:end+hold) = level.health; %#ok<AGROW>
    leak(end+1:end+hold) = level.leak; %#ok<AGROW>
    host(end+1:end+hold) = level.host_fault; %#ok<AGROW>
    feedback(end+1:end+hold) = level.power_feedback; %#ok<AGROW>
    cmd(end+1:end+hold) = [command, zeros(1, hold-1)]; %#ok<AGROW> one-sample command
    stepOf(end+1:end+hold) = k; %#ok<AGROW>
    checked = [false(1, within), true(1, hold-within)];
    expState(end+1:end+hold) = mask(st, checked); %#ok<AGROW>
    expEnable(end+1:end+hold) = mask(en, checked); %#ok<AGROW>
    expPower(end+1:end+hold) = mask(pw, checked); %#ok<AGROW>
    note = ''; if isfield(s, 'note'), note = strtrim(char(s.note)); end
    steps(k) = struct('name', char(s.name), 'note', note, 'first', first, ...
        'last', first+hold-1, 'checkFrom', first+within);
end

sc = struct('id', char(raw.id), 'title', char(raw.title), 'file', file, ...
    'origin', {cellfun(@char, raw.origin, 'UniformOutput', false)}, ...
    'description', strtrim(char(raw.description)), 'steps', steps, ...
    'samples', numel(health), 'sampleTime', 0.01);
sc.inputs = struct('health_status', uint16(health(:)), 'leak_detected', logical(leak(:)), ...
    'host_fault', logical(host(:)), ...
    'operator_cmd', OperatorCmd(uint8(cmd(:))), 'power_feedback', PowerFeedback(uint8(feedback(:))));
sc.expected = struct('safety_state', expState(:), 'power_enable_cmd', expEnable(:), ...
    'power_state', expPower(:));
sc.step = stepOf(:);

    function word = encodeHealth(list, tag)
        if isempty(list), word = 0; return; end
        if ~iscell(list), list = {list}; end
        word = 0;
        for i = 1:numel(list)
            bit = find(strcmp(bitNames, char(list{i}))) - 1;
            if isempty(bit), fail('%s: unknown health bit "%s"', tag, char(list{i})); end
            word = bitor(word, bitshift(1, bit));
        end
    end
    function value = logicalField(value, tag)
        if ~islogical(value) || ~isscalar(value), fail('%s must be true or false', tag); end
    end
    function code = lookup(map, value, tag)
        % A boolean here is the YAML 1.1 trap: unquoted ON/OFF.
        if ~(ischar(value) || isstring(value)) || ~isKey(map, char(value))
            fail('%s: invalid value', tag);
        end
        code = map(char(value));
    end
end

function values = mask(value, checked)
values = NaN(1, numel(checked)); values(checked) = value;
end
