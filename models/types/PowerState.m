classdef PowerState < uint8
%POWERSTATE State of the 12 V branch decided by the Power Manager (docs/FSM.md section 5).
%   INIT: no decision yet; OFF and FAULT: branch disabled, FAULT for a
%   DC-DC fault; ON: branch enabled.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        OFF(0)
        ON(1)
        FAULT(2)
        INIT(3)
    end
    methods (Static)
        function value = getDefaultValue()
            value = PowerState.INIT;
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
            text = 'State of the 12 V branch decided by the Power Manager (docs/FSM.md section 5).';
        end
    end
end
