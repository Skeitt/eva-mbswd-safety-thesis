classdef SafetyState < uint8
%SAFETYSTATE Vehicle mode decided by the Safety Supervisor (docs/FSM.md section 2).
%   Control authority is a fixed function of it: TELEOPERATED and DEGRADED
%   give it to the pilot, AUTONOMOUS to the autonomous executor, the others
%   to nobody.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        INIT(0)
        DISARMED(1)
        TELEOPERATED(2)
        DEGRADED(3)
        EMERGENCY(4)
        AUTONOMOUS(5)
    end
    methods (Static)
        function value = getDefaultValue()
            value = SafetyState.INIT;
        end
        function scope = getDataScope()
            % One generated definition, included by the models and by the wrapper.
            scope = 'Exported';
        end
        function file = getHeaderFile()
            file = 'eva_types.h';
        end
        function flag = addClassNameToEnumNames()
            % Literals such as OFF exist in several enumerations.
            flag = true;
        end
        function text = getDescription()
            text = 'Vehicle mode decided by the Safety Supervisor (docs/FSM.md section 2).';
        end
    end
end
