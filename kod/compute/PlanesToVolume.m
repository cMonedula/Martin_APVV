function [Volume, x_vec, y_vec, z_vec, provenance] = PlanesToVolume(dicom_filenames, interpolation_method, progress_message_handle, smoothOblique, normalizeOrientations, maskZeroBackground)
%PLANESTOVOLUME Zlozi DICOM rezy z roznych rovin do jednej 3D matice.
%   Vstup:
%     dicom_filenames         - cell array (zoznam) ciest k DICOM suborom
%     interpolation_method    - 'none'/'vypnutá', 'griddedInterpolant',
%                               'scatteredInterpolant', pripadne spätne
%                               kompatibilne 'trilineárne splatovanie'
%                               alebo logical
%     progress_message_handle - rukovat na uilabel v appke (volitelne)
%     smoothOblique           - logical (volitelne, predvolene false); pri
%                               vypnutej interpolacii zapne trilinearne
%                               splatovanie pre vyhladenie sikmych rezov
%     normalizeOrientations   - logical (volitelne, predvolene false); pri
%                               viacerych orientaciach vyrovna ich jas v
%                               oblasti prekryvu (multiplikativne voci
%                               referencnej skupine) pre vsetky 4 metody
%     maskZeroBackground      - 'auto' (predvolene), true/'on', false/'off';
%                               v rezime 'auto' nahradi presne nulove pozadie
%                               v nezapornych DERIVED mapach (s RescaleIntercept == 0)
%                               hodnotou NaN a pouzije normalizovanu interpolaciu,
%                               aby sa pozadie nevtlacalo do okrajov tkaniva
%   Vystup:
%     Volume - 3D matica single intenzit vo fyzikalnych jednotkach (bez rescale)
%     x_vec, y_vec, z_vec - 1D single suradnicove vektory osi (mm)
%
%   Vykon:
%     - Pri >= 20 suboroch sa pokusi pouzit parpool('Threads') na rychlejsie
%       citanie DICOM hlaviciek a snimok (s automatickou zalohou na CPU slucku).
%     - Pri 'griddedInterpolant' sa pokusi vyuzit CUDA GPU vo FP32 (single)
%       cez interp3 v davkach podla volnej VRAM (s automatickou zalohou na CPU).

arguments
    dicom_filenames
    interpolation_method = 'none'
    progress_message_handle = false
    smoothOblique = false
    normalizeOrientations = false
    maskZeroBackground = 'auto'
end

    function logMsg(msg, forceDraw)
        if nargin < 2
            forceDraw = false;
        end
        if nargin >= 1
            if ~isempty(progress_message_handle) && isgraphics(progress_message_handle)
                progress_message_handle.Text = msg;
                if forceDraw
                    drawnow;
                else
                    drawnow limitrate;
                end
            else
                disp(msg);
            end
        end
    end

if isempty(dicom_filenames)
    error('PlanesToVolume:EmptyInput', 'Zoznam DICOM súborov je prázdny.');
end

method = normalizeInterpMethod(interpolation_method);
if method == "none" && logical(smoothOblique)
    method = "trilinear";
end

fig = [];
if ~isempty(progress_message_handle) && isgraphics(progress_message_handle)
    fig = ancestor(progress_message_handle, 'figure');
end
if ~isempty(fig) && isgraphics(fig)
    prevPointer = fig.Pointer;
    fig.Pointer = 'watch';
    cleanupPtr = onCleanup(@() restorePointer(fig, prevPointer)); %#ok<NASGU>
end

num_files = numel(dicom_filenames);
fileList = dicom_filenames(:);
logStep = max(1, floor(num_files / 25));

pool = tryGetThreadPool(num_files, @logMsg);
useParallelRead = ~isempty(pool);
hasGpu = strcmp(method, 'gridded') && checkGpuAvailable();

%% --- Faza A: lahky priechod hlavickami (bez pixelovych dat) ---
metaCells = cell(num_files, 1);

if useParallelRead
    logMsg('Čítam hlavičky DICOM snímok (viacvláknovo)...', true);
    try
        parfor i = 1:num_files
            metaCells{i} = readSingleDicomHeader(fileList{i}, i);
        end
    catch
        useParallelRead = false;
    end
end

if ~useParallelRead
    logMsg('Čítam hlavičky DICOM snímok a zisťujem priestorový rozsah...', true);
    for i = 1:num_files
        metaCells{i} = readSingleDicomHeader(fileList{i}, i);
        if i == 1 || i == num_files || mod(i, logStep) == 0
            logMsg(sprintf('Čítam hlavičky snímok (%d z %d)...', i, num_files), false);
        end
    end
end

meta = vertcat(metaCells{:});
clear metaCells;

min_X = min([meta.minX]); max_X = max([meta.maxX]);
min_Y = min([meta.minY]); max_Y = max([meta.maxY]);
min_Z = min([meta.minZ]); max_Z = max([meta.maxZ]);
anyMissingPS = any(~[meta.hasValidPS]);

validPSVals = [meta([meta.hasValidPS]).ps];
if ~isempty(validPSVals)
    posPS = validPSVals(isfinite(validPSVals) & validPSVals > 0);
    if ~isempty(posPS)
        minValidPS = min(posPS);
    else
        minValidPS = inf;
    end
else
    minValidPS = inf;
end

totalPixels = sum([meta.rows_img] .* [meta.cols_img]);

if isfinite(minValidPS) && minValidPS > 0
    voxel_size = minValidPS;
else
    voxel_size = 1;
end

if anyMissingPS
    logMsg('Upozornenie: Niektoré snímky nemajú údaj o veľkosti pixelov, použije sa mierka 1 pixel = 1 mm.', true);
end

estCols = max(1, floor(abs(max_X - min_X) / voxel_size) + 1);
estRows = max(1, floor(abs(max_Y - min_Y) / voxel_size) + 1);
estDepths = max(1, floor(abs(max_Z - min_Z) / voxel_size) + 1);
estVoxels = double(estRows) * double(estCols) * double(estDepths);
if ~isfinite(estVoxels) || estVoxels > 250e6
    error('PlanesToVolume:GridTooLarge', ...
        'Výsledná 3D mriežka je príliš veľká (%d × %d × %d = %.1f mil. voxelov). Skontrolujte, či vybrané sady patria k tomu istému meraniu.', ...
        estRows, estCols, estDepths, estVoxels / 1e6);
end

x_vec = buildAxisVector(min_X, max_X, voxel_size);
y_vec = buildAxisVector(min_Y, max_Y, voxel_size);
z_vec = buildAxisVector(min_Z, max_Z, voxel_size);

rows = numel(y_vec);
cols = numel(x_vec);
depths = numel(z_vec);

totalVoxels = double(rows) * double(cols) * double(depths);
if totalVoxels > 250e6
    error('PlanesToVolume:GridTooLarge', ...
        'Výsledná 3D mriežka je príliš veľká (%d × %d × %d = %.1f mil. voxelov). Skontrolujte, či vybrané sady patria k tomu istému meraniu.', ...
        rows, cols, depths, totalVoxels / 1e6);
end

logMsg(sprintf('Veľkosť voxelu: %g mm. Mriežka: %d × %d × %d bodov.', voxel_size, rows, cols, depths), true);

if (method == "gridded" || method == "scattered") && (rows < 2 || cols < 2 || depths < 2)
    logMsg('Upozornenie: Snímky netvoria plný 3D objem, interpolácia sa preskočí.', true);
    method = "none";
end

batchSize = 32;
groups = {};

maskZeroMode = normalizeMaskZeroMode(maskZeroBackground);
for i = 1:num_files
    switch maskZeroMode
        case "auto"
            meta(i).maskZero = meta(i).isDerived && (abs(meta(i).intercept) < 1e-12);
        case "on"
            meta(i).maskZero = (abs(meta(i).intercept) < 1e-12);
        otherwise
            meta(i).maskZero = false;
    end
end
if any([meta.maskZero])
    logMsg('Maskujem nulové pozadie v odvodených mapách (NaN mimo tkaniva).', false);
end

if logical(normalizeOrientations)
    groups = groupParallelSlices(meta);
    if numel(groups) >= 2
        [gains, useParallelRead] = computeOrientationGains( ...
            fileList, meta, groups, min_X, max_X, min_Y, max_Y, min_Z, max_Z, ...
            voxel_size, useParallelRead, batchSize, @logMsg);
        for g = 1:numel(groups)
            gain = gains(g);
            if abs(gain - 1) > 1e-6
                gIdx = groups{g};
                for k = 1:numel(gIdx)
                    si = gIdx(k);
                    meta(si).slope = meta(si).slope * gain;
                    meta(si).intercept = meta(si).intercept * gain;
                end
            end
        end
    end
end

%% --- Faza B: zostavenie objemu podla zvolenej metody ---
switch method
    case "none"
        logMsg('Zostavujem 3D model z načítaných rezov (nízka spotreba pamäte)...', true);
        sumVol = zeros(rows, cols, depths, 'double');
        cntVol = zeros(rows, cols, depths, 'uint16');

        for bStart = 1:batchSize:num_files
            bEnd = min(num_files, bStart + batchSize - 1);
            batchFiles = fileList(bStart:bEnd);
            batchSlopes = [meta(bStart:bEnd).slope];
            batchIntercepts = [meta(bStart:bEnd).intercept];
            batchMaskZero = [meta(bStart:bEnd).maskZero];

            [batchImgs, useParallelRead] = readBatchDicomImages( ...
                batchFiles, batchSlopes, batchIntercepts, batchMaskZero, useParallelRead);

            for b = 1:numel(batchImgs)
                [sumVol, cntVol] = accumulateSliceImage( ...
                    sumVol, cntVol, batchImgs{b}, meta(bStart + b - 1), ...
                    min_X, min_Y, min_Z, voxel_size, rows, cols, depths);
            end
            clear batchImgs;

            logMsg(sprintf('Spracúvam snímky %d z %d...', bEnd, num_files), false);
        end

        Volume = NaN(rows, cols, depths, 'single');
        mask = cntVol > 0;
        Volume(mask) = single(sumVol(mask) ./ double(cntVol(mask)));
        clear sumVol cntVol mask;

    case "trilinear"
        logMsg('Zostavujem 3D model s trilineárnym splatovaním...', true);
        sumVol = zeros(rows, cols, depths, 'double');
        wVol = zeros(rows, cols, depths, 'single');

        for bStart = 1:batchSize:num_files
            bEnd = min(num_files, bStart + batchSize - 1);
            batchFiles = fileList(bStart:bEnd);
            batchSlopes = [meta(bStart:bEnd).slope];
            batchIntercepts = [meta(bStart:bEnd).intercept];
            batchMaskZero = [meta(bStart:bEnd).maskZero];

            [batchImgs, useParallelRead] = readBatchDicomImages( ...
                batchFiles, batchSlopes, batchIntercepts, batchMaskZero, useParallelRead);

            for b = 1:numel(batchImgs)
                [sumVol, wVol] = accumulateSliceTrilinear( ...
                    sumVol, wVol, batchImgs{b}, meta(bStart + b - 1), ...
                    min_X, min_Y, min_Z, voxel_size, rows, cols, depths);
            end
            clear batchImgs;

            logMsg(sprintf('Spracúvam snímky %d z %d (splatovanie)...', bEnd, num_files), false);
        end

        Volume = NaN(rows, cols, depths, 'single');
        mask = wVol > 1e-6;
        Volume(mask) = single(sumVol(mask) ./ double(wVol(mask)));
        clear sumVol wVol mask;

    case "gridded"
        logMsg('Zoskupujem rovnobežné rezy pre rýchlu interpoláciu (griddedInterpolant)...', true);
        if isempty(groups)
            groups = groupParallelSlices(meta);
        end
        nGroups = numel(groups);

        sumVol = zeros(rows, cols, depths, 'double');
        cntVol = zeros(rows, cols, depths, 'uint16');
        [Xg, Yg] = meshgrid(x_vec, y_vec);
        interpLogStep = max(1, floor(depths / 25));

        for g = 1:nGroups
            gIdx = groups{g};
            ref = meta(gIdx(1));
            origin0 = ref.pos;
            row_dir = ref.row_dir;
            col_dir = ref.col_dir;
            normal = ref.normal;
            ps = ref.ps;
            rows_img = ref.rows_img;
            cols_img = ref.cols_img;

            nG = numel(gIdx);
            s_vals = zeros(nG, 1);
            for k = 1:nG
                s_vals(k) = dot(meta(gIdx(k)).pos - origin0, normal);
            end
            [s_vals, ord] = sort(s_vals);
            gIdx = gIdx(ord);

            [s_unique, stack3D, useParallelRead] = buildUniqueStack( ...
                fileList, meta, gIdx, s_vals, rows_img, cols_img, useParallelRead, batchSize);

            if numel(s_unique) >= 2 && rows_img >= 2 && cols_img >= 2
                r_ax = (0:rows_img-1) * ps(1);
                c_ax = (0:cols_img-1) * ps(2);
                finStack = isfinite(stack3D);
                hasNaN = ~all(finStack(:));

                gpuDone = false;
                if hasGpu
                    [runOnGpu, zBatch] = chooseGpuBatch(stack3D, rows, cols, depths, hasNaN);
                    if runOnGpu
                        logMsg(sprintf('Interpolujem skupinu %d/%d na GPU (FP32)...', g, nGroups), true);
                        stack3D_g = [];
                        mask3D_g = [];
                        c_ax_g = []; r_ax_g = []; s_ax_g = [];
                        r_xy_g = []; c_xy_g = []; s_xy_g = [];
                        dz_g = []; r_q = []; c_q = []; s_q = [];
                        valBatch = []; valDen = [];
                        try
                            if hasNaN
                                stackClean = single(stack3D);
                                stackClean(~finStack) = single(0);
                                stack3D_g = gpuArray(stackClean);
                                mask3D_g = gpuArray(single(finStack));
                                clear stackClean;
                            else
                                stack3D_g = gpuArray(single(stack3D));
                            end
                            c_ax_g = gpuArray(single(c_ax));
                            r_ax_g = gpuArray(single(r_ax));
                            s_ax_g = gpuArray(single(s_unique(:)));

                            dx_g = gpuArray(single(Xg - origin0(1)));
                            dy_g = gpuArray(single(Yg - origin0(2)));
                            r_xy_g = dx_g * single(col_dir(1)) + dy_g * single(col_dir(2));
                            c_xy_g = dx_g * single(row_dir(1)) + dy_g * single(row_dir(2));
                            s_xy_g = dx_g * single(normal(1))  + dy_g * single(normal(2));
                            clear dx_g dy_g;

                            for kzStart = 1:zBatch:depths
                                kzEnd = min(depths, kzStart + zBatch - 1);
                                nb = kzEnd - kzStart + 1;
                                dz_g = reshape(gpuArray(single(z_vec(kzStart:kzEnd) - origin0(3))), 1, 1, nb);

                                r_q = r_xy_g + dz_g * single(col_dir(3));
                                c_q = c_xy_g + dz_g * single(row_dir(3));
                                s_q = s_xy_g + dz_g * single(normal(3));

                                if hasNaN
                                    valNum = gather(interp3(c_ax_g, r_ax_g, s_ax_g, stack3D_g, ...
                                        c_q, r_q, s_q, 'linear', single(NaN)));
                                    valDen = gather(interp3(c_ax_g, r_ax_g, s_ax_g, mask3D_g, ...
                                        c_q, r_q, s_q, 'linear', single(0)));
                                    valBatch = NaN(size(valNum), 'single');
                                    ok = isfinite(valNum) & isfinite(valDen) & (valDen >= single(0.5));
                                    valBatch(ok) = valNum(ok) ./ valDen(ok);
                                    clear valNum ok;
                                else
                                    valBatch = gather(interp3(c_ax_g, r_ax_g, s_ax_g, stack3D_g, ...
                                        c_q, r_q, s_q, 'linear', single(NaN)));
                                end

                                fin = isfinite(valBatch);
                                if any(fin(:))
                                    curSum = sumVol(:, :, kzStart:kzEnd);
                                    curCnt = cntVol(:, :, kzStart:kzEnd);
                                    curSum(fin) = curSum(fin) + double(valBatch(fin));
                                    curCnt(fin) = curCnt(fin) + uint16(1);
                                    sumVol(:, :, kzStart:kzEnd) = curSum;
                                    cntVol(:, :, kzStart:kzEnd) = curCnt;
                                end

                                logMsg(sprintf('Interpolujem skupinu %d/%d na GPU (rezy %d z %d)...', ...
                                    g, nGroups, kzEnd, depths), false);
                            end

                            clear stack3D_g mask3D_g c_ax_g r_ax_g s_ax_g r_xy_g c_xy_g s_xy_g dz_g r_q c_q s_q valBatch valDen;
                            gpuDone = true;
                        catch
                            clear stack3D_g mask3D_g c_ax_g r_ax_g s_ax_g r_xy_g c_xy_g s_xy_g dz_g r_q c_q s_q valBatch valDen;
                            gpuDone = false;
                        end
                    end
                end

                if ~gpuDone
                    logMsg(sprintf('Interpolujem skupinu %d/%d na CPU...', g, nGroups), true);
                    if hasNaN
                        stackClean = stack3D;
                        stackClean(~finStack) = 0;
                        F = griddedInterpolant({r_ax, c_ax, s_unique}, stackClean, 'linear', 'none');
                        Fm = griddedInterpolant({r_ax, c_ax, s_unique}, double(finStack), 'linear', 'none');
                        clear stackClean;
                    else
                        F = griddedInterpolant({r_ax, c_ax, s_unique}, stack3D, 'linear', 'none');
                        Fm = [];
                    end

                    dx = Xg - origin0(1);
                    dy = Yg - origin0(2);
                    r_xy = dx * col_dir(1) + dy * col_dir(2);
                    c_xy = dx * row_dir(1) + dy * row_dir(2);
                    s_xy = dx * normal(1) + dy * normal(2);

                    for kz = 1:depths
                        dz = z_vec(kz) - origin0(3);
                        r_q = r_xy + dz * col_dir(3);
                        c_q = c_xy + dz * row_dir(3);
                        s_q = s_xy + dz * normal(3);

                        if hasNaN
                            valNum = F(r_q, c_q, s_q);
                            valDen = Fm(r_q, c_q, s_q);
                            valSlice = NaN(size(valNum));
                            ok = isfinite(valNum) & isfinite(valDen) & (valDen >= 0.5);
                            valSlice(ok) = valNum(ok) ./ valDen(ok);
                        else
                            valSlice = F(r_q, c_q, s_q);
                        end

                        fin = isfinite(valSlice);
                        if any(fin(:))
                            curSum = sumVol(:, :, kz);
                            curCnt = cntVol(:, :, kz);
                            curSum(fin) = curSum(fin) + valSlice(fin);
                            curCnt(fin) = curCnt(fin) + uint16(1);
                            sumVol(:, :, kz) = curSum;
                            cntVol(:, :, kz) = curCnt;
                        end

                        if kz == 1 || kz == depths || mod(kz, interpLogStep) == 0
                            logMsg(sprintf('Interpolujem skupinu %d/%d na CPU (rez %d z %d)...', ...
                                g, nGroups, kz, depths), false);
                        end
                    end
                    clear F Fm;
                end
                clear stack3D finStack;
            else
                clear stack3D;
                logMsg(sprintf('Skupina %d/%d má iba 1 unikátnu rovinu, vkladám ju priamo.', g, nGroups), true);
                for k = 1:nG
                    si = gIdx(k);
                    raw = double(dicomread(fileList{si}));
                    img = raw .* meta(si).slope + meta(si).intercept;
                    if meta(si).maskZero && all(raw(:) >= 0)
                        img(raw == 0) = NaN;
                    end
                    [sumVol, cntVol] = accumulateSliceImage( ...
                        sumVol, cntVol, img, meta(si), ...
                        min_X, min_Y, min_Z, voxel_size, rows, cols, depths);
                end
            end
        end

        Volume = NaN(rows, cols, depths, 'single');
        mask = cntVol > 0;
        Volume(mask) = single(sumVol(mask) ./ double(cntVol(mask)));
        clear sumVol cntVol mask Xg Yg;

    case "scattered"
        logMsg('Pripravujem dáta pre interpoláciu (scatteredInterpolant)...', true);
        all_X = zeros(totalPixels, 1);
        all_Y = zeros(totalPixels, 1);
        all_Z = zeros(totalPixels, 1);
        all_I = zeros(totalPixels, 1);

        ptr = 1;
        for bStart = 1:batchSize:num_files
            bEnd = min(num_files, bStart + batchSize - 1);
            batchFiles = fileList(bStart:bEnd);
            batchSlopes = [meta(bStart:bEnd).slope];
            batchIntercepts = [meta(bStart:bEnd).intercept];
            batchMaskZero = [meta(bStart:bEnd).maskZero];

            [batchImgs, useParallelRead] = readBatchDicomImages( ...
                batchFiles, batchSlopes, batchIntercepts, batchMaskZero, useParallelRead);

            for b = 1:numel(batchImgs)
                m = meta(bStart + b - 1);
                img = batchImgs{b};
                nPix = m.rows_img * m.cols_img;

                [C, R] = meshgrid(0:m.cols_img-1, 0:m.rows_img-1);
                X = m.pos(1) + C .* m.ps(2) .* m.row_dir(1) + R .* m.ps(1) .* m.col_dir(1);
                Y = m.pos(2) + C .* m.ps(2) .* m.row_dir(2) + R .* m.ps(1) .* m.col_dir(2);
                Z = m.pos(3) + C .* m.ps(2) .* m.row_dir(3) + R .* m.ps(1) .* m.col_dir(3);

                rng = ptr:(ptr + nPix - 1);
                all_X(rng) = X(:);
                all_Y(rng) = Y(:);
                all_Z(rng) = Z(:);
                all_I(rng) = img(:);
                ptr = ptr + nPix;
            end
            clear batchImgs;

            logMsg(sprintf('Načítavam snímky %d z %d...', bEnd, num_files), false);
        end

        finMask = isfinite(all_I);
        hasNaN = any(~finMask);
        if hasNaN
            all_I(~finMask) = 0;
        end

        logMsg('Vypočítavam interpoláciu medzi rezmi (tento krok môže trvať dlhšie)...', true);
        F = scatteredInterpolant(all_X, all_Y, all_Z, all_I, 'linear', 'none');
        clear all_X all_Y all_Z all_I;

        Volume = NaN(rows, cols, depths, 'single');
        [Xg, Yg] = meshgrid(x_vec, y_vec);
        interpLogStep = max(1, floor(depths / 25));

        for kz = 1:depths
            Volume(:, :, kz) = single(F(Xg, Yg, repmat(z_vec(kz), rows, cols)));
            if kz == 1 || kz == depths || mod(kz, interpLogStep) == 0
                logMsg(sprintf('Dopočítavam rez %d z %d...', kz, depths), false);
            end
        end

        if hasNaN
            logMsg('Normalizujem okraje tkaniva podľa platnej masky...', true);
            F.Values = double(finMask);
            for kz = 1:depths
                wSlice = F(Xg, Yg, repmat(z_vec(kz), rows, cols));
                vSlice = Volume(:, :, kz);
                ok = isfinite(vSlice) & isfinite(wSlice) & (wSlice >= 0.5);
                vOut = NaN(rows, cols, 'single');
                vOut(ok) = single(double(vSlice(ok)) ./ wSlice(ok));
                Volume(:, :, kz) = vOut;
            end
            clear finMask;
        end
end

x_vec = single(x_vec);
y_vec = single(y_vec);
z_vec = single(z_vec);

provenance = struct( ...
    'version', '1.2', ...
    'createdAt', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
    'patientIDs', {uniqueNonEmptyCell({meta.patientID})}, ...
    'studyUIDs', {uniqueNonEmptyCell({meta.studyUID})}, ...
    'studyDates', {uniqueNonEmptyCell({meta.studyDate})}, ...
    'frameOfRefUIDs', {uniqueNonEmptyCell({meta.frameOfRefUID})}, ...
    'manufacturers', {uniqueNonEmptyCell({meta.manufacturer})}, ...
    'seriesDescriptions', {uniqueNonEmptyCell({meta.seriesDesc})}, ...
    'imageTypes', {uniqueNonEmptyCell({meta.imageType})}, ...
    'isDerived', any([meta.isDerived]), ...
    'isQuantitative', ~logical(normalizeOrientations), ...
    'interpolationMethod', char(method), ...
    'smoothOblique', logical(smoothOblique), ...
    'normalizeOrientations', logical(normalizeOrientations), ...
    'maskZeroBackground', char(maskZeroMode), ...
    'zeroMaskedSlices', nnz([meta.maskZero]), ...
    'missingPixelSpacingCount', nnz(~[meta.hasValidPS]), ...
    'voxelSizeMm', double(voxel_size), ...
    'numInputFiles', num_files, ...
    'sourceSets', {{}}, ...
    'filterSpec', struct());

logMsg('3D model bol zostavený.', true);
end

function pool = tryGetThreadPool(numFiles, logMsg)
    pool = [];
    if numFiles < 20 || exist('parpool', 'file') ~= 2
        return;
    end
    try
        pool = gcp('nocreate');
        if isempty(pool)
            logMsg('Inicializujem viacvláknové spracovanie...', true);
            pool = parpool('Threads');
        end
    catch
        pool = [];
    end
end

function hasGpu = checkGpuAvailable()
    hasGpu = false;
    try
        hasGpu = exist('canUseGPU', 'file') == 2 && canUseGPU();
    catch
        hasGpu = false;
    end
end

function [runOnGpu, zBatch] = chooseGpuBatch(stack3D, rows, cols, depths, hasNaN)
    if nargin < 5
        hasNaN = false;
    end
    runOnGpu = false;
    zBatch = min(32, depths);
    try
        gDev = gpuDevice();
        availMem = double(gDev.AvailableMemory);
        stackBytes = double(numel(stack3D)) * 4;
        if hasNaN
            stackBytes = stackBytes * 2;
        end
        batchBytes = double(rows) * double(cols) * double(zBatch) * 4 * 6;
        if availMem > (stackBytes + batchBytes) * 1.5
            runOnGpu = true;
        else
            zBatch = min(8, depths);
            batchBytes = double(rows) * double(cols) * double(zBatch) * 4 * 6;
            if availMem > (stackBytes + batchBytes) * 1.5
                runOnGpu = true;
            end
        end
    catch
        runOnGpu = false;
    end
end

function m = readSingleDicomHeader(fname, fallbackZ)
    try
        info = dicominfo(fname);
    catch ME
        error('PlanesToVolume:InvalidDicom', ...
            'Nepodarilo sa prečítať DICOM súbor "%s": %s', fname, ME.message);
    end

    slope = 1;
    intercept = 0;
    if isfield(info, 'RescaleSlope') && ~isempty(info.RescaleSlope) ...
            && isfinite(info.RescaleSlope) && info.RescaleSlope ~= 0
        slope = double(info.RescaleSlope);
    end
    if isfield(info, 'RescaleIntercept') && ~isempty(info.RescaleIntercept) ...
            && isfinite(info.RescaleIntercept)
        intercept = double(info.RescaleIntercept);
    end

    if isfield(info, 'ImageOrientationPatient') && numel(info.ImageOrientationPatient) >= 6
        ori = double(reshape(info.ImageOrientationPatient(1:6), 6, 1));
    else
        ori = [1; 0; 0; 0; 1; 0];
    end

    row_dir = ori(1:3);
    col_dir = ori(4:6);
    rn = norm(row_dir);
    cn = norm(col_dir);
    if rn > 0
        row_dir = row_dir / rn;
    else
        row_dir = [1; 0; 0];
    end
    if cn > 0
        col_dir = col_dir / cn;
    else
        col_dir = [0; 1; 0];
    end
    normal = cross(row_dir, col_dir);
    nn = norm(normal);
    if nn > 0
        normal = normal / nn;
    else
        normal = [0; 0; 1];
    end

    if isfield(info, 'ImagePositionPatient') && numel(info.ImagePositionPatient) >= 3
        pos = double(reshape(info.ImagePositionPatient(1:3), 3, 1));
    else
        pos = [0; 0; fallbackZ];
    end

    hasValidPS = false;
    if isfield(info, 'PixelSpacing') && numel(info.PixelSpacing) >= 2
        ps = double(reshape(info.PixelSpacing(1:2), 2, 1));
        hasValidPS = all(isfinite(ps)) && all(ps > 0);
    elseif isfield(info, 'ImagerPixelSpacing') && numel(info.ImagerPixelSpacing) >= 2
        ps = double(reshape(info.ImagerPixelSpacing(1:2), 2, 1));
        hasValidPS = all(isfinite(ps)) && all(ps > 0);
    else
        ps = [1; 1];
    end
    if ~hasValidPS
        ps = [1; 1];
    end

    if isfield(info, 'Rows') && isfield(info, 'Columns') ...
            && ~isempty(info.Rows) && ~isempty(info.Columns)
        rows_img = double(info.Rows);
        cols_img = double(info.Columns);
    else
        tmpImg = dicomread(fname);
        [rows_img, cols_img] = size(tmpImg);
    end

    cCorners = [0, cols_img - 1, 0, cols_img - 1];
    rCorners = [0, 0, rows_img - 1, rows_img - 1];
    cx = pos(1) + cCorners * ps(2) * row_dir(1) + rCorners * ps(1) * col_dir(1);
    cy = pos(2) + cCorners * ps(2) * row_dir(2) + rCorners * ps(1) * col_dir(2);
    cz = pos(3) + cCorners * ps(2) * row_dir(3) + rCorners * ps(1) * col_dir(3);

    isDerived = isfield(info, 'ImageType') && ~isempty(info.ImageType) ...
        && startsWith(upper(strtrim(string(info.ImageType))), "DERIVED");

    m = struct( ...
        'ori', [row_dir; col_dir], ...
        'row_dir', row_dir, ...
        'col_dir', col_dir, ...
        'normal', normal, ...
        'pos', pos, ...
        'ps', ps, ...
        'hasValidPS', hasValidPS, ...
        'slope', slope, ...
        'intercept', intercept, ...
        'isDerived', isDerived, ...
        'maskZero', false, ...
        'patientID', readHeaderString(info, 'PatientID'), ...
        'studyUID', readHeaderString(info, 'StudyInstanceUID'), ...
        'studyDate', readHeaderString(info, 'StudyDate'), ...
        'frameOfRefUID', readHeaderString(info, 'FrameOfReferenceUID'), ...
        'manufacturer', readHeaderString(info, 'Manufacturer'), ...
        'seriesDesc', readHeaderString(info, 'SeriesDescription'), ...
        'imageType', readHeaderString(info, 'ImageType'), ...
        'rows_img', rows_img, ...
        'cols_img', cols_img, ...
        'minX', min(cx), 'maxX', max(cx), ...
        'minY', min(cy), 'maxY', max(cy), ...
        'minZ', min(cz), 'maxZ', max(cz));
end

function s = readHeaderString(info, fieldName)
    s = '';
    if isfield(info, fieldName) && ~isempty(info.(fieldName))
        s = char(strtrim(string(info.(fieldName))));
    end
end

function out = uniqueNonEmptyCell(rawCells)
    sv = strtrim(string(rawCells));
    sv = sv(~ismissing(sv) & strlength(sv) > 0);
    if isempty(sv)
        out = {};
    else
        out = cellstr(unique(sv, 'stable'));
    end
end

function [imgs, useParallelRead] = readBatchDicomImages(batchFiles, batchSlopes, batchIntercepts, batchMaskZero, useParallelRead)
    nBatch = numel(batchFiles);
    imgs = cell(nBatch, 1);

    if useParallelRead && nBatch >= 4
        try
            parfor b = 1:nBatch
                raw = double(dicomread(batchFiles{b}));
                img = raw .* batchSlopes(b) + batchIntercepts(b);
                if batchMaskZero(b) && all(raw(:) >= 0)
                    img(raw == 0) = NaN;
                end
                imgs{b} = img;
            end
            return;
        catch
            useParallelRead = false;
        end
    end

    for b = 1:nBatch
        raw = double(dicomread(batchFiles{b}));
        img = raw .* batchSlopes(b) + batchIntercepts(b);
        if batchMaskZero(b) && all(raw(:) >= 0)
            img(raw == 0) = NaN;
        end
        imgs{b} = img;
    end
end

function mode = normalizeMaskZeroMode(raw)
    if islogical(raw) || isnumeric(raw)
        if raw
            mode = "on";
        else
            mode = "off";
        end
        return;
    end
    key = lower(strtrim(string(raw)));
    switch key
        case {"auto", ""}
            mode = "auto";
        case {"on", "true", "yes", "1"}
            mode = "on";
        case {"off", "false", "no", "0"}
            mode = "off";
        otherwise
            mode = "auto";
    end
end

function method = normalizeInterpMethod(raw)
    if islogical(raw) || isnumeric(raw)
        if raw
            method = "scattered";
        else
            method = "none";
        end
        return;
    end

    key = lower(strtrim(string(raw)));
    switch key
        case {"vypnutá", "vypnuta", "none", "off", ""}
            method = "none";
        case {"trilineárne splatovanie", "trilinearne splatovanie", "trilinear", "splat"}
            method = "trilinear";
        case {"griddedinterpolant", "gridded"}
            method = "gridded";
        case {"scatteredinterpolant", "scattered"}
            method = "scattered";
        otherwise
            error('PlanesToVolume:UnknownMethod', ...
                'Neznáma metóda interpolácie "%s". Povolené: vypnutá, trilineárne splatovanie, griddedInterpolant, scatteredInterpolant.', raw);
    end
end

function [sumVol, wVol] = accumulateSliceTrilinear(sumVol, wVol, img, m, min_X, min_Y, min_Z, voxel_size, rows, cols, depths)
    [C, R] = meshgrid(0:m.cols_img-1, 0:m.rows_img-1);

    X = m.pos(1) + C .* m.ps(2) .* m.row_dir(1) + R .* m.ps(1) .* m.col_dir(1);
    Y = m.pos(2) + C .* m.ps(2) .* m.row_dir(2) + R .* m.ps(1) .* m.col_dir(2);
    Z = m.pos(3) + C .* m.ps(2) .* m.row_dir(3) + R .* m.ps(1) .* m.col_dir(3);

    vals = img(:);
    fin = isfinite(vals);
    if ~any(fin)
        return;
    end
    vals = vals(fin);

    fx = max(1, min((X(fin) - min_X) / voxel_size + 1, cols));
    fy = max(1, min((Y(fin) - min_Y) / voxel_size + 1, rows));
    fz = max(1, min((Z(fin) - min_Z) / voxel_size + 1, depths));

    ix0 = floor(fx); iy0 = floor(fy); iz0 = floor(fz);
    ix1 = min(ix0 + 1, cols);
    iy1 = min(iy0 + 1, rows);
    iz1 = min(iz0 + 1, depths);

    wx1 = fx - ix0; wx0 = 1 - wx1;
    wy1 = fy - iy0; wy0 = 1 - wy1;
    wz1 = fz - iz0; wz0 = 1 - wz1;

    iyList = {iy0, iy1};
    ixList = {ix0, ix1};
    izList = {iz0, iz1};
    wyList = {wy0, wy1};
    wxList = {wx0, wx1};
    wzList = {wz0, wz1};

    for a = 1:2
        for b = 1:2
            wyx = wyList{a} .* wxList{b};
            for c = 1:2
                w = wyx .* wzList{c};
                nz = w > 1e-6;
                if ~any(nz)
                    continue;
                end
                lin_idx = sub2ind([rows, cols, depths], iyList{a}(nz), ixList{b}(nz), izList{c}(nz));
                wnz = w(nz);
                [uIdx, ~, ic] = unique(lin_idx);
                sumVol(uIdx) = sumVol(uIdx) + accumarray(ic, vals(nz) .* wnz);
                wVol(uIdx) = wVol(uIdx) + single(accumarray(ic, wnz));
            end
        end
    end
end

function [sumVol, cntVol] = accumulateSliceImage(sumVol, cntVol, img, m, min_X, min_Y, min_Z, voxel_size, rows, cols, depths)
    [C, R] = meshgrid(0:m.cols_img-1, 0:m.rows_img-1);

    X = m.pos(1) + C .* m.ps(2) .* m.row_dir(1) + R .* m.ps(1) .* m.col_dir(1);
    Y = m.pos(2) + C .* m.ps(2) .* m.row_dir(2) + R .* m.ps(1) .* m.col_dir(2);
    Z = m.pos(3) + C .* m.ps(2) .* m.row_dir(3) + R .* m.ps(1) .* m.col_dir(3);

    idx_X = max(1, min(round((X(:) - min_X) / voxel_size) + 1, cols));
    idx_Y = max(1, min(round((Y(:) - min_Y) / voxel_size) + 1, rows));
    idx_Z = max(1, min(round((Z(:) - min_Z) / voxel_size) + 1, depths));

    lin_idx = sub2ind([rows, cols, depths], idx_Y, idx_X, idx_Z);
    vals = img(:);
    fin = isfinite(vals);
    if ~any(fin)
        return;
    end
    lin_idx = lin_idx(fin);
    vals = vals(fin);

    [uIdx, ~, ic] = unique(lin_idx);
    sumVol(uIdx) = sumVol(uIdx) + accumarray(ic, vals);
    cntVol(uIdx) = cntVol(uIdx) + uint16(accumarray(ic, 1));
end

function groups = groupParallelSlices(meta)
    n = numel(meta);
    groups = {};
    for i = 1:n
        placed = false;
        mi = meta(i);
        for g = 1:numel(groups)
            ref = meta(groups{g}(1));
            if ref.rows_img == mi.rows_img && ref.cols_img == mi.cols_img ...
                    && max(abs(ref.ori - mi.ori)) <= 1e-3 ...
                    && max(abs(ref.ps - mi.ps)) <= 1e-3
                d = mi.pos - ref.pos;
                s = dot(d, ref.normal);
                perpErr = norm(d - s * ref.normal);
                if perpErr <= 0.5 * min(ref.ps)
                    groups{g}(end+1) = i; %#ok<AGROW>
                    placed = true;
                    break;
                end
            end
        end
        if ~placed
            groups{end+1} = i; %#ok<AGROW>
        end
    end
end

function [s_unique, stack3D, useParallelRead] = buildUniqueStack(fileList, meta, gIdx, s_vals, rows_img, cols_img, useParallelRead, batchSize)
    nG = numel(gIdx);
    uCount = 0;
    s_unique = zeros(nG, 1);
    sumStack = zeros(rows_img, cols_img, nG);
    cntStack = zeros(rows_img, cols_img, nG, 'uint16');

    parFlag = useParallelRead && nG >= 8;

    for bStart = 1:batchSize:nG
        bEnd = min(nG, bStart + batchSize - 1);
        idxSlice = gIdx(bStart:bEnd);
        batchFiles = fileList(idxSlice);
        batchSlopes = [meta(idxSlice).slope];
        batchIntercepts = [meta(idxSlice).intercept];
        batchMaskZero = [meta(idxSlice).maskZero];

        [batchImgs, parFlag] = readBatchDicomImages(batchFiles, batchSlopes, batchIntercepts, batchMaskZero, parFlag);

        for b = 1:numel(batchImgs)
            k = bStart + b - 1;
            img = batchImgs{b};
            fin = isfinite(img);
            if uCount == 0 || abs(s_vals(k) - s_unique(uCount)) > 1e-5
                uCount = uCount + 1;
                s_unique(uCount) = s_vals(k);
                tmp = zeros(rows_img, cols_img);
                tmp(fin) = img(fin);
                sumStack(:, :, uCount) = tmp;
                cntStack(:, :, uCount) = uint16(fin);
            else
                curS = sumStack(:, :, uCount);
                curC = cntStack(:, :, uCount);
                curS(fin) = curS(fin) + img(fin);
                curC(fin) = curC(fin) + uint16(1);
                sumStack(:, :, uCount) = curS;
                cntStack(:, :, uCount) = curC;
            end
        end
        clear batchImgs;
    end

    if useParallelRead && nG >= 8 && ~parFlag
        useParallelRead = false;
    end

    s_unique = s_unique(1:uCount);
    stack3D = NaN(rows_img, cols_img, uCount);
    for u = 1:uCount
        cU = cntStack(:, :, u);
        mU = cU > 0;
        sU = sumStack(:, :, u);
        outU = NaN(rows_img, cols_img);
        outU(mU) = sU(mU) ./ double(cU(mU));
        stack3D(:, :, u) = outU;
    end
end

function vec = buildAxisVector(vMin, vMax, step)
    if vMax > vMin
        nSteps = ceil((vMax - vMin) / step);
        vec = vMin + (0:nSteps) * step;
    else
        vec = vMin;
    end
end

function [gains, useParallelRead] = computeOrientationGains( ...
        fileList, meta, groups, min_X, max_X, min_Y, max_Y, min_Z, max_Z, ...
        voxel_size, useParallelRead, batchSize, logMsg)
    nGroups = numel(groups);
    gains = ones(1, nGroups);
    if nGroups < 2
        return;
    end

    logMsg(sprintf('Vyrovnávam jas medzi %d orientáciami...', nGroups), true);

    groupSizes = cellfun(@numel, groups);
    [~, gRef] = max(groupSizes);

    maxSpan = max([max_X - min_X, max_Y - min_Y, max_Z - min_Z]);
    if ~isfinite(maxSpan) || maxSpan <= 0
        return;
    end
    cStep = max(voxel_size, maxSpan / 32);
    cx_vec = buildAxisVector(min_X, max_X, cStep);
    cy_vec = buildAxisVector(min_Y, max_Y, cStep);
    cz_vec = buildAxisVector(min_Z, max_Z, cStep);
    cCols = numel(cx_vec);
    cRows = numel(cy_vec);
    cDepths = numel(cz_vec);

    coarseVols = cell(1, nGroups);
    fgThr = zeros(1, nGroups);
    p99Vals = zeros(1, nGroups);

    for g = 1:nGroups
        gIdx = groups{g};
        nG = numel(gIdx);
        cSum = zeros(cRows, cCols, cDepths, 'double');
        cCnt = zeros(cRows, cCols, cDepths, 'uint16');

        for bStart = 1:batchSize:nG
            bEnd = min(nG, bStart + batchSize - 1);
            idxSlice = gIdx(bStart:bEnd);
            [batchImgs, useParallelRead] = readBatchDicomImages( ...
                fileList(idxSlice), [meta(idxSlice).slope], [meta(idxSlice).intercept], [meta(idxSlice).maskZero], useParallelRead);
            for b = 1:numel(batchImgs)
                [cSum, cCnt] = accumulateSliceImage( ...
                    cSum, cCnt, batchImgs{b}, meta(idxSlice(b)), ...
                    min_X, min_Y, min_Z, cStep, cRows, cCols, cDepths);
            end
            clear batchImgs;
        end

        cVol = NaN(cRows, cCols, cDepths, 'single');
        mask = cCnt > 0;
        if any(mask(:))
            cVol(mask) = single(cSum(mask) ./ double(cCnt(mask)));
            [fgThr(g), p99Vals(g)] = estimateFgThreshold(cVol(mask));
        end
        coarseVols{g} = cVol;
        clear cSum cCnt mask;
    end

    vRef = coarseVols{gRef};
    finRef = isfinite(vRef);
    fgRef = vRef(finRef & vRef > fgThr(gRef));
    medRef = NaN;
    if ~isempty(fgRef)
        medRef = double(median(fgRef));
    end

    for g = 1:nGroups
        if g == gRef
            continue;
        end
        vG = coarseVols{g};
        finG = isfinite(vG);
        ovMask = finRef & finG ...
            & (vRef > fgThr(gRef)) & (vG > fgThr(g)) ...
            & (vRef .* vG > 0) ...
            & (abs(vG) > 1e-3 * max(1, abs(p99Vals(g))));

        gain = 1;
        if nnz(ovMask) >= 20
            ratios = double(vRef(ovMask)) ./ double(vG(ovMask));
            ratios = ratios(isfinite(ratios) & ratios > 0.1 & ratios < 10);
            if ~isempty(ratios)
                gain = median(ratios);
            end
        else
            fgG = vG(finG & vG > fgThr(g));
            if ~isempty(fgG) && isfinite(medRef) && medRef > 0
                medG = double(median(fgG));
                if isfinite(medG) && medG > 0
                    gain = medRef / medG;
                end
            end
        end

        gains(g) = min(max(gain, 0.2), 5.0);
    end
end

function [fgThr, p99Val] = estimateFgThreshold(vals)
    v = double(vals(:));
    v = v(isfinite(v));
    if isempty(v)
        fgThr = 0;
        p99Val = 1;
        return;
    end
    n = numel(v);
    if n > 200000
        v = v(round(linspace(1, n, 200000)));
        n = numel(v);
    end
    v = sort(v);
    vMin = v(1);
    p99Idx = max(1, min(n, ceil(0.99 * n)));
    p99Val = v(p99Idx);
    if p99Val > vMin
        fgThr = vMin + 0.20 * (p99Val - vMin);
    else
        fgThr = vMin - 1;
    end
end

function restorePointer(fig, prevPointer)
    if ~isempty(fig) && isgraphics(fig)
        fig.Pointer = prevPointer;
    end
end
