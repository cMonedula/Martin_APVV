function [sourceContent,sourcePath,inputName,volumeContent,volumePath,volumeName] = loadSourceData(progress_message_handle)
%LOADSOURCEDATA does exactly what it says on the tin
%   Detailed explanation goes here

arguments
    progress_message_handle = false
end

    function logMsg(msg)
        if nargin >= 1
            if ~isempty(progress_message_handle) && isgraphics(progress_message_handle)
                progress_message_handle.Text = msg;
                drawnow;
            else
                disp(msg); % pri zavolani bez appky sa to vypise do command window
            end
        end
    end

sourceContent = []; % podpriecinky sourceData
sourcePath = ''; % adresa odkazujuca na sourceData 
inputName = [];
volumeContent = []; % ulozene rekonstruovane modely v savedData
volumePath = ''; % adresa na savedData
volumeName = [];

%% uvodny check priecinkov na data

if ~isfolder('savedData')
    mkdir('savedData');
end
if ~isfolder('sourceData')
    mkdir('sourceData');
end

if isfolder('sourceData')
    sourcePath = string(fullfile(pwd, 'sourceData'));
end
if isfolder('savedData')
    volumePath = string(fullfile(pwd, 'savedData'));
end

sourceContent = dir('sourceData');
sourceContent = sourceContent([sourceContent.isdir] & ~ismember({sourceContent.name}, {'.', '..'}));
sourceCount = numel(sourceContent);

if sourceCount > 0
    inputName = strings(1, sourceCount);
    for i = 1:sourceCount
        sourcePath = string(sourceContent(i).folder);
        inputName(i) = string(sourceContent(i).name);
    end
    logMsg("Vstupné dáta úspešne načítané.");
end

volumeContent = dir(fullfile('savedData', '*.mat'));
volumeContent = volumeContent(~[volumeContent.isdir]);
volumeCount = numel(volumeContent);

if volumeCount > 0
    volumeName = strings(1, volumeCount);
    for i = 1:volumeCount
        volumePath = string(volumeContent(i).folder);
        volumeName(i) = erase(string(volumeContent(i).name), ".mat");
    end
    logMsg("Uložené modely boli úspešne načítané.");
end

if sourceCount == 0 && volumeCount == 0
    logMsg("Vstupné dáta neboli úspešne načítané. Naplňte vstupný priečinok sourceData DICOM snímkami rozdelenými do podpriečinkov a znovu spustite ich načítavanie.");
elseif sourceCount == 0
    logMsg("Uložené modely boli úspešne načítané.");
else
    logMsg("Dáta pripravené.");
end
end

