function result = run_pil(hierarchy, directory, sldvDataFile)
%RUN_PIL Back-to-back MIL vs top-model PIL on the Raspberry Pi of EVA.
%   Same stimuli and comparison as run_sil (see run_xil), but the generated
%   code is compiled by the board's GCC and executed on the board's processor
%   (eva_pil_target). No code coverage: the remote build does not support
%   instrumentation, and the code is the one covered in SIL. The board is set
%   in memory on every model of the hierarchy and the configuration is
%   restored afterwards; the model files are never saved.
%
%   The target comes from the environment, so no address or credential is in
%   the repository:
%     EVA_PIL_HOST      address of the board (required; unset = not_configured)
%     EVA_PIL_USER      SSH user (default pi)
%     EVA_PIL_SSH_PORT  SSH port (default 22)
%     EVA_PIL_KEY       SSH private key without passphrase (default ~/.ssh/eva_pil)
%     EVA_PIL_TCP_PORT  PIL TCP port on the board (default 17725)
%     EVA_PIL_KNOWN_HOSTS  known_hosts file of the preflight (default ~/.ssh/known_hosts)
config = pilConfig();
if isempty(config.host)
    result = struct('status', 'not_configured', ...
        'reason', 'EVA_PIL_HOST is not set: no PIL target for this run');
    fprintf('PIL not_configured - set EVA_PIL_HOST to run the PIL on the board\n');
    return;
end
% Preflight with the system ssh: an unreachable board or a refused key is a
% clear stage failure, while the SSH client of target.connection.open ends
% MATLAB with a C++ exception in that case (seen in R2025b batch mode).
remote = describeRemote(config);
assert(remote.status == 0, 'EVA:PilUnreachable', 'PIL target %s@%s:%d not reachable with key %s: %s', ...
    config.user, config.host, config.sshPort, config.key, remote.output);
% A PIL application left by a failed simulation keeps listening on the TCP
% port and blocks the next one: stop it before the run and after it.
stopLeftovers(config);
cleanup = onCleanup(@() stopLeftovers(config)); % cleared at return
[board, release] = eva_pil_target(config); %#ok<ASGLU> cleared at return
restore = useBoard(hierarchy.models, board.Name); %#ok<NASGU> cleared at return
result = run_xil(hierarchy, directory, sldvDataFile, 'pil');
result.target = struct('board', board.Name, 'host', config.host, 'user', config.user, ...
    'sshPort', config.sshPort, 'tcpPort', config.tcpPort, 'remote', remote);
writeJson(fullfile(directory, 'results.json'), result);
save(fullfile(directory, 'results.mat'), 'result');
end

function config = pilConfig()
config = struct('host', getenv('EVA_PIL_HOST'), 'user', envOr('EVA_PIL_USER', 'pi'), ...
    'sshPort', str2double(envOr('EVA_PIL_SSH_PORT', '22')), ...
    'key', envOr('EVA_PIL_KEY', fullfile(getenv('HOME'), '.ssh', 'eva_pil')), ...
    'tcpPort', str2double(envOr('EVA_PIL_TCP_PORT', '17725')), ...
    'knownHosts', envOr('EVA_PIL_KNOWN_HOSTS', fullfile(getenv('HOME'), '.ssh', 'known_hosts')));
if isempty(config.host), return; end
assert(isfile(config.key), 'EVA:PilKey', 'SSH key %s not found (EVA_PIL_KEY)', config.key);
assert(config.sshPort > 0 && config.tcpPort > 0, 'EVA:PilPort', 'Invalid EVA_PIL ports');
end

function value = envOr(name, default)
value = getenv(name);
if isempty(value), value = default; end
end

function restore = useBoard(models, boardName)
% Changing the board resets other code generation parameters, so the whole
% active configuration set is kept and put back, not only HardwareBoard.
backups = cell(size(models));
for k = 1:numel(models)
    backups{k} = copy(getActiveConfigSet(models{k}));
    set_param(models{k}, 'HardwareBoard', boardName);
end
restore = onCleanup(@() restoreConfig(models, backups));
end

function restoreConfig(models, backups)
for k = 1:numel(models)
    model = models{k};
    if ~bdIsLoaded(model), continue; end
    changed = getActiveConfigSet(model); name = changed.Name;
    backups{k}.Name = [name '_eva_pil_backup'];
    attachConfigSet(model, backups{k}, true);
    setActiveConfigSet(model, backups{k}.Name);
    detachConfigSet(model, name);
    backups{k}.Name = name;
    set_param(model, 'Dirty', 'off');
end
end

function remote = describeRemote(config)
% Evidence of what ran the code: board model, kernel, OS and compiler.
command = sprintf(['ssh -i "%s" -p %d -o BatchMode=yes -o ConnectTimeout=10 ' ...
    '-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="%s" ' ...
    '%s@%s ''tr -d "\\000" < /proc/device-tree/model; echo; uname -srm; . /etc/os-release && echo "$PRETTY_NAME"; gcc --version | head -n 1; ' ...
    'cmake --version | head -n 1'''], config.key, config.sshPort, config.knownHosts, ...
    config.user, config.host);
[status, output] = system(command);
remote = struct('status', status, 'output', strtrim(output));
end

function stopLeftovers(config)
% The [e] keeps the pattern from matching the remote shell running pkill.
command = sprintf(['ssh -i "%s" -p %d -o BatchMode=yes -o ConnectTimeout=10 ' ...
    '-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="%s" ' ...
    '%s@%s ''pkill -f "[e]va_top -blocking 1 -port %d"; true'''], config.key, config.sshPort, ...
    config.knownHosts, config.user, config.host, config.tcpPort);
system(command);
end

function writeJson(file, value)
fid = fopen(file, 'w'); assert(fid >= 0, 'Cannot write %s', file);
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', jsonencode(value, PrettyPrint=true));
end
