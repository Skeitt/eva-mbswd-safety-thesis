function result=run_acceptance_objectives(model,directory)
%RUN_ACCEPTANCE_OBJECTIVES Native reachability requirements of the Safety Supervisor.
% INIT goals start with the 12 V off: the branch cannot be on in
% INIT, so in the composition an INIT goal with the branch on is unreachable.
% The Power starts in its own INIT; it reaches OFF during the Safety
% INIT only through POWER_OFF, so the INIT goals with the branch off stay
% reachable. The power feedback defaults to line on without fault.
% Predicates only on SUT I/O and delayed observations; no alternate FSM.
% Every Safety leaf has its own safety_state code, so previous code plus
% current inputs determine the step: each satisfied goal pins one transition.
% Control authority is not an output: it is a fixed function of safety_state.
% Coded inputs are enumerations (models/types): an undefined operator code
% cannot reach the model, the wrapper rejects it (docs/FSM.md section 2).
composed=strcmp(model,'eva_top');
% The leak and the host fault enter the root as measures and the Safety as
% failsafes.
expected={'health_status','failsafe_leak','failsafe_host','power_state','operator_cmd'};
leakKey='in_failsafe_leak'; hostKey='in_failsafe_host';
if composed
    expected={'health_status','leak_detected','host_fault','operator_cmd','power_feedback'};
    leakKey='in_leak_detected'; hostKey='in_host_fault';
end
NONE=0; ARM=1; DISARM=2; RESET=3; AUTONOMY=4; TAKEOVER=5; POWER_ON=6; POWER_OFF=7;
INIT=0; DISARMED=1; TELEOP=2; DEG=3; EMERG=4; AUTO=5;
OFF=0; ON=1; FAULT=2; POWER_INIT=3;
% power_enable_cmd, command of the power node: NONE (line left as it is, Power
% in INIT), OFF, ON.
EN_NONE=0; EN_OFF=1; EN_ON=2;
% power_feedback: NONE, line off, line on, qualified DC-DC fault.
NO_FEEDBACK=0; LINE_OFF=1; LINE_ON=2; DCDC_FAULT=3;
% Run permissive.
WAIT=0; ALLOW=1; STOP=2; KEEP=3;
% Health word: bit0 NUCLEO, bit1 PILOT, bit2 NAV, bit3 AUTONOMY, bit4 STATION.
CORE=1; MANUAL=3; MANUAL_NAV=7; FULL=31; NO_NAV=27; NO_NUCLEO=30; BAD_BIT=32;
% Full word without one bit, and without pilot and autonomy.
NO_PILOT=29; NO_AUTONOMY=23; NO_STATION=15; NO_PILOT_AUTONOMY=21;
goals=struct('name',{},'observations',{});

% Startup and INIT
add('startup_without_events_inits',first(0,NONE,0),expect(INIT,0));
add('startup_leak_emergency',first(0,NONE,1),expect(EMERG,0));
add('startup_host_fault_emergency',first(0,NONE,0,1),expect(EMERG,0));
add('init_waits_for_core',step(INIT,NO_NUCLEO,NONE,0,OFF),expect(INIT,NO_NUCLEO));
add('init_waits_for_valid_word',step(INIT,CORE+BAD_BIT,NONE,0,OFF),expect(INIT,CORE+BAD_BIT));
add('init_to_disarmed_with_core',step(INIT,CORE,NONE,0,OFF),expect(DISARMED,CORE));
add('init_ignores_arm',step(INIT,0,ARM,0,OFF),expect(INIT,0));
add('init_leak_emergency',step(INIT,FULL,NONE,1,OFF),expect(EMERG,FULL));
add('init_host_fault_emergency',step(INIT,FULL,NONE,0,OFF,LINE_ON,1),expect(EMERG,FULL));

% Measured events: leak and host fault lead to EMERGENCY from every state.
% Lost evidence (invalid or stale word, Nucleo) never does.
sources={DISARMED,'disarmed';TELEOP,'teleoperated';DEG,'degraded';AUTO,'autonomous'};
for k=1:size(sources,1)
    add(['leak_from_' sources{k,2}],step(sources{k,1},FULL,NONE,1,ON),expect(EMERG,FULL));
    add(['host_fault_from_' sources{k,2}],step(sources{k,1},FULL,NONE,0,ON,LINE_ON,1),expect(EMERG,FULL));
    add(['invalid_word_from_' sources{k,2}],step(sources{k,1},FULL+BAD_BIT,NONE,0,ON),expect(DISARMED,FULL+BAD_BIT));
end
add('nucleo_loss_teleoperated_disarms',step(TELEOP,NO_NUCLEO,NONE,0,ON),expect(DISARMED,NO_NUCLEO));
add('nucleo_loss_degraded_disarms',step(DEG,NO_NUCLEO,NONE,0,ON),expect(DISARMED,NO_NUCLEO));
add('nucleo_loss_autonomous_disarms',step(AUTO,FULL-1,NONE,0,ON),expect(DISARMED,FULL-1));
add('stale_word_teleoperated_disarms',step(TELEOP,0,NONE,0,ON),expect(DISARMED,0));
add('stale_word_autonomous_disarms',step(AUTO,0,NONE,0,ON),expect(DISARMED,0));
add('stale_word_disarmed_no_emergency',step(DISARMED,0,NONE,0,ON),expect(DISARMED,0));
add('leak_preempts_arm',step(DISARMED,FULL,ARM,1,ON),expect(EMERG,FULL));
add('host_fault_preempts_arm',step(DISARMED,FULL,ARM,0,ON,LINE_ON,1),expect(EMERG,FULL));
add('leak_preempts_disarm',step(TELEOP,FULL,DISARM,1,ON),expect(EMERG,FULL));
add('leak_preempts_takeover',step(AUTO,FULL,TAKEOVER,1,ON),expect(EMERG,FULL));
add('host_fault_preempts_nucleo_loss',step(TELEOP,NO_NUCLEO,NONE,0,ON,LINE_ON,1),expect(EMERG,NO_NUCLEO));

% Arming
add('arm_with_navigation',step(DISARMED,MANUAL_NAV,ARM,0,ON),expect(TELEOP,MANUAL_NAV));
add('arm_without_navigation_degraded',step(DISARMED,MANUAL,ARM,0,ON),expect(DEG,MANUAL));
add('arm_denied_without_pilot',step(DISARMED,CORE,ARM,0,ON),expect(DISARMED,CORE));
add('arm_denied_without_nucleo',step(DISARMED,NO_NUCLEO,ARM,0,ON),expect(DISARMED,NO_NUCLEO));
add('arm_denied_invalid_word',step(DISARMED,FULL+BAD_BIT,ARM,0,ON),expect(DISARMED,FULL+BAD_BIT));
add('arm_denied_power_off',step(DISARMED,FULL,ARM,0,OFF),expect(DISARMED,FULL));
add('arm_denied_power_fault',step(DISARMED,FULL,ARM,0,FAULT),expect(DISARMED,FULL));
add('none_does_not_arm',step(DISARMED,FULL,NONE,0,ON),expect(DISARMED,FULL));
add('autonomy_not_from_disarmed',step(DISARMED,FULL,AUTONOMY,0,ON),expect(DISARMED,FULL));
add('reset_ignored_disarmed',step(DISARMED,FULL,RESET,0,ON),expect(DISARMED,FULL));

% Degraded driving: navigation lost, pilot keeps control without assistances
add('navigation_loss_degrades',step(TELEOP,MANUAL,NONE,0,ON),expect(DEG,MANUAL));
add('degraded_holds',step(DEG,MANUAL,NONE,0,ON),expect(DEG,MANUAL));
add('navigation_recovery_returns',step(DEG,MANUAL_NAV,NONE,0,ON),expect(TELEOP,MANUAL_NAV));
add('autonomy_request_without_navigation',step(TELEOP,NO_NAV,AUTONOMY,0,ON),expect(DEG,NO_NAV));
add('degraded_ignores_autonomy',step(DEG,MANUAL,AUTONOMY,0,ON),expect(DEG,MANUAL));

% Leaving ARMED: every unplanned exit goes to DISARMED and needs a new ARM (ROS-28)
add('disarm_teleoperated',step(TELEOP,FULL,DISARM,0,ON),expect(DISARMED,FULL));
add('disarm_degraded',step(DEG,MANUAL,DISARM,0,ON),expect(DISARMED,MANUAL));
add('disarm_autonomous',step(AUTO,FULL,DISARM,0,ON),expect(DISARMED,FULL));
add('pilot_loss_teleoperated',step(TELEOP,CORE,NONE,0,ON),expect(DISARMED,CORE));
add('pilot_loss_degraded',step(DEG,CORE,NONE,0,ON),expect(DISARMED,CORE));
add('power_off_disarms',step(TELEOP,FULL,NONE,0,OFF),expect(DISARMED,FULL));
add('power_fault_disarms',step(AUTO,FULL,NONE,0,FAULT),expect(DISARMED,FULL));

% Autonomy
add('enter_autonomy',step(TELEOP,FULL,AUTONOMY,0,ON),expect(AUTO,FULL));
add('autonomy_denied_without_executor',step(TELEOP,NO_AUTONOMY,AUTONOMY,0,ON),expect(TELEOP,NO_AUTONOMY));
add('autonomy_holds',step(AUTO,FULL,NONE,0,ON),expect(AUTO,FULL));
add('executor_loss_disarms',step(AUTO,NO_AUTONOMY,NONE,0,ON),expect(DISARMED,NO_AUTONOMY));
add('navigation_loss_in_autonomy_disarms',step(AUTO,NO_NAV,NONE,0,ON),expect(DISARMED,NO_NAV));
add('takeover_with_navigation',step(AUTO,FULL,TAKEOVER,0,ON),expect(TELEOP,FULL));
add('takeover_without_navigation',step(AUTO,NO_NAV,TAKEOVER,0,ON),expect(DEG,NO_NAV));
add('takeover_preempts_executor_loss',step(AUTO,NO_AUTONOMY,TAKEOVER,0,ON),expect(TELEOP,NO_AUTONOMY));
add('takeover_ignored_teleoperated',step(TELEOP,FULL,TAKEOVER,0,ON),expect(TELEOP,FULL));
% The autonomous task does not need the pilot; TAKEOVER does.
add('pilot_loss_autonomous_continues',step(AUTO,NO_PILOT,NONE,0,ON),expect(AUTO,NO_PILOT));
add('takeover_denied_without_pilot',step(AUTO,NO_PILOT,TAKEOVER,0,ON),expect(AUTO,NO_PILOT));
add('executor_loss_without_pilot_disarms',step(AUTO,NO_PILOT_AUTONOMY,NONE,0,ON),expect(DISARMED,NO_PILOT_AUTONOMY));
add('nucleo_loss_autonomous_without_pilot',step(AUTO,NO_PILOT-1,NONE,0,ON),expect(DISARMED,NO_PILOT-1));
% The autonomous task needs the station; manual driving does not.
add('station_loss_autonomous_disarms',step(AUTO,NO_STATION,NONE,0,ON),expect(DISARMED,NO_STATION));
add('station_loss_teleoperated_continues',step(TELEOP,NO_STATION,NONE,0,ON),expect(TELEOP,NO_STATION));
add('autonomy_denied_without_station',step(TELEOP,NO_STATION,AUTONOMY,0,ON),expect(TELEOP,NO_STATION));
add('takeover_preempts_station_loss',step(AUTO,NO_STATION,TAKEOVER,0,ON),expect(TELEOP,NO_STATION));
add('arm_ignored_autonomous',step(AUTO,FULL,ARM,0,ON),expect(AUTO,FULL));
add('no_autonomy_restart_after_loss',step(DISARMED,FULL,AUTONOMY,0,ON),expect(DISARMED,FULL));

% EMERGENCY and RESET
add('emergency_latched',step(EMERG,FULL,NONE,0,OFF),expect(EMERG,FULL));
add('emergency_ignores_arm',step(EMERG,FULL,ARM,0,OFF),expect(EMERG,FULL));
add('reset_accepted_with_core_only',step(EMERG,CORE,RESET,0,OFF),expect(DISARMED,CORE));
add('reset_accepted_with_power_fault',step(EMERG,CORE,RESET,0,FAULT),expect(DISARMED,CORE));
add('reset_denied_with_leak',step(EMERG,FULL,RESET,1,OFF),expect(EMERG,FULL));
add('reset_denied_with_host_fault',step(EMERG,FULL,RESET,0,OFF,LINE_ON,1),expect(EMERG,FULL));
add('reset_denied_without_core',step(EMERG,NO_NUCLEO,RESET,0,OFF),expect(EMERG,NO_NUCLEO));
add('reset_denied_invalid_word',step(EMERG,CORE+BAD_BIT,RESET,0,OFF),expect(EMERG,CORE+BAD_BIT));

% Composition only: Safety/Power interplay through power_permissive and the delay
if composed
    % Normally-off branch: 12 V off at the first sample, before any POWER_ON.
    % The Power starts in INIT, command NONE: the node leaves the line.
    add('startup_power_init',first(FULL,NONE,0), ...
        [expect(INIT,FULL);{'out_power_state',POWER_INIT;'out_power_enable_cmd',EN_NONE}]);
    add('operator_power_on_disarmed',step(DISARMED,FULL,POWER_ON,0,OFF), ...
        [expect(DISARMED,FULL);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('reset_does_not_reenable_12v',step(EMERG,CORE,RESET,0,OFF), ...
        [expect(DISARMED,CORE);{'out_power_state',OFF}]);
    add('emergency_cuts_12v_same_sample',step(TELEOP,FULL,NONE,1,ON), ...
        [expect(EMERG,FULL);{'out_power_state',OFF}]);
    add('host_fault_cuts_12v_same_sample',step(TELEOP,FULL,NONE,0,ON,LINE_ON,1), ...
        [expect(EMERG,FULL);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('host_fault_disarmed_cuts_12v',step(DISARMED,FULL,NONE,0,ON,LINE_ON,1), ...
        [expect(EMERG,FULL);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('power_on_blocked_in_emergency',step(EMERG,FULL,POWER_ON,0,OFF), ...
        [expect(EMERG,FULL);{'out_power_state',OFF}]);
    add('dcdc_fault_trips_while_armed',step(TELEOP,FULL,NONE,0,ON,DCDC_FAULT), ...
        [expect(TELEOP,FULL);{'out_power_state',FAULT;'out_power_enable_cmd',EN_OFF}]);
    % The core is needed to switch on, not to stay on.
    add('power_on_ignored_in_init',step(INIT,0,POWER_ON,0,OFF), ...
        [expect(INIT,0);{'out_power_state',OFF}]);
    add('power_on_ignored_init_invalid_word',step(INIT,CORE+BAD_BIT,POWER_ON,0,OFF), ...
        [expect(INIT,CORE+BAD_BIT);{'out_power_state',OFF}]);
    add('power_on_with_core_arrival',step(INIT,FULL,POWER_ON,0,OFF), ...
        [expect(DISARMED,FULL);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('power_on_ignored_disarmed_without_core',step(DISARMED,NO_NUCLEO,POWER_ON,0,OFF), ...
        [expect(DISARMED,NO_NUCLEO);{'out_power_state',OFF}]);
    add('nucleo_loss_disarmed_keeps_12v',step(DISARMED,NO_NUCLEO,NONE,0,ON), ...
        [expect(DISARMED,NO_NUCLEO);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('nucleo_loss_armed_keeps_12v',step(TELEOP,NO_NUCLEO,NONE,0,ON), ...
        [expect(DISARMED,NO_NUCLEO);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('stale_word_armed_keeps_12v',step(AUTO,0,NONE,0,ON), ...
        [expect(DISARMED,0);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('invalid_word_armed_keeps_12v',step(TELEOP,FULL+BAD_BIT,NONE,0,ON), ...
        [expect(DISARMED,FULL+BAD_BIT);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('power_on_ignored_invalid_word',step(DISARMED,FULL+BAD_BIT,POWER_ON,0,OFF), ...
        [expect(DISARMED,FULL+BAD_BIT);{'out_power_state',OFF}]);
    add('operator_off_without_core',step(DISARMED,0,POWER_OFF,0,ON), ...
        [expect(DISARMED,0);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('fault_retry_ignored_without_core',step(DISARMED,NO_NUCLEO,POWER_ON,0,FAULT), ...
        [expect(DISARMED,NO_NUCLEO);{'out_power_state',FAULT}]);
    add('operator_off_while_armed',step(TELEOP,FULL,POWER_OFF,0,ON), ...
        [expect(TELEOP,FULL);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    % Restart without switching off. The Power leaves INIT in the same
    % sample in which the Safety leaves INIT, with a known feedback.
    add('restart_adopts_line_on',step(INIT,FULL,NONE,0,POWER_INIT,LINE_ON), ...
        [expect(DISARMED,FULL);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
    add('restart_line_off',step(INIT,FULL,NONE,0,POWER_INIT,LINE_OFF), ...
        [expect(DISARMED,FULL);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('restart_waits_for_feedback',step(INIT,FULL,NONE,0,POWER_INIT,NO_FEEDBACK), ...
        [expect(DISARMED,FULL);{'out_power_state',POWER_INIT;'out_power_enable_cmd',EN_NONE}]);
    add('power_init_waits_for_safety',step(INIT,0,NONE,0,POWER_INIT,LINE_ON), ...
        [expect(INIT,0);{'out_power_state',POWER_INIT}]);
    add('power_on_ignored_without_feedback',step(DISARMED,FULL,POWER_ON,0,POWER_INIT,NO_FEEDBACK), ...
        [expect(DISARMED,FULL);{'out_power_state',POWER_INIT;'out_power_enable_cmd',EN_NONE}]);
    add('arm_denied_power_init',step(DISARMED,FULL,ARM,0,POWER_INIT,NO_FEEDBACK), ...
        [expect(DISARMED,FULL);{'out_power_state',POWER_INIT}]);
    add('leak_during_power_init',step(DISARMED,FULL,NONE,1,POWER_INIT,LINE_ON), ...
        [expect(EMERG,FULL);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('leak_at_restart',step(INIT,0,NONE,1,POWER_INIT,LINE_ON), ...
        [expect(EMERG,0);{'out_power_state',OFF;'out_power_enable_cmd',EN_OFF}]);
    add('power_init_adopts_line_on_without_core',step(DISARMED,NO_NUCLEO,NONE,0,POWER_INIT,LINE_ON), ...
        [expect(DISARMED,NO_NUCLEO);{'out_power_state',ON;'out_power_enable_cmd',EN_ON}]);
end
result=run_native_acceptance_goals(model,directory,expected,goals);

    function pairs=first(health,command,leak,host)
        if nargin<4, host=0; end
        pairs={'first_sample',1;'in_health_status',health; ...
            'in_operator_cmd',command;leakKey,leak;hostKey,host};
    end
    function pairs=step(previous,health,command,leak,power,feedback,host)
        if nargin<6, feedback=LINE_ON; end
        if nargin<7, host=0; end
        key='in_power_state'; if composed, key='prev_out_power_state'; end
        pairs={'first_sample',0;'prev_out_safety_state',previous; ...
            'in_health_status',health;'in_operator_cmd',command; ...
            leakKey,leak;hostKey,host;key,power};
        if composed, pairs(end+1,:)={'in_power_feedback',feedback}; end
    end
    function pairs=expect(state,health)
        % Run permissive of the 12 V branch, rewritten from
        % docs/FSM.md: WAIT in INIT, STOP in EMERGENCY, ALLOW in NORMAL with
        % the core present, KEEP in NORMAL without the core.
        if state==INIT, permissive=WAIT;
        elseif state==EMERG, permissive=STOP;
        elseif bitand(health,CORE)==CORE && bitand(health,65504)==0, permissive=ALLOW; % valid word
        else, permissive=KEEP; end
        pairs={'out_safety_state',state};
        if ~composed
            pairs(end+1,:)={'out_power_permissive',permissive};
        elseif permissive==WAIT || permissive==STOP
            % Without ALLOW or KEEP the 12 V command is never ON (NONE or OFF).
            pairs(end+1,:)={'out_power_enable_cmd~',EN_ON};
        end
    end
    function add(name,varargin)
        goals(end+1)=struct('name',name,'observations',{vertcat(varargin{:})});
    end
end
