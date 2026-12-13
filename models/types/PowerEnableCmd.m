classdef PowerEnableCmd < uint8
%POWERENABLECMD Command of the 12 V enable line, from the Power to the power node.
%   NONE: no command, the power node leaves the line as it is (Power in INIT);
%   OFF: write the line low; ON: write the line high. It is a logical
%   request, not a measured voltage. NONE, OFF and ON share their
%   names and codes with PowerFeedback.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        NONE(0)
        OFF(1)
        ON(2)
    end
    methods (Static)
        function value = getDefaultValue()
            value = PowerEnableCmd.NONE;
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
            text = 'Command of the 12 V enable line, from the Power to the power node.';
        end
    end
end
