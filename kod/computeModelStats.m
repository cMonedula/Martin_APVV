function stats = computeModelStats(vol)
%COMPUTEMODELSTATS Jednorazovo vypocita statistiky 3D objemu pre cache.
%   Vrati strukturu s poliami: isEmpty, vMin, vMax, p01, p99, clim,
%   fillRatio, isDense, slicePlanes (zIdx, yIdx, xIdx pre riedke rezy).

    stats = struct( ...
        'isEmpty', true, ...
        'vMin', 0, ...
        'vMax', 1, ...
        'p01', 0, ...
        'p99', 1, ...
        'clim', [0, 1], ...
        'fillRatio', 0, ...
        'isDense', false, ...
        'slicePlanes', struct('zIdx', [], 'yIdx', [], 'xIdx', []));

    if isempty(vol)
        return;
    end

    [rows, cols, depths] = size(vol);
    M3 = isfinite(vol);
    nFinite = nnz(M3);
    if nFinite == 0
        return;
    end

    vals = vol(M3);
    vMin = double(min(vals));
    vMax = double(max(vals));

    % Rychly odhad percentilov na podvzorke (bez potreby Statistics Toolbox)
    p01 = estimatePercentile(vals, 0.01);
    nzVals = vals(vals > vMin);
    if numel(nzVals) >= 100
        p99 = estimatePercentile(nzVals, 0.99);
    else
        p99 = estimatePercentile(vals, 0.99);
    end
    clear vals nzVals;

    wMin = vMin;
    wMax = vMax;
    if vMax > vMin
        if p99 > vMin && vMax > vMin + 1.15 * (p99 - vMin)
            wMax = p99;
        end
        if vMin < 0 && p01 < wMax && (p01 - vMin) > 0.15 * (wMax - vMin)
            wMin = p01;
        end
    end
    if wMax <= wMin
        wMax = wMin + 1;
    end
    clim = [wMin, wMax];

    fillRatio = nFinite / numel(vol);
    isDense = fillRatio > 0.35;

    slicePlanes = struct('zIdx', [], 'yIdx', [], 'xIdx', []);
    if ~isDense
        if rows >= 2 && cols >= 2
            zCand = find(reshape(sum(M3, [1 2]), 1, []) >= 16);
            slicePlanes.zIdx = filterPlanes2x2(M3, zCand, 3, rows, cols, depths);
        end
        if cols >= 2 && depths >= 2
            yCand = find(reshape(sum(M3, [2 3]), 1, []) >= 16);
            slicePlanes.yIdx = filterPlanes2x2(M3, yCand, 1, rows, cols, depths);
        end
        if rows >= 2 && depths >= 2
            xCand = find(reshape(sum(M3, [1 3]), 1, []) >= 16);
            slicePlanes.xIdx = filterPlanes2x2(M3, xCand, 2, rows, cols, depths);
        end
    end

    stats = struct( ...
        'isEmpty', false, ...
        'vMin', vMin, ...
        'vMax', vMax, ...
        'p01', p01, ...
        'p99', p99, ...
        'clim', clim, ...
        'fillRatio', fillRatio, ...
        'isDense', isDense, ...
        'slicePlanes', slicePlanes);
end

function q = estimatePercentile(arr, frac)
    n = numel(arr);
    if n == 0
        q = 0;
        return;
    end
    maxSamples = 500000;
    if n > maxSamples
        step = max(1, floor(n / maxSamples));
        s = sort(double(arr(1:step:end)));
    else
        s = sort(double(arr));
    end
    idx = 1 + frac * (numel(s) - 1);
    iLow = floor(idx);
    iHigh = ceil(idx);
    if iLow == iHigh
        q = s(iLow);
    else
        t = idx - iLow;
        q = s(iLow) * (1 - t) + s(iHigh) * t;
    end
end

function idxList = filterPlanes2x2(M3, candidates, axisDim, rows, cols, depths)
    idxList = [];
    for idx = 1:numel(candidates)
        k = candidates(idx);
        switch axisDim
            case 3
                M = M3(:, :, k);
            case 1
                M = reshape(M3(k, :, :), [cols, depths]);
            case 2
                M = reshape(M3(:, k, :), [rows, depths]);
        end

        nFiniteSlice = nnz(M);
        if nFiniteSlice < 16
            continue;
        end

        n2x2 = nnz(M(1:end-1, 1:end-1) & M(1:end-1, 2:end) & M(2:end, 1:end-1) & M(2:end, 2:end));
        if n2x2 >= 16 && n2x2 >= 0.2 * nFiniteSlice
            idxList(end+1) = k; %#ok<AGROW>
        end
    end
end
