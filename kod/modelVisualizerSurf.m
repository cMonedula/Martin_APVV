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

if ctx.fillRatio > 0.35
    zIdx = 1:ctx.cull:depths;
    yIdx = [];
    xIdx = [];
    if numel(zIdx) > 12
        alphaVal = 0.3;
    else
        alphaVal = 0.8;
    end
else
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
    alphaVal = 0.85;
end

if isfield(ctx.properties, 'faceAlpha') && ~isempty(ctx.properties.faceAlpha) ...
        && isfinite(ctx.properties.faceAlpha)
    alphaVal = min(max(double(ctx.properties.faceAlpha), 0), 1);
end

handles = gobjects(0);

% Axialne rezy (kolme na os Z)
for kz = zIdx
    sliceVal = modelInput(:, :, kz);
    zk = z_vec(kz);
    X2 = [x0, x1; x0, x1];
    Y2 = [y0, y0; y1, y1];
    Z2 = [zk, zk; zk, zk];
    h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
    if ~isempty(h)
        handles(end+1) = h; %#ok<AGROW>
    end
end

% Koronalne rezy (kolme na os Y)
for ky = yIdx
    sliceVal = reshape(modelInput(ky, :, :), [cols, depths]);
    yk = y_vec(ky);
    X2 = [x0, x0; x1, x1];
    Y2 = [yk, yk; yk, yk];
    Z2 = [z0, z1; z0, z1];
    h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
    if ~isempty(h)
        handles(end+1) = h; %#ok<AGROW>
    end
end

% Sagitalne rezy (kolme na os X)
for kx = xIdx
    sliceVal = reshape(modelInput(:, kx, :), [rows, depths]);
    xk = x_vec(kx);
    X2 = [xk, xk; xk, xk];
    Y2 = [y0, y0; y1, y1];
    Z2 = [z0, z1; z0, z1];
    h = drawTexturedSlice(target, X2, Y2, Z2, sliceVal, ctx, alphaVal);
    if ~isempty(h)
        handles(end+1) = h; %#ok<AGROW>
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
    visibleMask = finiteMask & (sliceVal > ctx.thrLow) & (sliceVal <= ctx.thrHigh);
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
