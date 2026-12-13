function result=build_model(modelFolder)
%BUILD_MODEL Rebuild the three EVA models.
%   build_model           rebuilds models/ in place (compare with git).
%   build_model(folder)   rebuilds copies placed in a new folder.
% Every coded signal (modes, states, permissive, commands, feedback) has an
% enumeration in models/types, shared by the three models and exported to
% eva_types.h for the wrapper: one definition of each code, checked types.
% Charts and subsystems are rebuilt from scratch on every run, so the script
% is idempotent. Model configuration sets are preserved, except the code
% generation settings, which are enforced here (see configureCodegen).
% After the build it runs a model update only; MAB, SLDV, coverage and SIL
% stay in verify_eva.
root=fileparts(fileparts(fileparts(mfilename('fullpath'))));
models={'eva_safety_supervisor','eva_power_manager','eva_top'};
source=fullfile(root,'models');
if nargin==0
    modelFolder=source;
else
    assert(~isfolder(modelFolder),'EVA:Folder','Use a new folder for candidates');
    mkdir(modelFolder);
    for k=1:3, copyfile(fullfile(source,[models{k} '.slx']),modelFolder); end
end
modelFolder=char(java.io.File(modelFolder).getCanonicalPath());
assert(all(~cellfun(@bdIsLoaded,models)),'EVA:Loaded', ...
    'Close the eva_* models first (a fresh MATLAB session is recommended)');
oldPath=path; cleanup=onCleanup(@()restore(models,oldPath)); %#ok<NASGU>
addpath(modelFolder,fullfile(root,'models','types'),'-begin'); load_system('simulink');
for k=1:3, load_system(fullfile(modelFolder,[models{k} '.slx'])); end
for k=1:3, configureCodegen(models{k}); end
buildSafety(models{1}); save_system(models{1});
buildPower(models{2}); save_system(models{2});
buildTop(models{3}); save_system(models{3});
updates=cell(1,3);
for k=1:3
    try
        set_param(models{k},'SimulationCommand','update'); updates{k}='passed';
    catch exception
        updates{k}=['failed: ' exception.message];
    end
    fprintf('UPDATE %s %s\n',models{k},updates{k});
end
for k=1:3, save_system(models{k}); end
result=struct('folder',modelFolder,'models',{models},'update',{updates});
end

%% Safety Supervisor: 5 inputs, 7 outputs ----------------------------------
function buildSafety(m)
ch=chart(m,'SafetySupervisor');
clearExcept(m,{'SafetySupervisor'});
w=get_param(m,'ModelWorkspace'); clear(w);
% Health word: only freshness and link evidence, bit0 NUCLEO, bit1 PILOT,
% bit2 NAV, bit3 AUTONOMY, bit4 STATION. A bit at 0, or a word set to 0 by the
% wrapper when it is stale, is lost information: never EMERGENCY, never the
% 12 V off. Measured events (leak, host fault, DC-DC fault) enter directly.
% A failsafe is the reason to leave a mode (one per bit, plus an invalid word);
% a ready flag is the permission to enter one. Ready levels: CORE subset of
% MANUAL; CORE and NAV subsets of AUTONOMOUS. The pilot is needed only by
% MANUAL, the station only by AUTONOMOUS.
% Element-wise masks, in order: word, nucleo, pilot, nav, autonomy, station
% (failsafe = check not met), then ready_core, ready_manual, ready_auto.
% Element 1 is MASK_INVALID = bitcmp(MASK_DEFINED = 31) on 16 bits, required 0.
% CORE = 1, MANUAL = 3, AUTONOMOUS = 29 (see docs/FSM.md section 3).
% An invalid word is lost information, like 0x0000, so every ready mask
% also covers MASK_INVALID (required 0): no ready flag from a corrupted word.
parameter(w,'HEALTH_MASKS',[65504 1 2 4 8 16 65505 65507 65533],'uint16');
parameter(w,'HEALTH_REQUIRED',[0 1 2 4 8 16 1 3 29],'uint16');
clearChart(ch);
configure(ch,['MODE decides the vehicle mode; control ' ...
    'authority is a fixed function of safety_state (TELEOPERATED/DEGRADED: pilot, AUTONOMOUS: ' ...
    'autonomy, else none). MANUAL groups the piloted modes and needs the pilot; AUTONOMOUS needs ' ...
    'the station. DEGRADED: pilot drives without navigation. OUTPUTS, after MODE, derives the ' ...
    'run permissive of the 12 V branch (WAIT/ALLOW/KEEP/STOP) and the command ' ...
    'consents. Only measured events (leak, host fault) lead to EMERGENCY; lost evidence ' ...
    'leads from ARMED to DISARMED with the 12 V kept.']);
inputs=[decodeNames()',repmat({'boolean'},9,1);{'failsafe_leak','boolean';'failsafe_host','boolean'; ...
    'power_state','Enum: PowerState';'operator_cmd','Enum: OperatorCmd'}];
for k=1:size(inputs,1), datum(ch,inputs{k,1},'Input',inputs{k,2},k,''); end
datum(ch,'safety_state','Output','Enum: SafetyState',1,'SafetyState.INIT');
% Command consents: true when the command would take effect at the
% next sample if the inputs do not change. Ports 2-6, permissive last (port 7)
% so that its line to the Power stays below the others (planar root).
ready=readyNames();
for k=1:numel(ready), datum(ch,ready{k},'Output','boolean',k+1,'false'); end
datum(ch,'power_permissive','Output','Enum: PowerPermissive',numel(ready)+2,'PowerPermissive.WAIT');
% Codes are enumeration literals (models/types): no chart constant repeats them.

% Two parallel regions: MODE decides safety_state, OUTPUTS derives
% the run permissive and the command consents from it. OUTPUTS runs second,
% after the MODE transitions of the same sample, so it always sees the final
% state; computing them in the mode states instead would leave a stale value
% when a deeper transition exits an ancestor whose during action already ran,
% and would update data read by the same state's guards (MAB jc_0741).
ch.Decomposition='PARALLEL_AND';
mode=state(ch,'MODE',[-60 -80 2260 1740],{});
mode.ExecutionOrder=1;
% Compact layout: EMERGENCY in the top row, next to INIT;
% states sized to their entry actions; gaps sized to the labels between them.
% Label boxes (decorate) are about 7 px per character and 14 px per row.
% Vertical corridors are about four times the tallest label they carry, so
% each label stays in the first quarter of its transition (MAB jc_0770).
% TELEOPERATED/DEGRADED end 6 px inside MANUAL: the AUTONOMY label, which
% starts 10 px after TELEOPERATED, stays outside the MANUAL border.
init=state(mode,'INIT',[200 120 340 110],{'safety_state = SafetyState.INIT;'});
emergency=state(mode,'EMERGENCY',[1000 100 520 130],{'safety_state = SafetyState.EMERGENCY;'});
normal=state(mode,'NORMAL',[100 500 1620 1100],{});
disarmed=state(normal,'DISARMED',[200 590 520 110],{'safety_state = SafetyState.DISARMED;'});
armed=state(normal,'ARMED',[200 930 1300 620],{});
manual=state(armed,'MANUAL',[250 1000 486 510],{});
teleop=state(manual,'TELEOPERATED',[380 1120 350 110],{'safety_state = SafetyState.TELEOPERATED;'});
degraded=state(manual,'DEGRADED',[380 1370 350 110],{'safety_state = SafetyState.DEGRADED;'});
autonomous=state(armed,'AUTONOMOUS',[1060 1120 360 110],{'safety_state = SafetyState.AUTONOMOUS;'});
% Run permissive of the 12 V branch: WAIT while the Safety
% is in INIT (no decision yet), STOP in EMERGENCY (measured event), ALLOW in
% NORMAL with the core (switching on allowed), KEEP in NORMAL without the core
% (no switching on, but a branch already on stays on: lost evidence is not a
% reason to cut the 12 V; the firmware of the Nucleo gives the neutral). Computed
% by one graphical function, called on entry too: at the first sample the Power
% must already see STOP for a leak at start-up, and the single body keeps
% one copy of each decision (no entry duplicate, no dead logic).
% Command consents: the condition of the guard of each command, in the
% state where that guard leaves. P7 and P9 prove them against the guards.
% During action only: an en, du action would duplicate every condition in an
% entry copy that runs at the first sample alone (dead logic, MC/DC gap).
% At the first sample the consents keep their initial value false, which is
% exact: the first state is INIT, or EMERGENCY for a leak.
permissiveFunction(ch,[2300 560 1200 960]);
outputs=state(ch,'OUTPUTS',[2300 -80 900 560],{},{ ...
    'power_permissive = run_permissive(safety_state, ready_core);'},'en, du');
outputs.LabelString=sprintf('%s\ndu:',outputs.LabelString);
consents={ ...
    'arm_ready = safety_state == SafetyState.DISARMED && ...', ...
    '    ready_manual && power_state == PowerState.ON;', ...
    'disarm_ready = safety_state == SafetyState.TELEOPERATED || ...', ...
    '    safety_state == SafetyState.DEGRADED || ...', ...
    '    safety_state == SafetyState.AUTONOMOUS;', ...
    'reset_ready = safety_state == SafetyState.EMERGENCY && ...', ...
    '    !failsafe_leak && !failsafe_host && ready_core;', ...
    'autonomy_ready = safety_state == SafetyState.TELEOPERATED && ready_auto;', ...
    'takeover_ready = safety_state == SafetyState.AUTONOMOUS && ready_manual;'};
for k=1:numel(consents), outputs.LabelString=sprintf('%s\n %s',outputs.LabelString,consents{k}); end
outputs.ExecutionOrder=2;

start=junction(mode,[60 60]); default(mode,start,45);
default(normal,disarmed,60);
% Measured events: the leak and the host fault are the only reasons
% for EMERGENCY, from any state.
arrow(mode,start,emergency,'[failsafe_leak || failsafe_host]',1,3,0,[1400 0]);
arrow(mode,start,init,'/* No measured event at startup */',2,6,9,[]);
arrow(mode,init,emergency,'[failsafe_leak || failsafe_host]',1,3,9,[0 200]);
arrow(mode,init,normal,'[ready_core]',2,6,0,[250 0]);
% NORMAL <-> EMERGENCY: two straight vertical edges, labels in the gap.
arrow(mode,normal,emergency,'[failsafe_leak || failsafe_host]',1,0,6,[1050 0]);
arrow(mode,emergency,normal, ...
    '[operator_cmd == OperatorCmd.RESET && !failsafe_leak && !failsafe_host && ready_core]',1,6,0,[1300 0]);
% Every unplanned exit from ARMED goes to DISARMED (new ARM needed, ROS-28).
% An invalid word or the Nucleo lost is lost evidence, not a measured
% event: DISARMED with the 12 V kept.
arrow(normal,armed,disarmed, ...
    '[operator_cmd == OperatorCmd.DISARM || power_state ~= PowerState.ON || failsafe_word || failsafe_nucleo]',1,0,6,[700 0]);
arrow(normal,disarmed,armed, ...
    '[operator_cmd == OperatorCmd.ARM && ready_manual && power_state == PowerState.ON]',1,6,0,[340 0]);
% Pilot lost while piloting: only the MANUAL modes need the pilot.
arrow(normal,manual,disarmed,'[failsafe_pilot]',1,0,6,[270 0]);
% ARMED entry and TAKEOVER both enter MANUAL; its entry picks the mode:
% full teleoperation with navigation, degraded driving without.
default(armed,manual,50);
entry=junction(manual,[330 1065]); default(manual,entry,45);
arrow(manual,entry,teleop,'[!failsafe_nav]',1,3,0,[]);
arrow(manual,entry,degraded,'/* No navigation */',2,6,9,[]);
arrow(manual,teleop,degraded,'[failsafe_nav]',1,6,0,[420 0]);
arrow(manual,degraded,teleop,'[!failsafe_nav]',1,0,6,[570 0]);
arrow(armed,teleop,autonomous,'[operator_cmd == OperatorCmd.AUTONOMY && ready_auto]',2,3,9,[0 1150]);
% TAKEOVER: only with the pilot available; MANUAL entry picks the mode.
arrow(armed,autonomous,manual,'[operator_cmd == OperatorCmd.TAKEOVER && ready_manual]',1,9,3,[0 1200]);
% Station, navigation or autonomy lost: DISARMED, new ARM needed.
arrow(normal,autonomous,disarmed, ...
    '[failsafe_station || failsafe_nav || failsafe_autonomy]',2,0,3,[]);
tidyChart(ch);

in(m,'health_status',1,'uint16',[-400 0 -370 20]);
decode(m);
set_param([m '/SafetySupervisor'],'Position',[450 50 850 1350],'ContentPreviewEnabled','off');
align(m,'health_status','HealthDecode',1);
% The leak and host fault measures at the root are the failsafes here
% (catalogue FS_LEAK, FS_HOST).
raw={'failsafe_leak','boolean';'failsafe_host','boolean';'power_state','Enum: PowerState';'operator_cmd','Enum: OperatorCmd'};
for k=1:4
    in(m,raw{k,1},k+1,raw{k,2},[-400 0 -370 20]);
    align(m,raw{k,1},'SafetySupervisor',k+9);
end
wire(m,'health_status/1','HealthDecode/1','health_status');
names=decodeNames();
for k=1:9, wire(m,sprintf('HealthDecode/%d',k),sprintf('SafetySupervisor/%d',k),names{k}); end
for k=1:4, wire(m,[raw{k,1} '/1'],sprintf('SafetySupervisor/%d',k+9),raw{k,1}); end
outs=[{'safety_state','Enum: SafetyState'};[readyNames()',repmat({'boolean'},5,1)];{'power_permissive','Enum: PowerPermissive'}];
for k=1:size(outs,1)
    out(m,outs{k,1},k,outs{k,2},[1100 0 1130 20]);
    alignOut(m,outs{k,1},'SafetySupervisor',k);
    wire(m,sprintf('SafetySupervisor/%d',k),[outs{k,1} '/1'],outs{k,1});
end
propagate(m);
describe(m,'health_status uint16 (freshness and link evidence), failsafe_leak and failsafe_host (measured events), power_state (previous sample, PowerState), operator_cmd (OperatorCmd).', ...
    'HealthDecode turns the word into failsafes and ready flags; the chart decides the mode and the 12 V run permissive.', ...
    'safety_state (SafetyState), five command consents, power_permissive (PowerPermissive WAIT/ALLOW/KEEP/STOP). Control authority is derived from safety_state by the gates.',[450 1450]);
set_param(m,'Description','EVA Safety Supervisor: mask decoding and one exclusive hierarchical chart.');
set_param(m,'ZoomFactor','100');
end

function permissiveFunction(ch,position)
% Run permissive as a graphical function of the chart: the C
% action language has no conditional statement for a four-valued assignment,
% and a MATLAB function would put MATLAB expressions in a C chart (MAB db_0127).
% Flow chart (db_0132, jc_0752, jc_0773, jc_0775): conditions alone on the
% horizontal edges, condition actions alone on the vertical ones, each brace
% on its own line; the local value is assigned in the branches and the return
% value once, on the last edge before the terminating junction (jc_0511).
% Vertical edges are about four times their label, so each label stays in
% the first quarter of its edge (jc_0770).
f=Stateflow.Function(ch);
f.LabelString='permissive = run_permissive(state, core)';
f.Position=position;
arguments={'state','Input','Enum: SafetyState';'core','Input','boolean'; ...
    'permissive','Output','Enum: PowerPermissive';'value','Local','Enum: PowerPermissive'};
for k=1:size(arguments,1)
    d=find(f,'-isa','Stateflow.Data','Name',arguments{k,1});
    if isempty(d), d=Stateflow.Data(f); d.Name=arguments{k,1}; end
    d.Scope=arguments{k,2}; d.DataType=arguments{k,3}; d.Props.Array.Size='1';
end
% Decision column on the left (INIT, EMERGENCY, core, otherwise KEEP); each
% decision goes right to its own column, then down to the merge row.
x=position(1)+[60 330 600 870]; y=position(2)+[80 220 360 640 860];
j1=junction(f,[x(1) y(1)]); j2=junction(f,[x(1) y(2)]); j3=junction(f,[x(1) y(3)]);
j4=junction(f,[x(1) y(4)]);
a1=junction(f,[x(4) y(1)]); a2=junction(f,[x(3) y(2)]); a3=junction(f,[x(2) y(3)]);
m3=junction(f,[x(2) y(4)]); m2=junction(f,[x(3) y(4)]); m1=junction(f,[x(4) y(4)]);
done=junction(f,[x(4) y(5)]);
action=@(text) sprintf('{\n%s\n}',text);
default(f,j1,40);
arrow(f,j1,a1,'[state == SafetyState.INIT]',1,3,9,[]);
arrow(f,j1,j2,'',2,6,0,[]);
arrow(f,a1,m1,action('value = PowerPermissive.WAIT;'),1,6,0,[]);
arrow(f,j2,a2,'[state == SafetyState.EMERGENCY]',1,3,9,[]);
arrow(f,j2,j3,'',2,6,0,[]);
arrow(f,a2,m2,action('value = PowerPermissive.STOP;'),1,6,0,[]);
arrow(f,j3,a3,'[core]',1,3,9,[]);
arrow(f,j3,j4,action('value = PowerPermissive.KEEP;'),2,6,0,[]);
arrow(f,a3,m3,action('value = PowerPermissive.ALLOW;'),1,6,0,[]);
arrow(f,j4,m3,'',1,3,9,[]);
arrow(f,m3,m2,'',1,3,9,[]);
arrow(f,m2,m1,'',1,3,9,[]);
arrow(f,m1,done,action('permissive = value;'),1,6,0,[]);
end

function names=readyNames()
% Command consents of the Safety, in command order ARM...TAKEOVER.
names={'arm_ready','disarm_ready','reset_ready','autonomy_ready','takeover_ready'};
end

function names=decodeNames()
% HealthDecode outputs, in the order of HEALTH_MASKS. Failsafe names follow
% the FMEA catalogue (FS_WORD, FS_NUCLEO, ...).
% No HOST bit; the host fault is a measured event and a direct input.
names={'failsafe_word','failsafe_nucleo','failsafe_pilot', ...
    'failsafe_nav','failsafe_autonomy','failsafe_station','ready_core','ready_manual','ready_auto'};
end

function decode(m)
q=[m '/HealthDecode'];
% Thirteen chart inputs over 1300 px: ports every 100 px. Nine outputs over
% 900 px put HealthDecode outputs exactly in front of chart ports 1-9.
add_block('simulink/Ports & Subsystems/Subsystem',q,'Position',[0 50 250 950]);
b=find_system(q,'SearchDepth',1,'Type','block');
for k=1:numel(b), if ~strcmp(b{k},q), delete_block(b{k}); end, end
clearLines(q);
% One vectorized path (no branches): (word & MASKS) == REQUIRED, element-wise.
% The first six checks are negated: a failsafe is a check that is not met.
% Element 1 is the valid word: (word & MASK_INVALID) == 0.
attributes=sprintf('Outputs = %%<Outputs>\nDisplayOption = %%<DisplayOption>\nBusSelectionMode = %%<BusSelectionMode>');
in(q,'health_status',1,'uint16',[-150 605 -120 625]);
constant(q,'Masks','HEALTH_MASKS','uint16',[100 660 220 690]);
constant(q,'Required','HEALTH_REQUIRED','uint16',[400 740 540 770]);
add_block('simulink/Logic and Bit Operations/Bitwise Operator',[q '/Masked'], ...
    'Operator','AND','UseBitMask','off','NumInputPorts','2','Position',[350 585 420 705]);
add_block('simulink/Logic and Bit Operations/Relational Operator',[q '/Checks'], ...
    'Operator','==','OutDataTypeStr','Inherit: Inherit via back propagation', ...
    'Position',[650 590 720 810]);
add_block('simulink/Signal Routing/Demux',[q '/CheckDemux'],'Outputs','[6 3]', ...
    'DisplayOption','bar','Position',[850 100 860 1300],'AttributesFormatString',attributes);
add_block('simulink/Logic and Bit Operations/Logical Operator',[q '/NotMet'], ...
    'Operator','NOT','OutDataTypeStr','boolean','Position',[1000 380 1040 420]);
add_block('simulink/Signal Routing/Demux',[q '/FailsafeDemux'],'Outputs','6', ...
    'DisplayOption','bar','Position',[1200 50 1210 650],'AttributesFormatString',attributes);
add_block('simulink/Signal Routing/Demux',[q '/ReadyDemux'],'Outputs','3', ...
    'DisplayOption','bar','Position',[1200 750 1210 1050],'AttributesFormatString',attributes);
p=get_param([q '/health_status'],'PortHandles'); set_param(p.Outport,'ShowPropagatedSignals','on');
wire(q,'health_status/1','Masked/1','');
wire(q,'Masks/1','Masked/2','masks');
wire(q,'Masked/1','Checks/1','masked_word');
wire(q,'Required/1','Checks/2','required');
wire(q,'Checks/1','CheckDemux/1','checks');
wire(q,'CheckDemux/1','NotMet/1','checks_met');
wire(q,'NotMet/1','FailsafeDemux/1','failsafes');
wire(q,'CheckDemux/2','ReadyDemux/1','ready');
names=decodeNames();
for k=1:9
    source='FailsafeDemux'; port=k;
    if k>6, source='ReadyDemux'; port=k-6; end
    out(q,names{k},k,'boolean',[1400 0 1430 20]);
    alignOut(q,names{k},source,port);
    wire(q,sprintf('%s/%d',source,port),[names{k} '/1'],names{k});
end
% Adding ports can resize the block: restore the size that aligns the outputs.
set_param(q,'Position',[0 50 250 950]);
set_param(q,'ContentPreviewEnabled','off','ZoomFactor','100');
describe(q,'health_status uint16 from the health monitor node (already time-qualified; 0 when stale).', ...
    'Combinational decoding only: failsafes are (word & MASK) ~= REQUIRED, ready flags are (word & MASK) == REQUIRED; failsafe_word rejects bits 5-15, and so does every ready mask.', ...
    'Six failsafes and ready_core, ready_manual, ready_auto. No memory, timer or delay.',[0 1400]);
end

%% Power Manager: 3 inputs, 4 outputs, 4 states ----------------------------
function buildPower(m)
ch=chart(m,'EvaPowerManager');
clearExcept(m,{'EvaPowerManager'});
w=get_param(m,'ModelWorkspace'); clear(w);
clearChart(ch);
configure(ch,['12 V branch: INIT at start-up until the ' ...
    'Safety decides and the power node reports the line (no write in INIT); DC-DC fault, the ' ...
    'Safety STOP and operator OFF disable it; operator ON with the ALLOW permissive enables it ' ...
    'from OFF or FAULT, and from INIT a line already on is adopted with ALLOW or KEEP. KEEP ' ...
    '(Safety without the core) never enables and never disables. power_enable_cmd is the ' ...
    'command of the power node: NONE in INIT (line left as it is), OFF, ON.']);
% Chart ports: power_permissive last, so that its branch to PowerConsents
% leaves from the bottom input line without crossing the others (jc_0903).
datum(ch,'operator_cmd','Input','Enum: OperatorCmd',1,'');
datum(ch,'power_feedback','Input','Enum: PowerFeedback',2,'');
datum(ch,'power_permissive','Input','Enum: PowerPermissive',3,'');
% The command of the power node has three values (PowerEnableCmd): with a
% boolean, false in INIT would mean "do not write", a rule left to the node.
datum(ch,'power_enable_cmd','Output','Enum: PowerEnableCmd',1,'PowerEnableCmd.NONE');
datum(ch,'power_state','Output','Enum: PowerState',2,'PowerState.INIT');
% Layout: INIT, the initial state, top-left as required for the
% default destination (jc_0531); OFF under it, ON and FAULT on the same row.
% INIT is wide: its two exits to OFF go straight down on the left, the
% exit to ON leaves from the bottom on the right and the one to FAULT from
% the right side, above every other route, so no transition crosses another.
init=state(ch,'INIT',[300 100 1000 160],{'power_state = PowerState.INIT;','power_enable_cmd = PowerEnableCmd.NONE;'});
off=state(ch,'OFF',[300 700 500 160],{'power_state = PowerState.OFF;','power_enable_cmd = PowerEnableCmd.OFF;'});
on=state(ch,'ON',[1250 700 500 160],{'power_state = PowerState.ON;','power_enable_cmd = PowerEnableCmd.ON;'});
fault=state(ch,'FAULT',[2200 700 500 160],{'power_state = PowerState.FAULT;','power_enable_cmd = PowerEnableCmd.OFF;'});
% INIT: the model has not decided yet and the power node leaves the
% line as it is. Priority: a reported DC-DC fault, then the Safety STOP or
% POWER_OFF, then a known line once the Safety has decided without STOP
% (ALLOW, or KEEP without the core): a line already on is adopted, so a
% restart does not switch the 12 V off. POWER_ON has no
% effect in INIT: the line state is unknown and a
% live power node reports it within 100 ms. With feedback NONE it waits,
% whatever the Safety does, until the power node answers. A single default
% path needs no junction (db_0129); it comes from above (jc_0531).
default(ch,init,45);
arrow(ch,init,fault,'[power_feedback == PowerFeedback.FAULT]',1,3,0,[2450 0]);
arrow(ch,init,off,'[power_permissive == PowerPermissive.STOP || operator_cmd == OperatorCmd.POWER_OFF]',2,6,0,[330 0]);
arrow(ch,init,on,'[(power_permissive == PowerPermissive.ALLOW || power_permissive == PowerPermissive.KEEP) && power_feedback == PowerFeedback.ON]',3,6,0,[0 480],1200);
arrow(ch,init,off,'[(power_permissive == PowerPermissive.ALLOW || power_permissive == PowerPermissive.KEEP) && power_feedback == PowerFeedback.OFF]',4,6,0,[760 0]);
arrow(ch,on,fault,'[power_feedback == PowerFeedback.FAULT]',1,3,9,[0 740]);
arrow(ch,on,off,'[power_permissive == PowerPermissive.STOP || operator_cmd == OperatorCmd.POWER_OFF]',2,9,3,[0 820]);
arrow(ch,off,on,'[operator_cmd == OperatorCmd.POWER_ON && power_permissive == PowerPermissive.ALLOW]',1,3,9,[0 740]);
arrow(ch,fault,on,'[operator_cmd == OperatorCmd.POWER_ON && power_permissive == PowerPermissive.ALLOW]',1,9,3,[0 820]);
tidyChart(ch);
set_param([m '/EvaPowerManager'],'Position',[300 50 700 450],'ContentPreviewEnabled','off');
% Model inports keep the interface order (power_permissive is port 1 for the
% root); each one is placed in front of its chart port.
% power_feedback is the only return channel of the power node.
raw={'power_permissive','Enum: PowerPermissive',3;'operator_cmd','Enum: OperatorCmd',1;'power_feedback','Enum: PowerFeedback',2};
for k=1:3
    in(m,raw{k,1},k,raw{k,2},[0 0 30 20]);
    align(m,raw{k,1},'EvaPowerManager',raw{k,3});
    name=raw{k,1}; if strcmp(name,'power_permissive'), name=''; end % named after branching
    wire(m,[raw{k,1} '/1'],sprintf('EvaPowerManager/%d',raw{k,3}),name);
end
% Command consents, combinational and outside the chart: evaluated at
% every sample from the current state, start-up included, with no entry copy
% in the generated code. POWER_ON acts in OFF and FAULT with the ALLOW
% permissive; POWER_OFF acts in ON and in INIT.
powerConsents(m);
outs={'power_enable_cmd','Enum: PowerEnableCmd','EvaPowerManager',1; ...
    'power_on_ready','boolean','PowerConsents',2; ...
    'power_off_ready','boolean','PowerConsents',1; ...
    'power_state','Enum: PowerState','EvaPowerManager',2};
for k=1:4
    out(m,outs{k,1},k,outs{k,2},[1250 0 1280 20]);
    alignOut(m,outs{k,1},outs{k,3},outs{k,4});
end
wire(m,'EvaPowerManager/1','power_enable_cmd/1','power_enable_cmd');
wire(m,'EvaPowerManager/2','power_state/1','');
wire(m,'PowerConsents/1','power_off_ready/1','power_off_ready');
wire(m,'PowerConsents/2','power_on_ready/1','power_on_ready');
% Branches into PowerConsents: power_state from the chart output, the
% permissive from its input line, both under the chart.
c=get_param([m '/PowerConsents'],'PortHandles');
y=get_param([m '/EvaPowerManager'],'PortHandles');
st=get_param(y.Outport(2),'Position'); in1=get_param(c.Inport(1),'Position');
route(m,[860 st(2); 860 in1(2); in1],''); % branch clear of the label (jc_0903)
pp=get_param(y.Inport(3),'Position'); in2=get_param(c.Inport(2),'Position');
route(m,[150 pp(2); 150 in2(2); in2],'');
% Name branched lines only after branching (MAB db_0097).
set_param(get_param(y.Outport(2),'Line'),'Name','power_state');
r=get_param([m '/power_permissive'],'PortHandles'); set_param(get_param(r.Outport,'Line'),'Name','power_permissive');
describe(m,'power_permissive (PowerPermissive WAIT/ALLOW/KEEP/STOP) from Safety, operator_cmd (OperatorCmd, POWER_ON/POWER_OFF only), power_feedback (PowerFeedback NONE/OFF/ON/FAULT) from the power node.', ...
    'INIT / OFF / ON / FAULT, INIT at start-up. INIT waits for the Safety and a known feedback and adopts a line already on with ALLOW or KEEP (POWER_ON has no effect there); FAULT and OFF never enable by themselves; POWER_ON with ALLOW is the only way from OFF or FAULT to ON; KEEP holds; STOP switches off. PowerConsents derives the command consents.', ...
    'power_enable_cmd (PowerEnableCmd NONE/OFF/ON, command of the power node, not measured voltage; NONE in INIT), power_on_ready, power_off_ready, power_state (PowerState).',[0 700]);
set_param(m,'Description','EVA Power Manager: four-state 12 V branch logic and its command consents.');
propagate(m); set_param(m,'ZoomFactor','100');
end

function powerConsents(m)
q=[m '/PowerConsents'];
add_block('simulink/Ports & Subsystems/Subsystem',q,'Position',[900 520 1040 640]);
b=find_system(q,'SearchDepth',1,'Type','block');
for k=1:numel(b), if ~strcmp(b{k},q), delete_block(b{k}); end, end
clearLines(q);
% power_off_ready = ON || INIT; power_on_ready = permissive == ALLOW && !(ON || INIT),
% that is ALLOW in OFF and FAULT: NotOnNorInit negates the power_off_ready line.
% Relational operators with the logical output type of the configuration
% (na_0002, jc_0651) and the code on the lower input (jc_0131). Each code
% constant sits after the power_state branch, with room for its line label
% (na_0008), so no line crosses another (jc_0903); ports are placed in front of their
% sources, so no line bends. Columns left to right (db_0141).
in(q,'power_state',1,'Enum: PowerState',[0 128 30 142]);
in(q,'power_permissive',2,'Enum: PowerPermissive',[0 363 30 377]);
% Enumeration literals: the codes are defined once, in models/types.
constant(q,'StateInit','PowerState.INIT','Enum: PowerState',[240 75 300 95]);
constant(q,'StateOn','PowerState.ON','Enum: PowerState',[240 155 300 175]);
constant(q,'PermissiveAllow','PowerPermissive.ALLOW','Enum: PowerPermissive',[240 390 300 410]);
relational(q,'IsInit',[430 40 470 100]);
relational(q,'IsOn',[430 120 470 180]);
relational(q,'IsAllow',[430 355 470 415]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[q '/OffAllowed'], ...
    'Operator','OR','Inputs','2','OutDataTypeStr','boolean','Position',[600 30 640 190]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[q '/NotOnNorInit'], ...
    'Operator','NOT','OutDataTypeStr','boolean','Position',[840 245 880 285]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[q '/OnAllowed'], ...
    'Operator','AND','Inputs','2','OutDataTypeStr','boolean','Position',[1040 205 1080 445]);
out(q,'power_off_ready',1,'boolean',[1180 103 1210 117]);
out(q,'power_on_ready',2,'boolean',[1180 318 1210 332]);
alignOut(q,'power_off_ready','OffAllowed',1);
alignOut(q,'power_on_ready','OnAllowed',1);
% Inport signals keep the names of the parent lines (na_0009, jc_0009).
for k={'power_state','power_permissive'}
    h=get_param([q '/' k{1}],'PortHandles'); set_param(h.Outport,'ShowPropagatedSignals','on');
end
wire(q,'power_state/1','IsOn/1','');
wire(q,'StateOn/1','IsOn/2','state_on');
wire(q,'StateInit/1','IsInit/2','state_init');
% power_state also feeds IsInit: a branch up from its line, right of its
% propagated label and left of the code constants.
s=get_param([q '/power_state'],'PortHandles'); so=get_param(s.Outport,'Position');
ii=get_param([q '/IsInit'],'PortHandles'); iin=get_param(ii.Inport(1),'Position');
route(q,[so(1)+170 so(2); so(1)+170 iin(2); iin],'');
wire(q,'IsInit/1','OffAllowed/1','is_init');
wire(q,'IsOn/1','OffAllowed/2','is_on');
wire(q,'OffAllowed/1','power_off_ready/1','');
f=get_param([q '/OffAllowed'],'PortHandles'); fo=get_param(f.Outport,'Position');
n=get_param([q '/NotOnNorInit'],'PortHandles'); ni=get_param(n.Inport,'Position');
route(q,[fo(1)+150 fo(2); fo(1)+150 ni(2); ni],''); % branch clear of the label (jc_0903)
wire(q,'NotOnNorInit/1','OnAllowed/1','not_on_nor_init');
wire(q,'power_permissive/1','IsAllow/1','');
wire(q,'PermissiveAllow/1','IsAllow/2','permissive_allow');
wire(q,'IsAllow/1','OnAllowed/2','is_allow');
wire(q,'OnAllowed/1','power_on_ready/1','power_on_ready');
% Named after branching (db_0097).
set_param(get_param(f.Outport,'Line'),'Name','power_off_ready');
set_param(q,'Position',[900 520 1040 640]);
set_param(q,'ContentPreviewEnabled','off','ZoomFactor','100');
describe(q,'power_state (current sample) and power_permissive (WAIT/ALLOW/KEEP/STOP).', ...
    'Combinational consents of the 12 V commands: POWER_OFF acts in ON and INIT; POWER_ON acts in OFF and FAULT with the ALLOW permissive.', ...
    'power_off_ready, power_on_ready. No memory, timer or delay.',[0 520]);
end

function relational(q,name,position)
% Equality test with the logical output type of the configuration, as the
% logical blocks expect (na_0002), without a direct output type (jc_0651).
add_block('simulink/Logic and Bit Operations/Relational Operator',[q '/' name], ...
    'Operator','==','OutDataTypeStr','Inherit: Logical (see Configuration Parameters: Optimization)', ...
    'Position',position);
end

%% Composition --------------------------------------------------------------
function buildTop(m)
% Port order chosen so that the composition is planar (MAB jc_0903): the
% operator_cmd branch to the Power passes under the Safety block, the
% delayed feedback returns along the bottom and enters Safety port 4 from
% the far left, outside every other input line.
clearExcept(m,{});
w=get_param(m,'ModelWorkspace'); clear(w);
add_block('simulink/Ports & Subsystems/Model',[m '/SafetySupervisor'], ...
    'ModelName','eva_safety_supervisor','SimulationMode','Normal','Position',[0 100 400 500]);
add_block('simulink/Ports & Subsystems/Model',[m '/EvaPowerManager'], ...
    'ModelName','eva_power_manager','SimulationMode','Normal','Position',[700 550 1100 850]);
add_block('simulink/Discrete/Unit Delay',[m '/PowerState_z1'], ...
    'InitialCondition','PowerState.INIT','SampleTime','0.01','Position',[600 950 660 990], ...
    'Orientation','left','AttributesFormatString', ...
    sprintf('InitialCondition = %%<InitialCondition>\nSampleTime = %%<SampleTime>'));
% host_fault is a measured event, next to the leak.
raw={'health_status','uint16',-600,'SafetySupervisor',1; ...
    'leak_detected','boolean',-600,'SafetySupervisor',2; ...
    'host_fault','boolean',-600,'SafetySupervisor',3; ...
    'operator_cmd','Enum: OperatorCmd',-350,'SafetySupervisor',5; ...
    'power_feedback','Enum: PowerFeedback',-350,'EvaPowerManager',3};
for k=1:5
    in(m,raw{k,1},k,raw{k,2},[raw{k,3} 0 raw{k,3}+30 20]);
    align(m,raw{k,1},raw{k,4},raw{k,5});
    name=raw{k,1}; if strcmp(name,'operator_cmd'), name=''; end % named after branching
    wire(m,[raw{k,1} '/1'],sprintf('%s/%d',raw{k,4},raw{k,5}),name);
end
ready=readyNames();
outs=[{'safety_state','Enum: SafetyState','SafetySupervisor',1; ...
    'power_enable_cmd','Enum: PowerEnableCmd','EvaPowerManager',1;'power_state','Enum: PowerState','EvaPowerManager',4}; ...
    [ready',repmat({'boolean'},5,1),repmat({'SafetySupervisor'},5,1),num2cell((2:6)')]; ...
    {'power_on_ready','boolean','EvaPowerManager',2;'power_off_ready','boolean','EvaPowerManager',3}];
for k=1:size(outs,1)
    out(m,outs{k,1},k,outs{k,2},[1400 0 1430 20]);
    alignOut(m,outs{k,1},outs{k,3},outs{k,4});
    name=outs{k,1}; if strcmp(name,'power_state'), name=''; end % named after branching
    wire(m,sprintf('%s/%d',outs{k,3},outs{k,4}),[outs{k,1} '/1'],name);
end
wire(m,'SafetySupervisor/7','EvaPowerManager/1','power_permissive');
s=get_param([m '/SafetySupervisor'],'PortHandles'); p=get_param([m '/EvaPowerManager'],'PortHandles');
z=get_param([m '/PowerState_z1'],'PortHandles');
cmd=get_param(s.Inport(5),'Position'); pcmd=get_param(p.Inport(2),'Position');
route(m,[-250 cmd(2); -250 pcmd(2); pcmd],'');
fb=get_param(p.Outport(4),'Position'); zin=get_param(z.Inport,'Position'); zout=get_param(z.Outport,'Position');
route(m,[1250 fb(2); 1250 zin(2); zin],'');
s4=get_param(s.Inport(4),'Position');
route(m,[zout; -500 zout(2); -500 s4(2); s4],'');
describe(m,'health_status (freshness and link evidence), leak_detected, host_fault (measured events), operator_cmd, power_feedback (NONE/OFF/ON/FAULT from the power node).', ...
    'Safety drives Power directly (power_permissive WAIT/ALLOW/KEEP/STOP); only the Power state is delayed (Ts = 0.01 s, IC = PowerState.INIT).', ...
    'safety_state, power_enable_cmd (NONE/OFF/ON, executed by the power node), power_state and seven command consents. Both FSMs run in one ROS node.',[0 1080]);
set_param(m,'Description','EVA composition: Safety Supervisor and Power Manager.');
% Name branched lines only after branching: a name set earlier stays on the
% segment that becomes a branch, away from the origin (MAB db_0097).
c=get_param([m '/operator_cmd'],'PortHandles'); set_param(get_param(c.Outport,'Line'),'Name','operator_cmd');
set_param(get_param(p.Outport(4),'Line'),'Name','power_state');
set_param(m,'ZoomFactor','100');
end

function route(m,points,name)
% Explicit orthogonal line; a first point lying on an existing line makes a branch.
h=add_line(m,points);
if ~isempty(name), set_param(h,'Name',name); end
end

%% Stateflow helpers --------------------------------------------------------
function ch=chart(m,name)
ch=find(sfroot,'-isa','Stateflow.Chart','Path',[m '/' name]);
assert(numel(ch)==1,'EVA:Chart','Chart %s/%s not found',m,name);
end

function clearChart(ch)
removeAll(ch,'Stateflow.Transition');
removeAll(ch,'Stateflow.Junction');
removeAll(ch,'Stateflow.Function');
removeAll(ch,'Stateflow.EMFunction');
removeAll(ch,'Stateflow.Annotation');
% Deleting a parent reparents its children: remove states one at a time.
states=find(ch,'-isa','Stateflow.State');
while ~isempty(states), delete(states(end)); states=find(ch,'-isa','Stateflow.State'); end
removeAll(ch,'Stateflow.Data');
end

function removeAll(ch,cls)
% Element-wise delete: safe when find returns an empty result.
objects=find(ch,'-isa',cls);
for k=numel(objects):-1:1
    try %#ok<TRYNC> % a nested object may already be gone with its parent
        delete(objects(k));
    end
end
end

function configure(ch,description)
ch.ActionLanguage='C'; ch.Decomposition='EXCLUSIVE_OR';
ch.ChartUpdate='DISCRETE'; ch.SampleTime='0.01';
ch.EnableNonTerminalStates=false; ch.SaturateOnIntegerOverflow=false;
ch.Description=description;
end

function d=datum(ch,name,scope,type,port,value)
d=Stateflow.Data(ch); d.Name=name; d.Scope=scope; d.DataType=type;
d.Props.Array.Size='1';
if port>0, d.Port=port; end
if ~isempty(value), d.Props.InitialValue=value; end
end

function s=state(parent,name,position,entry,entryDuring,keyword)
% entry: actions on entry only; entryDuring: actions on entry and at every
% sample the state stays active (en, du), or only while it stays active when
% keyword is 'du'.
if nargin<5, entryDuring={}; end
if nargin<6, keyword='en, du'; end
s=Stateflow.State(parent); text=name;
if ~isempty(entry)
    text=sprintf('%s\nentry:',text);
    for k=1:numel(entry), text=sprintf('%s\n %s',text,entry{k}); end
end
if ~isempty(entryDuring)
    text=sprintf('%s\n%s:',text,keyword);
    for k=1:numel(entryDuring), text=sprintf('%s\n %s',text,entryDuring{k}); end
end
s.LabelString=text; s.Position=position; s.Decomposition='EXCLUSIVE_OR'; s.FontSize=12;
end

function j=junction(parent,point)
j=Stateflow.Junction(parent); j.Position.Center=point; j.Position.Radius=7;
end

function default(parent,destination,length)
t=Stateflow.Transition(parent); t.Destination=destination; t.DestinationOClock=0;
p=t.DestinationEndpoint;
if isa(destination,'Stateflow.Junction'), p=destination.Position.Center-[0 destination.Position.Radius]; end
t.SourceEndpoint=p-[0 length]; t.DestinationOClock=0; t.Midpoint=p-[0 length/2];
t.ExecutionOrder=1; t.FontSize=12;
sf('set',t.Id,'transition.src.intersection.direction',[0 0]);
end

function first=arrow(parent,source,destination,text,order,from,to,mid,at)
% Orthogonal routes use connective junctions only; the guard and the
% execution order stay on the first edge, continuation edges are unconditional.
% at (optional): coordinate of the source endpoint along its side, for two
% exits from the same side of a state (default: the middle of the side).
first=Stateflow.Transition(parent); first.Source=source; first.Destination=destination;
first.SourceOClock=from; first.DestinationOClock=to;
if isa(source,'Stateflow.State')
    p=source.Position; axis=2; if ismember(from,[0 6]), axis=1; end
    position=p(axis)+p(axis+2)/2; if nargin>8, position=at; end
    anchor(first,'Source',from,position);
end
if isa(destination,'Stateflow.State')
    p=destination.Position; axis=2; if ismember(to,[0 6]), axis=1; end
    anchor(first,'Destination',to,p(axis)+p(axis+2)/2);
end
s=first.SourceEndpoint; d=first.DestinationEndpoint;
vertical=ismember(from,[0 6]); targetVertical=ismember(to,[0 6]);
straight=false;
if vertical && targetVertical && from~=to
    [lo,hi]=overlap(source,destination,1);
    if lo<=hi
        value=(s(1)+d(1))/2; if ~isempty(mid) && mid(1)>0, value=mid(1); end
        value=max(lo,min(hi,value)); anchor(first,'Source',from,value); anchor(first,'Destination',to,value);
        straight=true;
    end
elseif ~vertical && ~targetVertical && from~=to
    [lo,hi]=overlap(source,destination,2);
    if lo<=hi
        value=(s(2)+d(2))/2; if ~isempty(mid) && mid(2)>0, value=mid(2); end
        value=max(lo,min(hi,value)); anchor(first,'Source',from,value); anchor(first,'Destination',to,value);
        straight=true;
    end
end
if straight
    first.Midpoint=(first.SourceEndpoint+first.DestinationEndpoint)/2;
    decorate(first,text,order); return
end
if ~vertical && targetVertical && ~isempty(mid) && mid(1)>0 && isa(destination,'Stateflow.State')
    p=destination.Position;
    anchor(first,'Destination',to,max(p(1)+15,min(p(1)+p(3)-15,mid(1))));
end
s=first.SourceEndpoint; d=first.DestinationEndpoint;
if vertical && targetVertical
    coordinate=min(s(2),d(2))-70; if from==6, coordinate=max(s(2),d(2))+70; end
    if ~isempty(mid), coordinate=mid(2); end
    corners=[s(1) coordinate; d(1) coordinate];
elseif ~vertical && ~targetVertical
    coordinate=min(s(1),d(1))-70; if from==3, coordinate=max(s(1),d(1))+70; end
    if ~isempty(mid), coordinate=mid(1); end
    corners=[coordinate s(2); coordinate d(2)];
elseif vertical
    corners=[s(1) d(2)];
else
    corners=[d(1) s(2)];
end
sourceClock=first.SourceOClock; destinationClock=first.DestinationOClock;
nodes=cell(1,size(corners,1)+2); nodes{1}=source; nodes{end}=destination;
for k=1:size(corners,1), nodes{k+1}=junction(parent,corners(k,:)); end
points=[s;corners;d];
for k=1:numel(nodes)-1
    t=first; if k>1, t=Stateflow.Transition(parent); end
    t.Source=nodes{k}; t.Destination=nodes{k+1};
    delta=points(k+1,:)-points(k,:);
    sourceSide=3; destinationSide=9;
    if abs(delta(1))<0.01
        sourceSide=6; destinationSide=0;
        if delta(2)<0, sourceSide=0; destinationSide=6; end
    elseif delta(1)<0, sourceSide=9; destinationSide=3;
    end
    if k==1, sourceSide=sourceClock; end
    if k==numel(nodes)-1, destinationSide=destinationClock; end
    t.SourceOClock=sourceSide; t.DestinationOClock=destinationSide;
    t.Midpoint=(t.SourceEndpoint+t.DestinationEndpoint)/2;
    if k==1, decorate(t,text,order); else, decorate(t,'',1); end
end
end

function tidyChart(ch)
% State geometry can shift endpoints by a few units after anchoring. Re-align
% every two-edge corner junction (MAB db_0129), then place every label at its
% origin again (jc_0770) and realign default transitions (jc_0531).
tr=find(ch,'-isa','Stateflow.Transition');
for pass=1:2
    for k=1:numel(tr)
        t=tr(k); if isempty(t.Source), continue; end
        a=t.SourceEndpoint; b=t.DestinationEndpoint;
        if abs(a(1)-b(1))<0.1 || abs(a(2)-b(2))<0.1, continue; end
        if isCorner(t.Destination,tr), j=t.Destination; ref=a;
        elseif isCorner(t.Source,tr), j=t.Source; ref=b;
        else, continue; end
        c=j.Position.Center;
        if abs(a(1)-b(1))<abs(a(2)-b(2)), c(1)=ref(1); else, c(2)=ref(2); end
        j.Position.Center=c;
    end
end
for k=1:numel(tr)
    t=tr(k); t.Midpoint=(t.SourceEndpoint+t.DestinationEndpoint)/2;
    if isempty(t.Source)
        d=t.DestinationEndpoint; t.SourceEndpoint=[d(1) d(2)-50];
        t.Midpoint=(t.SourceEndpoint+d)/2; t.LabelPosition=[t.SourceEndpoint 0 0];
    else
        decorate(t,t.LabelString,t.ExecutionOrder);
    end
end
end

function yes=isCorner(node,tr)
yes=false;
if ~isa(node,'Stateflow.Junction'), return; end
n=0; incoming=0;
for k=1:numel(tr)
    if isequal(tr(k).Source,node), n=n+1; end
    if isequal(tr(k).Destination,node), n=n+1; incoming=incoming+1; end
end
yes=(n==2 && incoming==1);
end

function [lo,hi]=overlap(source,destination,axis)
a=bounds(source,axis); b=bounds(destination,axis);
lo=max(a(1),b(1)); hi=min(a(2),b(2));
end

function values=bounds(node,axis)
if ~isa(node,'Stateflow.State')
    p=node.Position.Center; values=[p(axis) p(axis)];
else
    p=node.Position; values=[p(axis)+15 p(axis)+p(axis+2)-15];
end
end

function anchor(t,endpoint,clock,coordinate)
lo=clock-1.5; hi=clock+1.5; axis=2; increasing=true;
if ismember(clock,[0 6]), axis=1; end
if ismember(clock,[6 9]), increasing=false; end
if clock==0, lo=10.5; hi=13.5; end
for k=1:35
    mid=(lo+hi)/2; t.([endpoint 'OClock'])=mod(mid,12);
    point=t.([endpoint 'Endpoint']);
    if (point(axis)<coordinate)==increasing, lo=mid; else, hi=mid; end
end
end

function decorate(t,text,order)
t.LabelString=wrap(text); t.ExecutionOrder=order; t.FontSize=12;
if isempty(text), t.LabelPosition=[t.SourceEndpoint 0 0]; return; end
rows=splitlines(string(t.LabelString)); height=14*numel(rows)+6;
width=7*max(strlength(rows))+16;
s=t.SourceEndpoint; d=t.DestinationEndpoint;
if abs(s(2)-d(2))<0.01
    x=s(1)+10; if d(1)<s(1), x=s(1)-width-10; end
    y=s(2)-height-10; if y<0 || d(1)<s(1), y=s(2)+10; end
else
    x=s(1)+10; y=s(2)+10;
    if d(2)<s(2), y=s(2)-height-10; end
end
t.LabelPosition=[x y width height];
end

function text=wrap(text)
text=regexprep(text,'\.\.\.\s*',' ');
text=regexprep(text,'(\|\||&&)\s*',['$1 ...' newline ' ']);
end

%% Simulink helpers ---------------------------------------------------------
function parameter(w,name,value,type)
p=Simulink.Parameter; p.Value=cast(value,type); p.DataType=type;
p.Description=['Constant ' name]; w.assignin(name,p);
end

function clearExcept(m,keep)
clearLines(m);
b=find_system(m,'SearchDepth',1,'Type','block');
for k=1:numel(b)
    if ~strcmp(b{k},m) && ~ismember(get_param(b{k},'Name'),keep), delete_block(b{k}); end
end
end

function clearLines(m)
h=find_system(m,'FindAll','on','SearchDepth',1,'Type','line');
for k=1:numel(h), if ishandle(h(k)), delete_line(h(k)); end, end
end

function in(m,name,port,type,pos)
add_block('simulink/Sources/In1',[m '/' name],'Port',num2str(port),'OutDataTypeStr',type,'Position',pos);
% Enumerated data cannot be interpolated: external inputs (scenarios, SIL)
% are held between samples, as every input of the discrete models is.
if startsWith(type,'Enum:'), set_param([m '/' name],'Interpolate','off'); end
end

function out(m,name,port,type,pos)
add_block('simulink/Sinks/Out1',[m '/' name],'Port',num2str(port),'OutDataTypeStr',type,'Position',pos);
end

function constant(m,name,value,type,pos)
add_block('simulink/Sources/Constant',[m '/' name],'Value',value,'OutDataTypeStr',type,'Position',pos, ...
    'AttributesFormatString',sprintf('VectorParams1D = %%<VectorParams1D>\nSamplingMode = %%<SamplingMode>\nLockScale = %%<LockScale>\nSampleTime = %%<SampleTime>\nFramePeriod = %%<FramePeriod>'));
end

function align(m,block,target,port)
% Put an Inport at the height of the destination port: straight wires.
h=get_param([m '/' target],'PortHandles'); y=get_param(h.Inport(port),'Position');
p=get_param([m '/' block],'Position'); set_param([m '/' block],'Position',[p(1) y(2)-10 p(3) y(2)+10]);
end

function alignOut(m,block,source,port)
h=get_param([m '/' source],'PortHandles'); y=get_param(h.Outport(port),'Position');
p=get_param([m '/' block],'Position'); set_param([m '/' block],'Position',[p(1) y(2)-10 p(3) y(2)+10]);
end

function wire(m,source,destination,name)
h=add_line(m,source,destination,'autorouting','on');
if ~isempty(name), set_param(h,'Name',name); end
end

function propagate(m)
b=find_system(m,'SearchDepth',1,'BlockType','SubSystem');
for k=1:numel(b)
    if strcmp(b{k},m), continue; end
    p=get_param(b{k},'PortHandles');
    for h=p.Outport(:)', set_param(h,'ShowPropagatedSignals','on'); end
end
end

function describe(m,input,description,output,pos)
a=find_system(m,'FindAll','on','SearchDepth',1,'Type','annotation');
for k=1:numel(a), delete(a(k)); end
text=['Input: ' input newline 'Description: ' description newline 'Output: ' output];
a=Simulink.Annotation(m,text); a.Position=pos; a.FontSize=10; a.Tag='EVA_MODEL_DESCRIPTION';
end

function configureCodegen(m)
% Embedded Coder, C++ class interface, for the ROS 2 node on the Raspberry
% Pi 5 of the ROV (Linux ARM64, LP64). The target file goes first: changing it resets
% other code generation parameters. The same settings on all three models
% keep the model reference build consistent (top-model SIL builds them all).
set_param(m,'SystemTargetFile','ert.tlc');
set_param(m,'TargetLang','C++','CodeInterfacePackaging','C++ class', ...
    'TargetLangStandard','C++11 (ISO)', ...
    'ProdHWDeviceType','ARM Compatible->ARM 64-bit (LP64)','ProdEqTarget','on', ...
    'GenerateReport','on','LaunchReport','off');
% No error status in the real-time model: its accessors are never called,
% and would only be dead statements in the SIL code coverage. Identifiers up
% to 63 characters, so the generated names are never truncated.
set_param(m,'SuppressErrorStatus','on','MaxIdLength',63);
end

function restore(models,oldPath)
for k=numel(models):-1:1, if bdIsLoaded(models{k}), close_system(models{k},0); end, end
path(oldPath);
end
