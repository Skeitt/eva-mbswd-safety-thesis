function r = check_scenario(sc, yout)
%CHECK_SCENARIO Compare the outputs of one simulation with a scenario.
%   r = check_scenario(sc, yout) takes the scenario from LOAD_SCENARIO and the
%   logged root outputs of eva_top (Dataset 'yout') and checks every sample
%   where the scenario states an expectation. r.passed is true only if all
%   steps pass; r.steps lists, for each failing step, the first mismatch.
outputs = {'safety_state', 'power_enable_cmd', 'power_state'};
names = struct('safety_state', {{'INIT', 'DISARMED', 'TELEOPERATED', 'DEGRADED', ...
    'EMERGENCY', 'AUTONOMOUS'}}, 'power_enable_cmd', {{'NONE', 'OFF', 'ON'}}, ...
    'power_state', {{'OFF', 'ON', 'FAULT', 'INIT'}});
actual = struct();
for k = 1:numel(outputs)
    values = double(yout.get(outputs{k}).Values.Data(:));
    assert(numel(values) == sc.samples, 'EVA:ScenarioLength', ...
        '%s: %s has %d samples, expected %d', sc.id, outputs{k}, numel(values), sc.samples);
    actual.(outputs{k}) = values;
end
steps = repmat(struct('name', '', 'passed', true, 'message', ''), numel(sc.steps), 1);
for s = 1:numel(sc.steps)
    step = sc.steps(s); steps(s).name = step.name;
    for n = step.checkFrom:step.last
        for k = 1:numel(outputs)
            expected = sc.expected.(outputs{k})(n);
            got = actual.(outputs{k})(n);
            if ~isnan(expected) && got ~= expected
                steps(s).passed = false;
                steps(s).message = sprintf('sample %d (t = %.2f s): %s = %s, expected %s', ...
                    n-1, (n-1)*sc.sampleTime, outputs{k}, label(outputs{k}, got), ...
                    label(outputs{k}, expected));
                break;
            end
        end
        if ~steps(s).passed, break; end
    end
end
r = struct('id', sc.id, 'title', sc.title, 'passed', all([steps.passed]), ...
    'steps', steps, 'actual', actual);
failed = find(~[steps.passed]);
if isempty(failed)
    r.summary = sprintf('%s passed (%d steps, %d samples)', sc.id, numel(steps), sc.samples);
else
    r.summary = sprintf('%s failed at step %d "%s": %s', sc.id, failed(1), ...
        steps(failed(1)).name, steps(failed(1)).message);
end

    function text = label(output, value)
        list = names.(output);
        if value >= 0 && value < numel(list) && value == round(value)
            text = list{value+1};
        else
            text = num2str(value);
        end
    end
end
