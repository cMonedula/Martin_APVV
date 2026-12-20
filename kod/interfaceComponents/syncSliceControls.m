function [sliceView, bounds, app] = syncSliceControls(app, volumeData, mode)
%SYNCSLICECONTROLS Zosuladi ovladace polohy ortogonalnych rezov a hrubky vrstvy.
%   mode: "sync"  - aktualizuje limity podla zjednoteneho rozsahu modelov (pri zmene
%                   rozsahu alebo novom modeli vycentruje polohy rezov)
%         "read"  - precita aktualny stav z UI bez centrovania poloh
%         "reset" - vypne vsetky tri osi, nastavi hrubku na 0 a vycentruje polohy

    arguments
        app
        volumeData = struct()
        mode (1,1) string = "sync"
    end

    mode = lower(strtrim(mode));

    bounds = computeUnionBounds(app, volumeData);

    prev = readStoredSliceView(app);

    if isempty(bounds)
        sliceView = struct( ...
            'xOn', false, 'yOn', false, 'zOn', false, ...
            'xPos', 0, 'yPos', 0, 'zPos', 0, ...
            'thickness', 0, 'anyOn', false);
        app = setSliceControlsEnable(app, "off");
        app = storeSliceView(app, sliceView);
        return;
    end

    app = setSliceControlsEnable(app, "on");

    xLim = bounds.xLim;
    yLim = bounds.yLim;
    zLim = bounds.zLim;
    xSpan = xLim(2) - xLim(1);
    ySpan = yLim(2) - yLim(1);
    zSpan = zLim(2) - zLim(1);
    maxSpan = max([xSpan, ySpan, zSpan, 1]);

    xStep = resolveStep(bounds.dx, xSpan);
    yStep = resolveStep(bounds.dy, ySpan);
    zStep = resolveStep(bounds.dz, zSpan);
    tStep = resolveStep(min([bounds.dx, bounds.dy, bounds.dz]), maxSpan);

    limitsChanged = hasBoundsChanged(app, 'RezXSlider', xLim, xSpan) ...
        || hasBoundsChanged(app, 'RezYSlider', yLim, ySpan) ...
        || hasBoundsChanged(app, 'RezZSlider', zLim, zSpan);

    if mode == "reset"
        xOn = false;
        yOn = false;
        zOn = false;
        xPos = 0.5 * (xLim(1) + xLim(2));
        yPos = 0.5 * (yLim(1) + yLim(2));
        zPos = 0.5 * (zLim(1) + zLim(2));
        thickness = 0;
    else
        xOn = readControlBool(app, 'RezXCheckBox', prev.xOn);
        yOn = readControlBool(app, 'RezYCheckBox', prev.yOn);
        zOn = readControlBool(app, 'RezZCheckBox', prev.zOn);
        thickness = readControlScalar(app, 'HrubkaRezuSpinner', prev.thickness);
        thickness = min(max(thickness, 0), maxSpan);

        if mode == "sync" && limitsChanged
            xPos = 0.5 * (xLim(1) + xLim(2));
            yPos = 0.5 * (yLim(1) + yLim(2));
            zPos = 0.5 * (zLim(1) + zLim(2));
        else
            xPos = readControlScalar(app, 'RezXSlider', readControlScalar(app, 'RezXSpinner', prev.xPos));
            yPos = readControlScalar(app, 'RezYSlider', readControlScalar(app, 'RezYSpinner', prev.yPos));
            zPos = readControlScalar(app, 'RezZSlider', readControlScalar(app, 'RezZSpinner', prev.zPos));
            xPos = min(max(xPos, xLim(1)), xLim(2));
            yPos = min(max(yPos, yLim(1)), yLim(2));
            zPos = min(max(zPos, zLim(1)), zLim(2));
        end
    end

    app = applyAxisControl(app, 'RezXSlider', 'RezXSpinner', 'RezXCheckBox', xLim, xStep, xPos, xOn);
    app = applyAxisControl(app, 'RezYSlider', 'RezYSpinner', 'RezYCheckBox', yLim, yStep, yPos, yOn);
    app = applyAxisControl(app, 'RezZSlider', 'RezZSpinner', 'RezZCheckBox', zLim, zStep, zPos, zOn);
    app = applyLimitsAndValue(app, 'HrubkaRezuSpinner', [0, maxSpan], tStep, thickness);

    sliceView = struct( ...
        'xOn', logical(xOn), ...
        'yOn', logical(yOn), ...
        'zOn', logical(zOn), ...
        'xPos', double(xPos), ...
        'yPos', double(yPos), ...
        'zPos', double(zPos), ...
        'thickness', double(thickness), ...
        'anyOn', logical(xOn || yOn || zOn));

    app = storeSliceView(app, sliceView);
end

function bounds = computeUnionBounds(app, volumeData)
    bounds = [];
    xMin = inf; xMax = -inf;
    yMin = inf; yMax = -inf;
    zMin = inf; zMax = -inf;
    dxMin = inf; dyMin = inf; dzMin = inf;
    found = false;

    useMain = isstruct(volumeData) && isfield(volumeData, 'HlavnyZobrazeny') ...
        && logical(volumeData.HlavnyZobrazeny) && hasAttr(app, 'modelView');
    useOverlay = isstruct(volumeData) && isfield(volumeData, 'OverlayZobrazeny') ...
        && logical(volumeData.OverlayZobrazeny) && hasAttr(app, 'modelViewOverlay');

    bufs = {};
    if useMain
        bufs{end+1} = app.modelView; %#ok<AGROW>
    end
    if useOverlay
        bufs{end+1} = app.modelViewOverlay; %#ok<AGROW>
    end

    for i = 1:numel(bufs)
        buf = bufs{i};
        if ~isstruct(buf) || ~isfield(buf, 'Volume') || isempty(buf.Volume) ...
                || ~isfield(buf, 'X_grid') || ~isfield(buf, 'Y_grid') || ~isfield(buf, 'Z_grid')
            continue;
        end
        [xv, yv, zv] = extractAxisVectors(buf.X_grid, buf.Y_grid, buf.Z_grid);
        if isempty(xv) || isempty(yv) || isempty(zv)
            continue;
        end
        found = true;
        xMin = min(xMin, min(xv)); xMax = max(xMax, max(xv));
        yMin = min(yMin, min(yv)); yMax = max(yMax, max(yv));
        zMin = min(zMin, min(zv)); zMax = max(zMax, max(zv));
        dxMin = min(dxMin, axisStep(xv));
        dyMin = min(dyMin, axisStep(yv));
        dzMin = min(dzMin, axisStep(zv));
    end

    if ~found
        return;
    end

    if xMax <= xMin
        xMin = xMin - 0.5;
        xMax = xMax + 0.5;
    end
    if yMax <= yMin
        yMin = yMin - 0.5;
        yMax = yMax + 0.5;
    end
    if zMax <= zMin
        zMin = zMin - 0.5;
        zMax = zMax + 0.5;
    end

    bounds = struct( ...
        'xLim', [xMin, xMax], ...
        'yLim', [yMin, yMax], ...
        'zLim', [zMin, zMax], ...
        'dx', dxMin, ...
        'dy', dyMin, ...
        'dz', dzMin);
end

function [xv, yv, zv] = extractAxisVectors(Xg, Yg, Zg)
    if isempty(Xg) || isempty(Yg) || isempty(Zg)
        xv = []; yv = []; zv = [];
        return;
    end
    if isvector(Xg) && isvector(Yg) && isvector(Zg)
        xv = double(reshape(Xg, 1, []));
        yv = double(reshape(Yg, 1, []));
        zv = double(reshape(Zg, 1, []));
    else
        xv = double(reshape(Xg(1, :, 1), 1, []));
        yv = double(reshape(Yg(:, 1, 1), 1, []));
        zv = double(reshape(Zg(1, 1, :), 1, []));
    end
    xv = xv(isfinite(xv));
    yv = yv(isfinite(yv));
    zv = zv(isfinite(zv));
end

function du = axisStep(v)
    if numel(v) > 1
        d = abs(diff(double(v(:))));
        d = d(isfinite(d) & d > 0);
        if isempty(d)
            du = 1;
        else
            du = median(d);
        end
    else
        du = 1;
    end
end

function st = resolveStep(du, span)
    if ~isfinite(du) || du <= 0
        du = span / 20;
    end
    st = min(max(du, eps(max(1, span))), span);
end

function changed = hasBoundsChanged(app, ctrlName, newLim, span)
    changed = false;
    if ~hasAttr(app, ctrlName) || isempty(app.(ctrlName))
        return;
    end
    ctrl = app.(ctrlName);
    if ~hasAttr(ctrl, 'Limits') || numel(ctrl.Limits) ~= 2
        changed = true;
        return;
    end
    oldLim = double(ctrl.Limits);
    tol = 1e-6 * max(1, span);
    changed = abs(oldLim(1) - newLim(1)) > tol || abs(oldLim(2) - newLim(2)) > tol;
end

function sv = readStoredSliceView(app)
    sv = struct( ...
        'xOn', false, 'yOn', false, 'zOn', false, ...
        'xPos', 0, 'yPos', 0, 'zPos', 0, ...
        'thickness', 0, 'anyOn', false);
    if hasAttr(app, 'zobrazenieVlastnosti') && isstruct(app.zobrazenieVlastnosti) ...
            && isfield(app.zobrazenieVlastnosti, 'Rezy') && isstruct(app.zobrazenieVlastnosti.Rezy)
        r = app.zobrazenieVlastnosti.Rezy;
        if isfield(r, 'xOn'), sv.xOn = logical(r.xOn); end
        if isfield(r, 'yOn'), sv.yOn = logical(r.yOn); end
        if isfield(r, 'zOn'), sv.zOn = logical(r.zOn); end
        if isfield(r, 'xPos') && isfinite(r.xPos), sv.xPos = double(r.xPos); end
        if isfield(r, 'yPos') && isfinite(r.yPos), sv.yPos = double(r.yPos); end
        if isfield(r, 'zPos') && isfinite(r.zPos), sv.zPos = double(r.zPos); end
        if isfield(r, 'thickness') && isfinite(r.thickness), sv.thickness = max(0, double(r.thickness)); end
        sv.anyOn = sv.xOn || sv.yOn || sv.zOn;
    end
end

function app = storeSliceView(app, sv)
    if hasAttr(app, 'zobrazenieVlastnosti') && isstruct(app.zobrazenieVlastnosti)
        app.zobrazenieVlastnosti.Rezy = sv;
    end
end

function val = readControlBool(app, name, defaultVal)
    val = defaultVal;
    if hasAttr(app, name) && ~isempty(app.(name)) && hasAttr(app.(name), 'Value')
        raw = app.(name).Value;
        if ~isempty(raw)
            val = logical(raw(1));
        end
    end
end

function val = readControlScalar(app, name, defaultVal)
    val = defaultVal;
    if hasAttr(app, name) && ~isempty(app.(name)) && hasAttr(app.(name), 'Value')
        raw = app.(name).Value;
        if ~isempty(raw) && isscalar(raw) && isfinite(double(raw))
            val = double(raw);
        end
    end
end

function app = applyAxisControl(app, sliderName, spinnerName, checkName, lim, stepVal, posVal, isOn)
    app = applyLimitsAndValue(app, sliderName, lim, stepVal, posVal);
    app = applyLimitsAndValue(app, spinnerName, lim, stepVal, posVal);
    if hasAttr(app, checkName) && ~isempty(app.(checkName)) && hasAttr(app.(checkName), 'Value')
        ctrl = app.(checkName);
        if ~isequal(logical(ctrl.Value), logical(isOn))
            ctrl.Value = logical(isOn);
            if ~isobject(ctrl)
                app.(checkName) = ctrl;
            end
        end
    end
end

function app = applyLimitsAndValue(app, name, lim, stepVal, val)
    if ~hasAttr(app, name) || isempty(app.(name))
        return;
    end
    ctrl = app.(name);
    span = lim(2) - lim(1);
    safeStep = min(max(stepVal, eps(max(1, abs(lim(2))))), span);

    if hasAttr(ctrl, 'Step') && ctrl.Step > span
        ctrl.Step = safeStep;
    end
    if hasAttr(ctrl, 'Limits')
        oldLim = double(ctrl.Limits);
        tol = 1e-9 * max(1, span);
        if numel(oldLim) ~= 2 || abs(oldLim(1) - lim(1)) > tol || abs(oldLim(2) - lim(2)) > tol
            ctrl.Limits = lim;
            if hasAttr(ctrl, 'MajorTicksMode')
                ctrl.MajorTicksMode = 'auto';
            end
            if hasAttr(ctrl, 'MinorTicksMode')
                ctrl.MinorTicksMode = 'auto';
            end
        end
    end
    if hasAttr(ctrl, 'Step')
        ctrl.Step = safeStep;
    end
    if hasAttr(ctrl, 'Value')
        clampedVal = min(max(double(val), lim(1)), lim(2));
        if isempty(ctrl.Value) || ~isscalar(ctrl.Value) || abs(double(ctrl.Value) - clampedVal) > 1e-12
            ctrl.Value = clampedVal;
        end
    end
    if isobject(ctrl)
        return;
    end
    app.(name) = ctrl;
end

function app = setSliceControlsEnable(app, state)
    names = { ...
        'RezXCheckBox', 'RezXSlider', 'RezXSpinner', ...
        'RezYCheckBox', 'RezYSlider', 'RezYSpinner', ...
        'RezZCheckBox', 'RezZSlider', 'RezZSpinner', ...
        'HrubkaRezuSpinner', 'HrubkaRezuLabel', 'HrubkaRezuSpinnerLabel', 'ResetRezovButton'};
    for i = 1:numel(names)
        nm = names{i};
        if hasAttr(app, nm) && ~isempty(app.(nm)) && hasAttr(app.(nm), 'Enable')
            ctrl = app.(nm);
            ctrl.Enable = state;
            if ~isobject(ctrl)
                app.(nm) = ctrl;
            end
        end
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end
