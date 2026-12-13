function sources = type_sources(root)
%TYPE_SOURCES Enumeration classes of models/types, as source entries of a run.
%   The enumerations are part of the design: they define every code of the
%   model interfaces and go into the generated eva_types.h. A run records and
%   checks their SHA-256 together with the .slx files.
files = dir(fullfile(root, 'models', 'types', '*.m'));
sources = repmat(struct('model', '', 'file', '', 'sha256', ''), numel(files), 1);
for k = 1:numel(files)
    [~, name] = fileparts(files(k).name);
    file = fullfile(files(k).folder, files(k).name);
    sources(k) = struct('model', name, 'file', file, 'sha256', hash(file));
end
end

function value = hash(file)
fid = fopen(file, 'rb'); assert(fid >= 0, 'Cannot read %s', file);
cleanup = onCleanup(@() fclose(fid));
bytes = fread(fid, Inf, '*uint8');
digest = java.security.MessageDigest.getInstance('SHA-256'); digest.update(bytes);
value = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', 1, []));
end
