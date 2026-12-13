classdef PowerPermissive < uint8
%POWERPERMISSIVE Run permissive of the 12 V branch, from the Safety to the Power.
%   WAIT while the Safety is in INIT (no decision yet), ALLOW in NORMAL with
%   the core (switching on allowed), KEEP in NORMAL without the core (no
%   switching on, but a branch already on stays on: lost evidence does not cut
%   the 12 V), STOP in EMERGENCY (measured event). RUN would be the IEC
%   word, but run (like hold) is a MATLAB function (MAB jc_0900). KEEP has the
%   last code.
%   Shared by the three EVA models and exported to eva_types.h (uint8).
    enumeration
        WAIT(0)
        ALLOW(1)
        STOP(2)
        KEEP(3)
    end
    methods (Static)
        function value = getDefaultValue()
            value = PowerPermissive.WAIT;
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
            text = 'Run permissive of the 12 V branch, from the Safety to the Power.';
        end
    end
end
