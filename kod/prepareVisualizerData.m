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
cName = char(properties.cmapName);
if strcmpi(cName, 'grey')
    cName = 'gray';
end
cmap = feval(cName, 256);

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
    'slicePlanes', slicePlanes);

if ~includePoints
    return;
end

%% --- Point extraction with symmetric / plane-preserving culling ---
if fillRatio > 0.35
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

    mask = (intensities > thrLow) & (intensities <= thrHigh) & ~isnan(intensities);
    x = x(mask);
    y = y(mask);
    z = z(mask);
    intensities = intensities(mask);
else
    validIdx = find(~isnan(modelInput) & (modelInput > thrLow) & (modelInput <= thrHigh));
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
