function [board, release] = eva_pil_target(config)
%EVA_PIL_TARGET Raspberry Pi of EVA as a target framework board for PIL (session only).
%   The ROV board is a Raspberry Pi 5 (Cortex-A76); the names stay generic
%   because the language implementation (ARM 64-bit LP64) is what the code
%   depends on, and run_pil records the actual board model as evidence.
%   [board, release] = eva_pil_target(config) defines the board, registers
%   it for this MATLAB session and opens the SSH connection to it. Clearing
%   release closes the connection and removes every object again.
%
%   Why not the Raspberry Pi support package: its board does not support the
%   C++ class interface of the generated code and switches the device to
%   32-bit ARM Cortex-A and the language to C89, so it would test different
%   code. This board keeps the builder settings
%   (ARM 64-bit LP64, C++11, C++ class): the generated code is the same as in
%   SIL and in eva_ros2, apart from the hardware name in the header comment.
%
%   The PIL application is built with CMake on the board, over SSH, with the
%   board's own compiler, then started there; it talks to MATLAB over TCP
%   (rtiostream). SSH uses a key file only, never a password in a script.
%   Nothing is persisted: target.add without UserInstall.
%
%   config fields: host, user, sshPort, key, tcpPort (see run_pil, which
%   checks first that the board answers over SSH with that key).
arguments
    config (1,1) struct
end
names = struct('board', 'EVA Raspberry Pi (PIL)', ...
    'processor', 'EVA ARM64 Linux', ...
    'api', 'EVA rtiostream TCP', 'interface', 'EVA PIL TCP interface', ...
    'launcher', 'EVA PIL SSH launcher', 'toolchain', 'EVA PIL remote CMake', ...
    'channel', 'EVA PIL TCP channel', 'connection', 'EVA PIL connection');
removeExisting(names);

board = target.create('Board', 'Name', names.board);
processor = target.create('Processor', 'Name', names.processor);
% Same language implementation as ProdHWDeviceType in build_model.
processor.LanguageImplementations = target.get('LanguageImplementation', ...
    'ARM Compatible-ARM 64-bit (LP64)');
board.Processors = processor;

% PIL communication: rtiostream over TCP, the target side is the server.
api = target.create('APIImplementation', 'Name', names.api);
api.API = target.get('API', 'rtiostream');
api.BuildDependencies = target.create('BuildDependencies');
% Absolute path, not $(MATLABROOT): the remote build copies MATLAB files given
% by absolute path to the board, while the macro expands to nothing there.
api.BuildDependencies.SourceFiles = {fullfile(matlabroot, 'toolbox', 'coder', ...
    'rtiostream', 'src', 'rtiostreamtcpip', 'rtiostream_tcpip.c')};
api.MainFunction = target.create('MainFunction', 'Name', 'EVA rtiostream TCP main');
api.MainFunction.Arguments = {'-blocking', '1', '-port', '$(CONNECTION.CommunicationChannel.Port)'};
interface = target.create('CommunicationInterface', 'Name', names.interface, ...
    'Channel', 'TCPChannel', 'APIImplementations', api);
board.CommunicationInterfaces = interface;

% The PIL application runs on the board, started over SSH.
launcher = target.create('HostProcessExecutionTool', 'Name', names.launcher);
launcher.StartCommand.String = '$(EXE)';
launcher.RunsOn = target.ExecutionContext.SSH;
board.Tools.ExecutionTools = launcher;

% Built on the board with CMake and its GCC: the compiler of the ROV.
toolchain = target.create('Toolchain', 'Name', names.toolchain);
toolchain.Builder = target.create('CMakeBuilder');
toolchain.Builder.Generator = 'Unix Makefiles';
toolchain.RunsOn = target.ExecutionContext.SSH;
toolchain.SupportedHardware = target.create('HardwareComponentSupport', 'Component', board);

channel = target.create('TCPChannel', 'Name', names.channel, ...
    'IPAddress', config.host, 'Port', num2str(config.tcpPort));
connection = target.create('TargetConnection', 'Name', names.connection, ...
    'CommunicationChannel', channel, 'Target', board);
target.add([connection, toolchain], 'SuppressOutput', true);
release = onCleanup(@() releaseTarget(names));

target.connection.open(names.board, 'IPAddress', config.host, 'Port', config.sshPort, ...
    'Username', config.user, 'IdentityFilePath', config.key);
end

function removeExisting(names)
% A previous run in the same session may have left the objects behind.
existing = [target.get('TargetConnection', names.connection), ...
    target.get('Toolchain', names.toolchain)];
if ~isempty(existing)
    target.remove(existing, 'IncludeAssociations', true, 'SuppressOutput', true);
end
end

function releaseTarget(names)
try
    target.connection.close(names.board);
catch
    % Never opened: nothing to close.
end
removeExisting(names);
end
