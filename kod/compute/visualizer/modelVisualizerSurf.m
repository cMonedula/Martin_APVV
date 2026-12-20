function hSurf = modelVisualizerSurf(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU)
%MODELVISUALIZERSURF Plug-in vizualizer pre suvisle 2D rezy v 3D cez surface.
%   Kazdy rez je vykresleny ako TrueColor RGB textura s priehladnym pozadim
%   (AlphaData), takze hlavny a prelozeny model maju nezavisle farebne skaly.

arguments
    modelInput
    X_grid
    Y_grid
    Z_grid
    target
    properties = struct('cull', 4, 'maskThreshold', 0, 'cmapName', "gray", 'markerBaseSize', 1, 'marker', 'o')
    useGPU = false
end

ctx = prepareVisualizerData(modelInput, X_grid, Y_grid, Z_grid, properties, useGPU, false);
if ctx.isEmpty
    hSurf = gobjects(0);
    return;
end

[rows, cols, depths] = size(modelInput);
x_vec = ctx.x_vec;
y_vec = ctx.y_vec;
z_vec = ctx.z_vec;

[x0, x1] = axisSpan(x_vec);
[y0, y1] = axisSpan(y_vec);
[z0, z1] = axisSpan(z_vec);
dx = axisStep(x_vec);
dy = axisStep(y_vec);
dz = axisStep(z_vec);

sv = ctx.sliceView;
isOverlay = isfield(ctx.properties, 'isOverlay') && ~isempty(ctx.properties.isOverlay) ...
    && logical(ctx.properties.isOverlay);
offsetBothSides = isOverlay && isfield(ctx.properties, 'overlayOffsetBothSides') ...
    && ~isempty(ctx.properties.overlayOffsetBothSides) && logical(ctx.properties.overlayOffsetBothSides);

handles = gobjects(0);

if ctx.fillRatio > 0.35
    if sv.anyOn
        xOn = sv.xOn;
        yOn = sv.yOn;
        zOn = sv.zOn;
        xPos = sv.xPos;
        yPos = sv.yPos;
        zPos = sv.zPos;
        thick = sv.thickness;
    else
        xOn = true;
        yOn = true;
        zOn = true;
        xPos = 0.5 * (x_vec(1) + x_vec(end));
        yPos = 0.5 * (y_vec(1) + y_vec(end));
        zPos = 0.5 * (z_vec(1) + z_vec(end));
        thick = 0;
    end

    if isOverlay
        alphaVal = 0.72;
    else
        alphaVal = 1.0;
    end
    if isfield(ctx.properties, 'faceAlpha') && ~isempty(ctx.properties.faceAlpha) ...
            && isfinite(ctx.properties.faceAlpha)
        alphaVal = min(max(double(ctx.properties.faceAlpha), 0), 1);
    end

    % Axialny rez (kolmy na os Z)
    if zOn && rows >= 2 && cols >= 2
        [ok, sliceVal, zk] = extractThickSlice(modelInput, z_vec, 3, zPos, thick);
        if ok
            offsets = resolveOffsets(offsetBothSides, dz);
            for oi = 1:numel(offsets)
                zDraw = zk + offsets(oi);
                X2 = [x0, x1; x0, x1];
                Y2 = [y0, y0; y1, y1];
                Z2 = [zDraw, zDraw; zDraw, zDraw];
                h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
                if ~isempty(h)
                    handles(end+1) = h; %#ok<AGROW>
                end
            end
        end
    end

    % Koronalny rez (kolmy na os Y)
    if yOn && cols >= 2 && depths >= 2
        [ok, sliceVal, yk] = extractThickSlice(modelInput, y_vec, 1, yPos, thick);
        if ok
            offsets = resolveOffsets(offsetBothSides, dy);
            for oi = 1:numel(offsets)
                yDraw = yk + offsets(oi);
                X2 = [x0, x0; x1, x1];
                Y2 = [yDraw, yDraw; yDraw, yDraw];
                Z2 = [z0, z1; z0, z1];
                h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
                if ~isempty(h)
                    handles(end+1) = h; %#ok<AGROW>
                end
            end
        end
    end

    % Sagitalny rez (kolmy na os X)
    if xOn && rows >= 2 && depths >= 2
        [ok, sliceVal, xk] = extractThickSlice(modelInput, x_vec, 2, xPos, thick);
        if ok
            offsets = resolveOffsets(offsetBothSides, dx);
            for oi = 1:numel(offsets)
                xDraw = xk + offsets(oi);
                X2 = [xDraw, xDraw; xDraw, xDraw];
                Y2 = [y0, y0; y1, y1];
                Z2 = [z0, z1; z0, z1];
                h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
                if ~isempty(h)
                    handles(end+1) = h; %#ok<AGROW>
                end
            end
        end
    end

    hSurf = handles;
    axis(target, 'equal');
    return;
end

if isfield(ctx, 'slicePlanes') && isstruct(ctx.slicePlanes) ...
        && isfield(ctx.slicePlanes, 'zIdx') ...
        && isfield(ctx.slicePlanes, 'yIdx') ...
        && isfield(ctx.slicePlanes, 'xIdx')
    zIdx = ctx.slicePlanes.zIdx;
    yIdx = ctx.slicePlanes.yIdx;
    xIdx = ctx.slicePlanes.xIdx;
else
    if rows >= 2 && cols >= 2
        zIdx = detectSlicePlanes(modelInput, 3);
    else
        zIdx = [];
    end
    if cols >= 2 && depths >= 2
        yIdx = detectSlicePlanes(modelInput, 1);
    else
        yIdx = [];
    end
    if rows >= 2 && depths >= 2
        xIdx = detectSlicePlanes(modelInput, 2);
    else
        xIdx = [];
    end
end

if isempty(zIdx) && isempty(yIdx) && isempty(xIdx)
    % Zaloha pre cisto sikme rezy bez zarovnania s osami
    hSurf = modelVisualizerScatter(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU);
    return;
end

if sv.anyOn
    zIdx = filterSparsePlanes(zIdx, z_vec, sv.zOn, sv.zPos, sv.thickness);
    yIdx = filterSparsePlanes(yIdx, y_vec, sv.yOn, sv.yPos, sv.thickness);
    xIdx = filterSparsePlanes(xIdx, x_vec, sv.xOn, sv.xPos, sv.thickness);
end

if isOverlay
    alphaVal = 0.72;
else
    alphaVal = 0.85;
end

if isfield(ctx.properties, 'faceAlpha') && ~isempty(ctx.properties.faceAlpha) ...
        && isfinite(ctx.properties.faceAlpha)
    alphaVal = min(max(double(ctx.properties.faceAlpha), 0), 1);
end

% Axialne rezy (kolme na os Z)
offsetsZ = resolveOffsets(offsetBothSides, dz);
for kz = zIdx
    sliceVal = modelInput(:, :, kz);
    zk = z_vec(kz);
    for oi = 1:numel(offsetsZ)
        zDraw = zk + offsetsZ(oi);
        X2 = [x0, x1; x0, x1];
        Y2 = [y0, y0; y1, y1];
        Z2 = [zDraw, zDraw; zDraw, zDraw];
        h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
        if ~isempty(h)
            handles(end+1) = h; %#ok<AGROW>
        end
    end
end

% Koronalne rezy (kolme na os Y)
offsetsY = resolveOffsets(offsetBothSides, dy);
for ky = yIdx
    sliceVal = reshape(modelInput(ky, :, :), [cols, depths]);
    yk = y_vec(ky);
    for oi = 1:numel(offsetsY)
        yDraw = yk + offsetsY(oi);
        X2 = [x0, x0; x1, x1];
        Y2 = [yDraw, yDraw; yDraw, yDraw];
        Z2 = [z0, z1; z0, z1];
        h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
        if ~isempty(h)
            handles(end+1) = h; %#ok<AGROW>
        end
    end
end

% Sagitalne rezy (kolme na os X)
offsetsX = resolveOffsets(offsetBothSides, dx);
for kx = xIdx
    sliceVal = reshape(modelInput(:, kx, :), [rows, depths]);
    xk = x_vec(kx);
    for oi = 1:numel(offsetsX)
        xDraw = xk + offsetsX(oi);
        X2 = [xDraw, xDraw; xDraw, xDraw];
        Y2 = [y0, y0; y1, y1];
        Z2 = [z0, z1; z0, z1];
        h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
        if ~isempty(h)
            handles(end+1) = h; %#ok<AGROW>
        end
    end
end

hSurf = handles;
axis(target, 'equal');
end

function [v0, v1] = axisSpan(v)
    if numel(v) > 1
        dv = abs(median(diff(v)));
        if dv == 0 || ~isfinite(dv)
            dv = 1;
        end
        v0 = v(1) - dv / 2;
        v1 = v(end) + dv / 2;
    else
        v0 = v(1) - 0.5;
        v1 = v(1) + 0.5;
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

function offsets = resolveOffsets(offsetBothSides, du)
    if offsetBothSides
        offsets = [0.02 * du, -0.02 * du];
    else
        offsets = 0;
    end
end

function [ok, sliceVal, coord] = extractThickSlice(vol, uVec, axisDim, pos, thick)
    ok = false;
    sliceVal = [];
    coord = NaN;

    uMin = min(uVec);
    uMax = max(uVec);
    du = axisStep(uVec);
    hw = max(thick, 0.55 * du);

    if pos < uMin - hw || pos > uMax + hw
        return;
    end

    if thick <= 0
        [~, idxRange] = min(abs(uVec - pos));
    else
        idxRange = find(abs(uVec - pos) <= thick);
        if isempty(idxRange)
            [~, idxRange] = min(abs(uVec - pos));
        end
    end

    [rows, cols, depths] = size(vol);
    switch axisDim
        case 3
            if numel(idxRange) == 1
                sliceVal = vol(:, :, idxRange);
            else
                sliceVal = mean(vol(:, :, idxRange), 3, 'omitnan');
            end
        case 1
            if numel(idxRange) == 1
                sliceVal = reshape(vol(idxRange, :, :), [cols, depths]);
            else
                sliceVal = reshape(mean(vol(idxRange, :, :), 1, 'omitnan'), [cols, depths]);
            end
        case 2
            if numel(idxRange) == 1
                sliceVal = reshape(vol(:, idxRange, :), [rows, depths]);
            else
                sliceVal = reshape(mean(vol(:, idxRange, :), 2, 'omitnan'), [rows, depths]);
            end
        otherwise
            return;
    end

    coord = min(max(double(pos), uMin), uMax);
    ok = true;
end

function idxOut = filterSparsePlanes(idxList, uVec, isOn, pos, thickness)
    if ~isOn || isempty(idxList)
        idxOut = [];
        return;
    end

    planeCoords = uVec(idxList);
    if thickness > 0
        idxOut = idxList(abs(planeCoords - pos) <= thickness);
    else
        [dMin, kBest] = min(abs(planeCoords - pos));
        dStep = axisStep(planeCoords);
        tol = max(0.75 * dStep, 0.55 * axisStep(uVec));
        if dMin <= tol
            idxOut = idxList(kBest);
        else
            idxOut = [];
        end
    end
end

function idxList = detectSlicePlanes(vol, axisDim)
    [rows, cols, depths] = size(vol);
    idxList = [];

    switch axisDim
        case 3
            nSlices = depths;
        case 1
            nSlices = rows;
        case 2
            nSlices = cols;
        otherwise
            return;
    end

    for k = 1:nSlices
        switch axisDim
            case 3
                M = isfinite(vol(:, :, k));
            case 1
                M = isfinite(reshape(vol(k, :, :), [cols, depths]));
            case 2
                M = isfinite(reshape(vol(:, k, :), [rows, depths]));
        end

        if size(M, 1) < 2 || size(M, 2) < 2
            continue;
        end

        nFinite = nnz(M);
        if nFinite < 16
            continue;
        end

        n2x2 = nnz(M(1:end-1, 1:end-1) & M(1:end-1, 2:end) & M(2:end, 1:end-1) & M(2:end, 2:end));
        if n2x2 >= 16 && n2x2 >= 0.2 * nFinite
            idxList(end+1) = k; %#ok<AGROW>
        end
    end
end

function h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal)
    finiteMask = isfinite(sliceVal);
    visibleMask = finiteMask & (sliceVal >= ctx.thrLow) & (sliceVal <= ctx.thrHigh);
    if ~any(visibleMask(:))
        h = [];
        return;
    end

    idx = ones(size(sliceVal));
    nColors = size(ctx.cmap, 1);
    if ctx.cMax > ctx.cMin
        normVal = (double(sliceVal) - ctx.cMin) / (ctx.cMax - ctx.cMin);
        normVal = min(max(normVal, 0), 1);
        idx(finiteMask) = round(1 + normVal(finiteMask) * (nColors - 1));
    else
        idx(finiteMask) = nColors;
    end

    rgbSlice = reshape(ctx.cmap(idx(:), :), [size(sliceVal, 1), size(sliceVal, 2), 3]);
    alphaSlice = zeros(size(sliceVal));
    alphaSlice(visibleMask) = alphaVal;

    h = surface(target, X2, Y2, Z2, rgbSlice, ...
        'EdgeColor', 'none', ...
        'FaceColor', 'texturemap', ...
        'FaceAlpha', 'texturemap', ...
        'AlphaData', alphaSlice, ...
        'AlphaDataMapping', 'none', ...
        'AmbientStrength', 1.0, ...
        'DiffuseStrength', 0.0, ...
        'SpecularStrength', 0.0);
end
