classdef PowerFeedback < uint8
%POWERFEEDBACK Only return channel of the power node.
%   NONE: no message, stale message or unknown line; OFF: line written low;
%   ON: line written high, no qualified fault; FAULT: qualified critical
%   fault of at least one DC-DC module.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        NONE(0)
        OFF(1)
        ON(2)
        FAULT(3)
    end
    methods (Static)
        function value = getDefaultValue()
            value = PowerFeedback.NONE;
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
            text = 'Only return channel of the power node.';
        end
    end
end
