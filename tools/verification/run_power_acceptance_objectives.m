function result=run_power_acceptance_objectives(model,directory)
%RUN_POWER_ACCEPTANCE_OBJECTIVES Power Manager requirements.
% Native reachability predicates observe SUT I/O, not a reference FSM.
% power_permissive is the Safety run permissive: WAIT while
% the Safety starts, ALLOW to switch on and to stay on, KEEP to stay as it is
% (no switching on, no switching off), STOP to switch off.
% power_feedback is the only return channel of the power node: NONE,
% OFF (line low), ON (line high, no fault), FAULT (qualified DC-DC fault).
OFF=0; ON=1; FAULT=2; INIT=3; POWER_ON=6; POWER_OFF=7;
WAIT=0; ALLOW=1; STOP=2; KEEP=3;
NONE=0; LINE_OFF=1; LINE_ON=2; DCDC_FAULT=3;
% power_enable_cmd: NONE in INIT (line left as it is), ON in ON, OFF otherwise.
EN_NONE=0; EN_OFF=1; EN_ON=2;
% Coded inputs are enumerations (models/types): an undefined operator code
% cannot reach the model, the wrapper rejects it (docs/FSM.md section 2).
goals=struct('name',{},'observations',{});
% INIT at the first sample whatever the inputs: the model has not decided yet.
initial('startup_init',WAIT,0,NONE,INIT);
initial('startup_init_with_run_and_line_on',ALLOW,0,LINE_ON,INIT);
initial('startup_power_on_acts_next_sample',ALLOW,POWER_ON,NONE,INIT);
% INIT: waits for the Safety and a known feedback; adopts a line on.
add('init_waits_for_safety',INIT,WAIT,0,LINE_ON,INIT);
add('init_waits_for_feedback',INIT,ALLOW,0,NONE,INIT);
add('init_adopts_line_on',INIT,ALLOW,0,LINE_ON,ON);
add('init_line_off',INIT,ALLOW,0,LINE_OFF,OFF);
% KEEP (Safety without the core) has decided too: the line is adopted.
add('init_adopts_line_on_with_keep',INIT,KEEP,0,LINE_ON,ON);
add('init_line_off_with_keep',INIT,KEEP,0,LINE_OFF,OFF);
add('init_power_on_ignored_with_keep',INIT,KEEP,POWER_ON,NONE,INIT);
add('init_stop_switches_off',INIT,STOP,0,LINE_ON,OFF);
add('init_stop_without_feedback',INIT,STOP,0,NONE,OFF);
add('init_feedback_fault',INIT,ALLOW,0,DCDC_FAULT,FAULT);
add('init_fault_while_waiting',INIT,WAIT,0,DCDC_FAULT,FAULT);
add('init_fault_preempts_stop',INIT,STOP,0,DCDC_FAULT,FAULT);
add('init_fault_preempts_operator_off',INIT,ALLOW,POWER_OFF,DCDC_FAULT,FAULT);
% POWER_ON has no effect in INIT: the line state is
% unknown until the power node reports it.
add('init_power_on_ignored_without_feedback',INIT,ALLOW,POWER_ON,NONE,INIT);
add('init_power_on_ignored_line_off',INIT,ALLOW,POWER_ON,LINE_OFF,OFF);
add('init_power_on_ignored_while_waiting',INIT,WAIT,POWER_ON,NONE,INIT);
add('init_operator_off_while_waiting',INIT,WAIT,POWER_OFF,NONE,OFF);
add('init_operator_off_preempts_adoption',INIT,ALLOW,POWER_OFF,LINE_ON,OFF);
% ON, OFF and FAULT with the run permissive.
add('on_holds',ON,ALLOW,0,LINE_ON,ON);
add('on_holds_without_feedback',ON,ALLOW,0,NONE,ON);
add('on_holds_with_wait',ON,WAIT,0,LINE_ON,ON);
add('on_ignores_power_on',ON,ALLOW,POWER_ON,LINE_ON,ON);
add('on_dcdc_fault_trips',ON,ALLOW,0,DCDC_FAULT,FAULT);
add('on_stop_switches_off',ON,STOP,0,LINE_ON,OFF);
add('on_operator_off',ON,ALLOW,POWER_OFF,LINE_ON,OFF);
add('dcdc_fault_preempts_stop',ON,STOP,0,DCDC_FAULT,FAULT);
% KEEP holds the branch on; only the operator or a DC-DC fault change it.
add('on_holds_with_keep',ON,KEEP,0,LINE_ON,ON);
add('on_operator_off_with_keep',ON,KEEP,POWER_OFF,LINE_ON,OFF);
add('on_dcdc_fault_trips_with_keep',ON,KEEP,0,DCDC_FAULT,FAULT);
add('off_power_on_ignored_with_keep',OFF,KEEP,POWER_ON,LINE_OFF,OFF);
add('fault_retry_ignored_with_keep',FAULT,KEEP,POWER_ON,LINE_OFF,FAULT);
add('off_holds',OFF,ALLOW,0,LINE_OFF,OFF);
add('off_holds_with_stop',OFF,STOP,0,LINE_OFF,OFF);
add('off_ignores_line_on',OFF,ALLOW,0,LINE_ON,OFF);
add('off_operator_on',OFF,ALLOW,POWER_ON,LINE_OFF,ON);
add('off_power_on_needs_run',OFF,STOP,POWER_ON,LINE_OFF,OFF);
add('off_power_on_ignored_with_wait',OFF,WAIT,POWER_ON,LINE_OFF,OFF);
add('off_ignores_dcdc_fault',OFF,ALLOW,0,DCDC_FAULT,OFF);
add('fault_latched',FAULT,ALLOW,0,LINE_OFF,FAULT);
add('fault_ignores_line_on',FAULT,ALLOW,0,LINE_ON,FAULT);
add('fault_holds_with_stop',FAULT,STOP,0,LINE_OFF,FAULT);
add('fault_ignores_operator_off',FAULT,ALLOW,POWER_OFF,LINE_OFF,FAULT);
add('fault_operator_retry',FAULT,ALLOW,POWER_ON,LINE_OFF,ON);
% Operator retry is accepted even if the fault is still reported: no deadlock
% when the monitor cannot clear it while the branch is disabled. A persisting
% fault trips again on the next sample (one retry per operator command).
add('fault_retry_with_fault_still_reported',FAULT,ALLOW,POWER_ON,DCDC_FAULT,ON);
add('fault_retry_needs_run',FAULT,STOP,POWER_ON,LINE_OFF,FAULT);
result=run_native_acceptance_goals(model,directory,{'power_permissive','operator_cmd','power_feedback'},goals);
    function add(name,previous,permissive,operator,feedback,current)
        pairs={'first_sample',0;'prev_out_power_state',previous;'in_power_permissive',permissive; ...
            'in_operator_cmd',operator;'in_power_feedback',feedback; ...
            'out_power_state',current;'out_power_enable_cmd',command(current)};
        goals(end+1)=struct('name',name,'observations',{pairs});
    end
    function value=command(state)
        % Command of the power node for each Power state (P11).
        value=EN_OFF;
        if state==INIT, value=EN_NONE; elseif state==ON, value=EN_ON; end
    end
    function initial(name,permissive,operator,feedback,current)
        pairs={'first_sample',1;'in_power_permissive',permissive;'in_operator_cmd',operator; ...
            'in_power_feedback',feedback;'out_power_state',current; ...
            'out_power_enable_cmd',command(current)};
        goals(end+1)=struct('name',name,'observations',{pairs});
    end
end
