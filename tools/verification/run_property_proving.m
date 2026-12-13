function result = run_property_proving(hierarchy,directory)
%RUN_PROPERTY_PROVING SLDV Property Proving of the safety properties.
% The thirteen properties of docs/FSM.md section 7 are proved on a harness built
% at every run: the model under proof is a Model Reference, each property is
% a MATLAB Function block (an implication evaluated at every sample) feeding
% an SLDV Proof Objective. No assumption constrains the inputs. Only 'Valid'
% counts as proven; 'Falsified' fails the run, anything else is incomplete.
%   P1, P3, P4, P6, P7, P9, P12 on eva_safety_supervisor: power_state is a free
%                  input, so the proof holds for any Power Manager.
%   P10, P11 on eva_power_manager: power_permissive is a free input, so the
%                  proof holds for any Safety Supervisor.
%   P2, P5, P8, P13 on eva_top: the 12 V command against the Safety inputs
%                  exists only in the composition. P13: the 12 V
%                  go off only for a measured event or the operator.
%                  P5 covers start-up too (normally-off branch and
%                  the adoption of a line already on from INIT).
% P9 and P10 hold the inputs of their own component: a consent predicts the
% next sample of that component.
% Health flags in P6, P7 and P8 are recomputed from health_status with masks rewritten
% from docs/FSM.md section 3, never reusing the model's HealthDecode.
mkdir(directory);
models=hierarchy.models;
result=struct('status','passed','directory',directory,'harnesses',[],'properties',[]);
plans={};
if ismember('eva_safety_supervisor',models)
    plans(end+1,:)={'eva_safety_supervisor',safetyProperties()};
end
if ismember('eva_power_manager',models)
    plans(end+1,:)={'eva_power_manager',powerProperties()};
end
if ismember('eva_top',models)
    plans(end+1,:)={'eva_top',rootProperties()};
end
if isempty(plans)
    result.status='not_applicable';
    fprintf('PROVING not_applicable for %s\n',hierarchy.topModel);
    writeJson(fullfile(directory,'results.json'),result);
    return;
end
harnesses=repmat(struct('model','','status','','harness','','report','','error',''),size(plans,1),1);
properties=struct('name',{},'model',{},'statement',{},'origin',{},'status',{});
for k=1:size(plans,1)
    model=plans{k,1}; props=plans{k,2};
    harnesses(k).model=model;
    try
        [statuses,files,harnessFile]=prove(model,props,fullfile(directory,model));
        harnesses(k).harness=harnessFile; harnesses(k).report=files.Report;
        harnesses(k).status='passed';
        for j=1:numel(props)
            properties(end+1)=struct('name',props(j).name,'model',model, ...
                'statement',props(j).statement,'origin',props(j).origin, ...
                'status',statuses{j}); %#ok<AGROW>
            fprintf('PROPERTY %s %s %s\n',model,props(j).name,statuses{j});
        end
        if any(strcmp(statuses,'Falsified')), harnesses(k).status='failed';
        elseif any(~strcmp(statuses,'Valid')), harnesses(k).status='incomplete'; end
    catch exception
        harnesses(k).status='failed';
        harnesses(k).error=getReport(exception,'extended','hyperlinks','off');
        fprintf('PROVING_ERROR %s %s\n',model,exception.message);
    end
end
result.harnesses=harnesses; result.properties=properties;
if any(strcmp({harnesses.status},'failed')), result.status='failed';
elseif any(~strcmp({harnesses.status},'passed')), result.status='incomplete'; end
save(fullfile(directory,'results.mat'),'result');
writeJson(fullfile(directory,'results.json'),result);
fprintf('PROVING status=%s properties=%d\n',result.status,numel(properties));
end

function props=safetyProperties()
% Safety isolated: inputs health_status, failsafe_leak, failsafe_host,
% power_state, operator_cmd; outputs safety_state, five consents,
% power_permissive.
% Coded signals are compared with the literals of their enumerations
% (models/types), by name: no numeric code is repeated here.
props=property('P1_leak_emergency', ...
    'failsafe_leak => safety_state == EMERGENCY, in the same sample', ...
    'FMEA EXT-07', {'in_failsafe_leak','out_safety_state'}, { ...
    'function ok = P1_leak_emergency(failsafe_leak, safety_state)'
    'ok = ~failsafe_leak || safety_state == SafetyState.EMERGENCY;'});
props(end+1)=property('P12_host_fault_emergency', ...
    'failsafe_host => safety_state == EMERGENCY, in the same sample', ...
    'A measured host fault is a certain event, like the leak', {'in_failsafe_host','out_safety_state'}, { ...
    'function ok = P12_host_fault_emergency(failsafe_host, safety_state)'
    'ok = ~failsafe_host || safety_state == SafetyState.EMERGENCY;'});
props(end+1)=property('P3_no_emergency_to_armed', ...
    'previous == EMERGENCY => current not in {TELEOPERATED, DEGRADED, AUTONOMOUS}', ...
    'FSM section 4: recovery only through RESET to DISARMED', ...
    {'prev_out_safety_state','out_safety_state'}, { ...
    'function ok = P3_no_emergency_to_armed(prev_safety_state, safety_state)'
    'is_armed = safety_state == SafetyState.TELEOPERATED || safety_state == SafetyState.DEGRADED || ...'
    '    safety_state == SafetyState.AUTONOMOUS;'
    'ok = prev_safety_state ~= SafetyState.EMERGENCY || ~is_armed;'});
props(end+1)=property('P4_armed_only_with_arm', ...
    'previous not armed and current armed => operator_cmd == ARM', ...
    'FMEA ROS-28: no automatic re-arming', ...
    {'prev_out_safety_state','out_safety_state','in_operator_cmd'}, { ...
    'function ok = P4_armed_only_with_arm(prev_safety_state, safety_state, operator_cmd)'
    'was_armed = prev_safety_state == SafetyState.TELEOPERATED || prev_safety_state == SafetyState.DEGRADED || ...'
    '    prev_safety_state == SafetyState.AUTONOMOUS;'
    'is_armed = safety_state == SafetyState.TELEOPERATED || safety_state == SafetyState.DEGRADED || ...'
    '    safety_state == SafetyState.AUTONOMOUS;'
    'ok = was_armed || ~is_armed || operator_cmd == OperatorCmd.ARM;'});
props(end+1)=property('P6_state_matches_health', ...
    'AUTONOMOUS => ready_auto; TELEOPERATED => ready_manual && nav; DEGRADED => ready_manual && ~nav', ...
    'FSM sections 3-4: health masks of the driving modes', ...
    {'in_health_status','out_safety_state'}, { ...
    'function ok = P6_state_matches_health(health_status, safety_state)'
    '% Masks rewritten from docs/FSM.md section 3, independent of HealthDecode.'
    '% Bits: 0 NUCLEO, 1 PILOT, 2 NAV, 3 AUTONOMY, 4 STATION.'
    '% AUTONOMOUS = CORE + NAV + AUTONOMY + STATION (29), without PILOT.'
    'ready_manual = bitand(health_status, uint16(3)) == uint16(3);'
    'nav = bitand(health_status, uint16(4)) == uint16(4);'
    'ready_auto = bitand(health_status, uint16(29)) == uint16(29);'
    'ok = (safety_state ~= SafetyState.AUTONOMOUS || ready_auto) && ...'
    '     (safety_state ~= SafetyState.TELEOPERATED || (ready_manual && nav)) && ...'
    '     (safety_state ~= SafetyState.DEGRADED || (ready_manual && ~nav));'});
props(end+1)=property('P7_permissive_definition', ...
    'power_permissive == WAIT <=> safety_state == INIT; == STOP <=> safety_state == EMERGENCY; == ALLOW <=> safety_state not in {INIT, EMERGENCY} && core present; == KEEP <=> safety_state not in {INIT, EMERGENCY} && core absent; in the same sample, start-up included', ...
    'Four-valued run permissive of the 12 V branch', ...
    {'in_health_status','out_safety_state','out_power_permissive'}, { ...
    'function ok = P7_permissive_definition(health_status, safety_state, power_permissive)'
    '% CORE = NUCLEO (1) in a valid word (no bit outside MASK_DEFINED = 31),'
    '% rewritten from docs/FSM.md section 3.'
    'core = bitand(health_status, uint16(1)) == uint16(1) && bitand(health_status, uint16(65504)) == uint16(0);'
    'init = safety_state == SafetyState.INIT;'
    'emergency = safety_state == SafetyState.EMERGENCY;'
    'normal = ~init && ~emergency;'
    'ok = (power_permissive == PowerPermissive.WAIT) == init && ...'
    '     (power_permissive == PowerPermissive.STOP) == emergency && ...'
    '     (power_permissive == PowerPermissive.ALLOW) == (normal && core) && ...'
    '     (power_permissive == PowerPermissive.KEEP) == (normal && ~core);'});
props(end+1)=property('P9_safety_consents_match_guards', ...
    'operator_cmd == c and inputs unchanged => (previous c_ready <=> c takes effect), for ARM, DISARM, RESET, AUTONOMY, TAKEOVER', ...
    'The published consent is the guard of its command', ...
    {'prev_out_safety_state','out_safety_state','in_operator_cmd', ...
     'prev_in_health_status','in_health_status','prev_in_failsafe_leak','in_failsafe_leak', ...
     'prev_in_failsafe_host','in_failsafe_host', ...
     'prev_in_power_state','in_power_state','prev_out_arm_ready','prev_out_disarm_ready', ...
     'prev_out_reset_ready','prev_out_autonomy_ready','prev_out_takeover_ready'}, { ...
    'function ok = P9_safety_consents_match_guards(prev_state, state, cmd, prev_health, health, prev_leak, leak, prev_host, host, prev_power, power, arm_ready, disarm_ready, reset_ready, autonomy_ready, takeover_ready)'
    '% Effect of each command, from docs/FSM.md section 4.2.'
    'was_armed = prev_state == SafetyState.TELEOPERATED || prev_state == SafetyState.DEGRADED || ...'
    '    prev_state == SafetyState.AUTONOMOUS;'
    'is_manual = state == SafetyState.TELEOPERATED || state == SafetyState.DEGRADED;'
    'is_armed = is_manual || state == SafetyState.AUTONOMOUS;'
    'same = health == prev_health && leak == prev_leak && host == prev_host && power == prev_power;'
    'ok = ~same || ...'
    '    ((cmd ~= OperatorCmd.ARM || arm_ready == (~was_armed && is_armed)) && ...'
    '     (cmd ~= OperatorCmd.DISARM || disarm_ready == (was_armed && state == SafetyState.DISARMED)) && ...'
    '     (cmd ~= OperatorCmd.RESET || reset_ready == (prev_state == SafetyState.EMERGENCY && state == SafetyState.DISARMED)) && ...'
    '     (cmd ~= OperatorCmd.AUTONOMY || autonomy_ready == (prev_state ~= SafetyState.AUTONOMOUS && state == SafetyState.AUTONOMOUS)) && ...'
    '     (cmd ~= OperatorCmd.TAKEOVER || takeover_ready == (prev_state == SafetyState.AUTONOMOUS && is_manual)));'});
end

function props=powerProperties()
% Power isolated: inputs power_permissive, operator_cmd, power_feedback;
% outputs power_enable_cmd, power_on_ready, power_off_ready, power_state.
props=property('P10_power_consents_match_guards', ...
    'operator_cmd == POWER_ON/POWER_OFF and inputs unchanged => (previous power_on_ready <=> the branch goes from OFF or FAULT to ON; previous power_off_ready <=> the branch goes from ON or INIT to OFF or FAULT)', ...
    'The published consent is the guard of its command', ...
    {'prev_out_power_state','out_power_state','in_operator_cmd', ...
     'prev_in_power_permissive','in_power_permissive','prev_in_power_feedback','in_power_feedback', ...
     'prev_out_power_on_ready','prev_out_power_off_ready'}, { ...
    'function ok = P10_power_consents_match_guards(prev_power, power, cmd, prev_permissive, permissive, prev_feedback, feedback, power_on_ready, power_off_ready)'
    '% POWER_ON acts only from OFF or FAULT: from INIT a line already on is'
    '% adopted without any command. POWER_OFF switches the branch off'
    '% from ON or INIT: to OFF, or to FAULT if the DC-DC fault is still'
    '% reported (docs/FSM.md section 5).'
    'same = permissive == prev_permissive && feedback == prev_feedback;'
    'was_off = prev_power == PowerState.OFF || prev_power == PowerState.FAULT;'
    'is_off = power == PowerState.OFF || power == PowerState.FAULT;'
    'switched_off = (prev_power == PowerState.ON || prev_power == PowerState.INIT) && is_off;'
    'ok = ~same || ...'
    '    ((cmd ~= OperatorCmd.POWER_ON || power_on_ready == (was_off && power == PowerState.ON)) && ...'
    '     (cmd ~= OperatorCmd.POWER_OFF || power_off_ready == switched_off));'});
props(end+1)=property('P11_enable_command_of_state', ...
    'power_enable_cmd == NONE <=> power_state == INIT; == ON <=> power_state == ON; == OFF <=> power_state in {OFF, FAULT}; in the same sample, start-up included', ...
    'Three-valued command: the power node executes power_enable_cmd alone and leaves the line as it is only while the Power has not decided', ...
    {'out_power_state','out_power_enable_cmd'}, { ...
    'function ok = P11_enable_command_of_state(power_state, power_enable_cmd)'
    'is_off = power_state == PowerState.OFF || power_state == PowerState.FAULT;'
    'ok = (power_enable_cmd == PowerEnableCmd.NONE) == (power_state == PowerState.INIT) && ...'
    '     (power_enable_cmd == PowerEnableCmd.ON) == (power_state == PowerState.ON) && ...'
    '     (power_enable_cmd == PowerEnableCmd.OFF) == is_off;'});
end

function props=rootProperties()
% Root: inputs health_status, leak_detected, host_fault, operator_cmd,
% power_feedback; outputs safety_state, power_enable_cmd, power_state.
props=property('P2_leak_cuts_12v', ...
    'leak_detected => power_enable_cmd == OFF, from the second sample; at the first sample the Power is entering INIT and the command is NONE (never ON)', ...
    'FMEA EXT-07; NONE at the first sample', ...
    {'first_sample','in_leak_detected','out_power_enable_cmd'}, { ...
    'function ok = P2_leak_cuts_12v(first_sample, leak_detected, power_enable_cmd)'
    'ok = ~leak_detected || power_enable_cmd == PowerEnableCmd.OFF || ...'
    '     (first_sample && power_enable_cmd == PowerEnableCmd.NONE);'});
props(end+1)=property('P5_12v_on_only_by_power_on', ...
    'power_enable_cmd becomes ON only if it was already ON, or operator_cmd == POWER_ON, or the Power was in INIT and power_feedback == ON (a line already on is adopted), from the first sample (delay initial values: command NONE, power_state INIT)', ...
    'Normally-off branch; restart without switching off; FMEA EXT-09..11 and FSM section 5.2: manual reset of the DC-DC protection', ...
    {'prev_out_power_enable_cmd','out_power_enable_cmd','in_operator_cmd', ...
     'prev_out_power_state','in_power_feedback'}, { ...
    'function ok = P5_12v_on_only_by_power_on(prev_power_enable_cmd, power_enable_cmd, operator_cmd, prev_power_state, power_feedback)'
    'adopted = prev_power_state == PowerState.INIT && power_feedback == PowerFeedback.ON;'
    'ok = prev_power_enable_cmd == PowerEnableCmd.ON || power_enable_cmd ~= PowerEnableCmd.ON || ...'
    '     operator_cmd == OperatorCmd.POWER_ON || adopted;'});
props(end+1)=property('P8_12v_switched_on_only_with_core', ...
    'power_enable_cmd == ON => safety_state not in {INIT, EMERGENCY}; power_enable_cmd from OFF to ON => core present, in the same sample', ...
    'No switching on without the Nucleo evidence (ESC neutral not attested otherwise); the core is not needed to stay on', ...
    {'in_health_status','out_safety_state','prev_out_power_enable_cmd','out_power_enable_cmd'}, { ...
    'function ok = P8_12v_switched_on_only_with_core(health_status, safety_state, prev_power_enable_cmd, power_enable_cmd)'
    '% CORE = NUCLEO (1) in a valid word (no bit outside MASK_DEFINED = 31),'
    '% rewritten from docs/FSM.md section 3.'
    'core = bitand(health_status, uint16(1)) == uint16(1) && bitand(health_status, uint16(65504)) == uint16(0);'
    'normal = safety_state ~= SafetyState.INIT && safety_state ~= SafetyState.EMERGENCY;'
    'switched_on = prev_power_enable_cmd == PowerEnableCmd.OFF && power_enable_cmd == PowerEnableCmd.ON;'
    'ok = (power_enable_cmd ~= PowerEnableCmd.ON || normal) && (~switched_on || core);'});
props(end+1)=property('P13_12v_off_only_for_measured_events', ...
    'power_enable_cmd from ON to not ON => leak_detected || host_fault || power_feedback == FAULT || operator_cmd == POWER_OFF, in the same sample', ...
    'The 12 V go off only for a measured event or the operator, never for lost evidence (stale word, Nucleo, pilot, navigation)', ...
    {'prev_out_power_enable_cmd','out_power_enable_cmd','in_leak_detected','in_host_fault', ...
     'in_power_feedback','in_operator_cmd'}, { ...
    'function ok = P13_12v_off_only_for_measured_events(prev_power_enable_cmd, power_enable_cmd, leak_detected, host_fault, power_feedback, operator_cmd)'
    'switched_off = prev_power_enable_cmd == PowerEnableCmd.ON && power_enable_cmd ~= PowerEnableCmd.ON;'
    'ok = ~switched_off || leak_detected || host_fault || power_feedback == PowerFeedback.FAULT || ...'
    '     operator_cmd == OperatorCmd.POWER_OFF;'});
end

function p=property(name,statement,origin,signals,code)
p=struct('name',name,'statement',statement,'origin',origin, ...
    'signals',{signals},'code',strjoin(code,newline));
end

function [statuses,files,harnessFile]=prove(model,props,directory)
mkdir(directory);
harness=['eva_proof_' model];
assert(~bdIsLoaded(harness),'Proof harness %s already loaded',harness);
cleanup=onCleanup(@()closeHarness(harness)); %#ok<NASGU>
new_system(harness); load_system('sldvlib');
set_param(harness,'SolverType','Fixed-step','Solver','FixedStepDiscrete', ...
    'FixedStep','0.01','StopTime','1','AlgebraicLoopMsg','error');
% A model reference needs the parent on the same hardware as the SUT.
set_param(harness,'ProdHWDeviceType',get_param(model,'ProdHWDeviceType'), ...
    'ProdEqTarget',get_param(model,'ProdEqTarget'));
add_block('simulink/Ports & Subsystems/Model',[harness '/SUT'], ...
    'ModelName',model,'SimulationMode','Normal','Position',[300 100 600 500]);
signals=containers.Map;
inports=orderedPorts(model,'Inport');
for k=1:numel(inports)
    name=get_param(inports{k},'Name'); type=get_param(inports{k},'OutDataTypeStr');
    add_block('simulink/Sources/In1',[harness '/' name],'Port',num2str(k), ...
        'OutDataTypeStr',type,'Position',[20 80*k 50 80*k+20]);
    add_line(harness,[name '/1'],sprintf('SUT/%d',k),'autorouting','on');
    signals(['in_' name])=[name '/1'];
end
outports=orderedPorts(model,'Outport');
for k=1:numel(outports)
    name=get_param(outports{k},'Name');
    add_block('simulink/Sinks/Terminator',[harness '/' name '_end'], ...
        'Position',[700 80*k 720 80*k+20]);
    add_line(harness,sprintf('SUT/%d',k),[name '_end/1'],'autorouting','on');
    signals(['out_' name])=sprintf('SUT/%d',k);
end
% Previous-sample observations start from the default value of their type:
% INIT for safety_state (not armed), NONE for power_enable_cmd (with the
% normally-off branch, the 12 V are never ON at start-up without a
% POWER_ON or an adoption), INIT for power_state, as the models do;
% the other inputs from zero or their enumeration default.
types=containers.Map;
for k=1:numel(inports), types(['in_' get_param(inports{k},'Name')])=get_param(inports{k},'OutDataTypeStr'); end
for k=1:numel(outports), types(['out_' get_param(outports{k},'Name')])=get_param(outports{k},'OutDataTypeStr'); end
root=sfroot;
for j=1:numel(props)
    p=props(j); block=[harness '/' p.name]; y=120*j;
    add_block('simulink/User-Defined Functions/MATLAB Function',block, ...
        'Position',[900 y 1100 y+80]);
    chart=root.find('-isa','Stateflow.EMChart','Path',block);
    chart.Script=p.code;
    for i=1:numel(p.signals)
        add_line(harness,signal(p.signals{i}),sprintf('%s/%d',p.name,i),'autorouting','on');
    end
    objective=[harness '/' p.name '_proof'];
    add_block('sldvlib/Objectives and Constraints/Proof Objective',objective, ...
        'intervals','1','Position',[1200 y+25 1240 y+55]);
    add_line(harness,[p.name '/1'],[p.name '_proof/1'],'autorouting','on');
    handles=get_param(objective,'PortHandles');
    if ~isempty(handles.Outport)
        add_block('simulink/Sinks/Terminator',[objective '_end'],'Position',[1300 y+30 1320 y+50]);
        add_line(harness,[p.name '_proof/1'],[p.name '_proof_end/1'],'autorouting','on');
    end
end
harnessFile=fullfile(directory,[harness '.slx']);
save_system(harness,harnessFile);
writeJson(fullfile(directory,'properties.json'),rmfield(props,'signals'));
options=sldvoptions;
options.Mode='PropertyProving'; options.ProvingStrategy='Prove';
options.MaxProcessTime=300; options.SaveReport='on'; options.DisplayReport='off';
options.SaveHarnessModel='on'; options.OutputDir=fullfile(directory,'property_proving');
[processStatus,files]=sldvrun(harness,options,false);
assert(processStatus==1,'SLDV property-proving process did not complete');
loaded=load(files.DataFile); data=loaded.sldvData;
statuses=cell(1,numel(props));
for j=1:numel(props)
    matches=[];
    for o=1:numel(data.Objectives)
        if contains(objectiveName(data,o),[props(j).name '_proof']), matches(end+1)=o; end %#ok<AGROW>
    end
    assert(isscalar(matches),'Expected one proof objective for %s, found %d', ...
        props(j).name,numel(matches));
    statuses{j}=data.Objectives(matches).status;
end

    function s=signal(key)
        if isKey(signals,key), s=signals(key); return; end
        if strcmp(key,'first_sample')
            % True at the first sample only: a delayed false with initial true.
            add_block('simulink/Sources/Constant',[harness '/first_sample_false'], ...
                'Value','false','OutDataTypeStr','boolean');
            add_block('simulink/Discrete/Unit Delay',[harness '/first_sample'], ...
                'InitialCondition','true','SampleTime','0.01');
            add_line(harness,'first_sample_false/1','first_sample/1','autorouting','on');
            s='first_sample/1'; signals(key)=s; return;
        end
        % prev_out_<name> and prev_in_<name>: the signal one sample earlier.
        assert(startsWith(key,'prev_out_') || startsWith(key,'prev_in_'), ...
            'Unknown property signal: %s',key);
        source=key(6:end);
        value='0'; type=types(source);
        if startsWith(type,'Enum:')
            % Enumeration default (models/types): INIT, NONE or WAIT.
            value=char(string(Simulink.data.getEnumTypeInfo(strtrim(extractAfter(type,'Enum:')),'DefaultValue')));
            value=[strtrim(extractAfter(type,'Enum:')) '.' value];
        end
        delay=[harness '/' key];
        add_block('simulink/Discrete/Unit Delay',delay,'InitialCondition',value, ...
            'SampleTime','0.01');
        add_line(harness,signals(source),[key '/1'],'autorouting','on');
        s=[key '/1']; signals(key)=s;
    end
end

function name=objectiveName(data,o)
% The objective is linked to its Proof Objective block through ModelObjects.
name='';
objective=data.Objectives(o);
if isfield(objective,'modelObjectIdx') && ~isempty(objective.modelObjectIdx)
    item=data.ModelObjects(objective.modelObjectIdx);
    for field={'descr','designSid','sid'}
        if isfield(item,field{1}) && ~isempty(item.(field{1}))
            name=[name ' ' char(string(item.(field{1})))]; %#ok<AGROW>
        end
    end
end
if isfield(objective,'label'), name=[name ' ' char(string(objective.label))]; end
if isfield(objective,'descr'), name=[name ' ' char(string(objective.descr))]; end
end

function ports=orderedPorts(model,type)
ports=find_system(model,'SearchDepth',1,'BlockType',type);
[~,order]=sort(cellfun(@(p)str2double(get_param(p,'Port')),ports)); ports=ports(order);
end

function closeHarness(name)
if bdIsLoaded(name), close_system(name,0); end
end

function writeJson(file,value)
fid=fopen(file,'w'); assert(fid>=0,'Cannot write %s',file);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end
