function report = strict94(root, dest)
% 全仓 105 个原生 Simulink 模型编译态严审（零禁用块、零总线、零矩阵增益、零非标量端口）。
if nargin < 1, root = fileparts(fileparts(mfilename('fullpath'))); end
if nargin < 2, dest = fullfile(root, 'tests'); end

report = audit_wa_unified_strict(root, '');
[~, ix] = sort({report.models.name});
report.models = report.models(ix);
report = write_rep(report, fullfile(dest, 'strictAll94.json'));

sub = report;
sub.models = report.models(startsWith({report.models.name}, 'WA94_'));
assert(numel(sub.models) == 5, 'Expected 5 WA94 models, got %d', numel(sub.models));
sub = write_rep(sub, fullfile(dest, 'strict94.json'));

assert(report.count == 105, 'Expected 105 total SLX models, got %d', report.count);
assert(report.forbidden == 0 && report.matrix_gains == 0 && report.non_scalar == 0);
fprintf('STRICT94 PASS: %d/105 total SLX (%d blocks / %d ports), 5 WA94 SLX (%d blocks / %d ports), 0 violations\n', ...
    report.count, report.blocks, report.ports, sub.blocks, sub.ports);

    function z = write_rep(z, fn)
        z.count  = numel(z.models);
        z.blocks = sum([z.models.blocks]);
        z.ports  = sum([z.models.ports]);
        f = fopen(fn, 'w', 'n', 'UTF-8'); assert(f >= 0);
        cl = onCleanup(@()fclose(f)); %#ok<NASGU>
        fprintf(f, '%s\n', jsonencode(z, 'PrettyPrint', true));
    end
end
