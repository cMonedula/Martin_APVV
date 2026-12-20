function ctx = prepareVisualizerData(modelInput, X_grid, Y_grid, Z_grid, properties, useGPU, includePoints)
%PREPAREVISUALIZERDATA Zdielana priprava dat pre plug-in vizualizery.
%   Overi vstupy, normalizuje 1D/3D suradnice, pripravi farebnu skalu a pri
%   includePoints = true vrati aj podvzorkovane a ofarbene body (x, y, z, rgb).

arguments
    modelInput
    X_grid
    Y_grid
    Z_grid
    properties = struct()
    useGPU = false
    includePoints = false
end

ctx = struct('isEmpty', true);

if isempty(modelInput) || isempty(X_grid) || isempty(Y_grid) || isempty(Z_grid)
    return;
end

%% --- GPU flag ---
if ischar(useGPU) || isstring(useGPU)
    useGPU = strcmpi(useGPU, 'On') || strcmpi(useGPU, 'True');
else
    useGPU = logical(useGPU);
end

if useGPU && ~(exist('canUseGPU', 'file') == 2 && canUseGPU())
    useGPU = false;
end

%% --- Properties defaults ---
if ~isstruct(properties)
    properties = struct();
end
if ~isfield(properties, 'cull') || isempty(properties.cull)
    properties.cull = 4;
end
if ~isfield(properties, 'maskThreshold') || isempty(properties.maskThreshold)
    properties.maskThreshold = 0;
end
if ~isfield(properties, 'markerBaseSize') || isempty(properties.markerBaseSize)
    properties.markerBaseSize = 1;
end
if ~isfield(properties, 'cmapName') || isempty(properties.cmapName)
    properties.cmapName = "gray";
end
if ~isfield(properties, 'marker') || isempty(properties.marker)
    properties.marker = 'o';
end
if ~isfield(properties, 'renderMethod') || isempty(properties.renderMethod)
    properties.renderMethod = "scatter";
end

cull = max(1, round(properties.cull));

%% --- Coordinate normalization (1D vectors or legacy 3D meshgrid) ---
useAxisVectors = isvector(X_grid) && isvector(Y_grid) && isvector(Z_grid);
if useAxisVectors
    x_vec = double(reshape(X_grid, 1, []));
    y_vec = double(reshape(Y_grid, 1, []));
    z_vec = double(reshape(Z_grid, 1, []));
else
    x_vec = double(reshape(X_grid(1, :, 1), 1, []));
    y_vec = double(reshape(Y_grid(:, 1, 1), 1, []));
    z_vec = double(reshape(Z_grid(1, 1, :), 1, []));
end

%% --- Cached stats (if available) ---
hasStats = isfield(properties, 'stats') && isstruct(properties.stats) ...
    && isfield(properties.stats, 'isEmpty') && ~properties.stats.isEmpty;

%% --- Color range across full volume ---
if isfield(properties, 'clim') && numel(properties.clim) == 2 ...
        && all(isfinite(properties.clim)) && properties.clim(2) > properties.clim(1)
    cMin = double(properties.clim(1));
    cMax = double(properties.clim(2));
elseif hasStats && isfield(properties.stats, 'clim')
    cMin = double(properties.stats.clim(1));
    cMax = double(properties.stats.clim(2));
else
    finiteAll = modelInput(isfinite(modelInput));
    if isempty(finiteAll)
        return;
    end
    cMin = double(min(finiteAll));
    cMax = double(max(finiteAll));
end

%% --- Colormap lookup table ---
switch lower(strtrim(char(properties.cmapName)))
    case {'gray', 'grey'}
        cmap = gray(256);
    case 'bone'
        cmap = bone(256);
    case 'copper'
        cmap = copper(256);
    case 'pink'
        cmap = pink(256);
    case 'hot'
        cmap = hot(256);
    case 'parula'
        cmap = parula(256);
    case 'turbo'
        cmap = turbo(256);
    case 'jet'
        cmap = jet(256);
    case 'lines'
        cmap = lines(256);
    case 'cool'
        cmap = cool(256);
    otherwise
        cmap = gray(256);
end

if hasStats && isfield(properties.stats, 'fillRatio')
    fillRatio = double(properties.stats.fillRatio);
else
    fillRatio = nnz(~isnan(modelInput)) / numel(modelInput);
end

slicePlanes = [];
if hasStats && isfield(properties.stats, 'slicePlanes')
    slicePlanes = properties.stats.slicePlanes;
end

[thrLow, thrHigh] = parseThresholdRange(properties.maskThreshold);
sliceView = parseSliceView(properties);

ctx = struct( ...
    'isEmpty', false, ...
    'properties', properties, ...
    'thrLow', thrLow, ...
    'thrHigh', thrHigh, ...
    'cull', cull, ...
    'useGPU', useGPU, ...
    'useAxisVectors', useAxisVectors, ...
    'x_vec', x_vec, ...
    'y_vec', y_vec, ...
    'z_vec', z_vec, ...
    'cMin', cMin, ...
    'cMax', cMax, ...
    'cmap', cmap, ...
    'fillRatio', fillRatio, ...
    'slicePlanes', slicePlanes, ...
    'sliceView', sliceView);

if ~includePoints
    return;
end

%% --- Point extraction with symmetric / plane-preserving culling ---
if sliceView.anyOn
    hwX = max(sliceView.thickness, 0.55 * axisStep(x_vec));
    hwY = max(sliceView.thickness, 0.55 * axisStep(y_vec));
    hwZ = max(sliceView.thickness, 0.55 * axisStep(z_vec));

    if fillRatio > 0.35
        [rows, cols, depths] = size(modelInput);
        rAll = 1:cull:rows;
        cAll = 1:cull:cols;
        dAll = 1:cull:depths;
        linParts = cell(1, 3);
        nParts = 0;

        if sliceView.xOn
            cSlab = find(abs(x_vec - sliceView.xPos) <= hwX);
            if ~isempty(cSlab) && ~isempty(rAll) && ~isempty(dAll)
                [RR, CC, DD] = ndgrid(rAll, cSlab, dAll);
                nParts = nParts + 1;
                linParts{nParts} = sub2ind([rows, cols, depths], RR(:), CC(:), DD(:));
            end
        end
        if sliceView.yOn
            rSlab = find(abs(y_vec - sliceView.yPos) <= hwY);
            if ~isempty(rSlab) && ~isempty(cAll) && ~isempty(dAll)
                [RR, CC, DD] = ndgrid(rSlab, cAll, dAll);
                nParts = nParts + 1;
                linParts{nParts} = sub2ind([rows, cols, depths], RR(:), CC(:), DD(:));
            end
        end
        if sliceView.zOn
            dSlab = find(abs(z_vec - sliceView.zPos) <= hwZ);
            if ~isempty(dSlab) && ~isempty(rAll) && ~isempty(cAll)
                [RR, CC, DD] = ndgrid(rAll, cAll, dSlab);
                nParts = nParts + 1;
                linParts{nParts} = sub2ind([rows, cols, depths], RR(:), CC(:), DD(:));
            end
        end

        if nParts == 0
            x = [];
            y = [];
            z = [];
            intensities = [];
        else
            linIdx = unique(vertcat(linParts{1:nParts}));
            vals = modelInput(linIdx);
            mask = isfinite(vals) & (vals >= thrLow) & (vals <= thrHigh);
            linIdx = linIdx(mask);
            intensities = vals(mask);
            if isempty(linIdx)
                x = [];
                y = [];
                z = [];
            elseif useAxisVectors
                [ir, ic, id] = ind2sub([rows, cols, depths], linIdx);
                x = x_vec(ic)';
                y = y_vec(ir)';
                z = z_vec(id)';
            else
                x = X_grid(linIdx);
                y = Y_grid(linIdx);
                z = Z_grid(linIdx);
            end
        end
    else
        validIdx = find(~isnan(modelInput) & (modelInput >= thrLow) & (modelInput <= thrHigh));
        if ~isempty(validIdx)
            [ir, ic, id] = ind2sub(size(modelInput), validIdx);
            if useAxisVectors
                xv = x_vec(ic)';
                yv = y_vec(ir)';
                zv = z_vec(id)';
            else
                xv = double(X_grid(validIdx));
                yv = double(Y_grid(validIdx));
                zv = double(Z_grid(validIdx));
            end
            slabKeep = false(size(validIdx));
            if sliceView.xOn
                slabKeep = slabKeep | (abs(xv - sliceView.xPos) <= hwX);
            end
            if sliceView.yOn
                slabKeep = slabKeep | (abs(yv - sliceView.yPos) <= hwY);
            end
            if sliceView.zOn
                slabKeep = slabKeep | (abs(zv - sliceView.zPos) <= hwZ);
            end
            validIdx = validIdx(slabKeep);
            ir = ir(slabKeep);
            ic = ic(slabKeep);
            id = id(slabKeep);

            if ~isempty(validIdx) && cull > 1
                rHit = mod(ir - 1, cull) == 0;
                cHit = mod(ic - 1, cull) == 0;
                dHit = mod(id - 1, cull) == 0;
                keep = (rHit & cHit) | (rHit & dHit) | (cHit & dHit);
                validIdx = validIdx(keep);
                ir = ir(keep);
                ic = ic(keep);
                id = id(keep);
            end
        end

        if useAxisVectors
            if isempty(validIdx)
                x = [];
                y = [];
                z = [];
            else
                x = x_vec(ic)';
                y = y_vec(ir)';
                z = z_vec(id)';
            end
        else
            x = X_grid(validIdx);
            y = Y_grid(validIdx);
            z = Z_grid(validIdx);
        end
        intensities = modelInput(validIdx);
    end
elseif fillRatio > 0.35
    rIdx = 1:cull:size(modelInput, 1);
    cIdx = 1:cull:size(modelInput, 2);
    dIdx = 1:cull:size(modelInput, 3);
    sampledVol = modelInput(rIdx, cIdx, dIdx);

    if useAxisVectors
        [X_samp, Y_samp, Z_samp] = meshgrid(x_vec(cIdx), y_vec(rIdx), z_vec(dIdx));
    else
        X_samp = X_grid(rIdx, cIdx, dIdx);
        Y_samp = Y_grid(rIdx, cIdx, dIdx);
        Z_samp = Z_grid(rIdx, cIdx, dIdx);
    end

    x = X_samp(:);
    y = Y_samp(:);
    z = Z_samp(:);
    intensities = sampledVol(:);
    clear X_samp Y_samp Z_samp sampledVol;

    mask = (intensities >= thrLow) & (intensities <= thrHigh) & ~isnan(intensities);
    x = x(mask);
    y = y(mask);
    z = z(mask);
    intensities = intensities(mask);
else
    validIdx = find(~isnan(modelInput) & (modelInput >= thrLow) & (modelInput <= thrHigh));
    if ~isempty(validIdx) && (cull > 1 || useAxisVectors)
        [ir, ic, id] = ind2sub(size(modelInput), validIdx);
        if cull > 1
            rHit = mod(ir - 1, cull) == 0;
            cHit = mod(ic - 1, cull) == 0;
            dHit = mod(id - 1, cull) == 0;
            keep = (rHit & cHit) | (rHit & dHit) | (cHit & dHit);
            validIdx = validIdx(keep);
            ir = ir(keep);
            ic = ic(keep);
            id = id(keep);
        end
    end

    if useAxisVectors
        if isempty(validIdx)
            x = [];
            y = [];
            z = [];
        else
            x = x_vec(ic)';
            y = y_vec(ir)';
            z = z_vec(id)';
        end
    else
        x = X_grid(validIdx);
        y = Y_grid(validIdx);
        z = Z_grid(validIdx);
    end
    intensities = modelInput(validIdx);
end

if isempty(intensities)
    ctx.isEmpty = true;
    return;
end

%% --- Color interpolation (optional GPU) ---
intensitiesD = double(intensities);
if useGPU
    x = gpuArray(x);
    y = gpuArray(y);
    z = gpuArray(z);
    intensitiesD = gpuArray(intensitiesD);
end

if cMin == cMax
    rgb = repmat(cmap(end, :), numel(intensitiesD), 1);
else
    clamped = min(max(intensitiesD, cMin), cMax);
    rgb = interp1(linspace(cMin, cMax, 256), cmap, clamped, 'linear');
end

if useGPU
    x = gather(x);
    y = gather(y);
    z = gather(z);
    rgb = gather(rgb);
end

ctx.x = double(x(:));
ctx.y = double(y(:));
ctx.z = double(z(:));
ctx.rgb = double(rgb);
end

function [thrLow, thrHigh] = parseThresholdRange(maskThreshold)
    if numel(maskThreshold) >= 2
        pair = double(maskThreshold(1:2));
        thrLow = min(pair);
        thrHigh = max(pair);
    elseif isscalar(maskThreshold)
        thrLow = double(maskThreshold);
        thrHigh = inf;
    else
        thrLow = 0;
        thrHigh = inf;
    end
end

function sv = parseSliceView(properties)
    sv = struct( ...
        'xOn', false, ...
        'yOn', false, ...
        'zOn', false, ...
        'xPos', 0, ...
        'yPos', 0, ...
        'zPos', 0, ...
        'thickness', 0, ...
        'anyOn', false);

    if ~isstruct(properties) || ~isfield(properties, 'sliceView') || ~isstruct(properties.sliceView)
        return;
    end

    raw = properties.sliceView;
    sv.xOn = readBoolField(raw, 'xOn', false);
    sv.yOn = readBoolField(raw, 'yOn', false);
    sv.zOn = readBoolField(raw, 'zOn', false);
    sv.xPos = readScalarField(raw, 'xPos', 0);
    sv.yPos = readScalarField(raw, 'yPos', 0);
    sv.zPos = readScalarField(raw, 'zPos', 0);
    sv.thickness = max(0, readScalarField(raw, 'thickness', 0));
    sv.anyOn = sv.xOn || sv.yOn || sv.zOn;
end

function val = readBoolField(s, name, defaultVal)
    val = defaultVal;
    if isfield(s, name) && ~isempty(s.(name))
        val = logical(s.(name)(1));
    end
end

function val = readScalarField(s, name, defaultVal)
    val = defaultVal;
    if isfield(s, name) && ~isempty(s.(name)) && isscalar(s.(name))
        cand = double(s.(name));
        if isfinite(cand)
            val = cand;
        end
    end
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
