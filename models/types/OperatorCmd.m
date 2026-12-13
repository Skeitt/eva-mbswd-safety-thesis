classdef OperatorCmd < uint8
%OPERATORCMD Operator command of one sample (docs/FSM.md section 2).
%   One enumeration for every command makes simultaneous requests impossible
%   by construction. The wrapper turns each accepted request into exactly one
%   sample and rejects undefined codes before the model.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        NONE(0)
        ARM(1)
        DISARM(2)
        RESET(3)
        AUTONOMY(4)
        TAKEOVER(5)
        POWER_ON(6)
        POWER_OFF(7)
    end
    methods (Static)
        function value = getDefaultValue()
            value = OperatorCmd.NONE;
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
            text = 'Operator command of one sample (docs/FSM.md section 2).';
        end
    end
end
