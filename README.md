# Vizualizácia MRI dát

Verzia 1.2 (predbežné vydanie na vetve `dev_R2026a`) zostavuje 3D modely priamo z pozičných metadát DICOM súborov (systém LPS) bez manuálnej koregistrácie. Prístup vychádza zo skriptu MRI Slice Viewer od R. Ouwerkerka[^1]. Grafické rozhranie v `kod/userInterface.mlapp` oddeľuje rozloženie prvkov od výpočtovej, zobrazovacej a obslužnej logiky rozdelenej do podpriečinkov `compute/`, `compute/visualizer/` a `interfaceComponents/`.

## Prerekvizity

- MATLAB R2023b a novšia (aplikácia sa vyvíja na verzii R2026a; komponenty `uicolorpicker`, `uislider.Step` a dvojbežcový rozsahový posuvník `uislider(..., 'range')` pribudli vo verzii R2023b[^2])
- **Image Processing Toolbox** (povinný pre `dicominfo` a `dicomread`)
- **Parallel Computing Toolbox** (voliteľný, odporúčaný): zabezpečuje viacvláknové čítanie DICOM hlavičiek a snímok cez `parpool('Threads')` pri 20 a viac súboroch a akceleráciu metódy `griddedInterpolant` na GPU NVIDIA CUDA v presnosti `single` (FP32) po dávkach podľa voľnej VRAM. Bez tohto toolboxu alebo bez kompatibilnej GPU skript automaticky použije výpočet na CPU.

Medical Imaging Toolbox nie je potrebný.

## Rýchly prehľad

- **Tvorba a uloženie modelu:** vytvorte lokálny klon repozitára, otvorte `kod/userInterface.mlapp` v App Designeri, naplňte priečinok `sourceData` podpriečinkami s DICOM snímkami, vyberte sady, prípadne filtrujte snímky podľa metadát, vytvorte model a uložte ho do `savedData`.
- **Prekladanie uložených modelov:** na záložke `Zobrazenie` vyberte hlavný a preložený model zo `savedData` a stlačte `Zobraziť vybrané modely`.

## Ako začať

Otvorte súbor `kod/userInterface.mlapp` a spustite ho cez App Designer (`Run` alebo `F5`). Ak aplikácia nenájde podpriečinky `sourceData` a `savedData`, funkcia `loadSourceData.m` ich automaticky vytvorí. Pri prázdnom priečinku `sourceData` sa na stavovom riadku zobrazí upozornenie; uložené modely v `savedData` sa načítajú aj vtedy.

Používateľské rozhranie obsahuje popisky a nápovedy priamo pri ovládacích prvkoch. Nasledujúce snímky zachytávajú základné rozloženie pred doplnením novších ovládacích prvkov (filtrovania podľa metadát, rozsahového posuvníka prahu, zaškrtávacích polí spracovania a ortogonálnych rezov).

<img width="1459" height="1096" alt="gui" src="https://github.com/user-attachments/assets/12e65e03-90f5-4385-ba2e-fa7e7eed2ca6" />

### Ľavý panel: záložka `Načítanie snímok`

1. **Horná lišta:** a) opätovné načítanie obsahu `sourceData` a `savedData` (`refreshSourceDataUI.m`), b) prekreslenie 3D zobrazenia, c) vymazanie načítaných modelov z pamäte a vyčistenie grafu (ikona koša, `clearModelBuffers.m`).
2. **`Dostupné sady snímok`:** zoznam podpriečinkov v `sourceData`. Podporuje viacnásobný výber pomocou klávesov `Shift` alebo `Ctrl`.
3. **Filtrovanie snímok:** uplatňuje sa iba momentálne aktívna záložka (`resolveSliceFilter.m`).
   - **Podľa metadát** (`scanDicomMetadata.m`, `filterDicomFiles.m`): umožní vyfiltrovať viacechové alebo viackanálové sady podľa parametrov `EchoTime (TE)`, `RepetitionTime (TR)`, `InversionTime (TI)`, `ImageType`, `SeriesDescription` alebo `Channel` s medzipamäťou hlavičiek. Tlačidlo náhľadu otvorí 2D kontrolný rez (`previewFilteredSlice.m`).
   - **Podľa poradia snímok** (`Start`, `Step`, `Stop`): záložné filtrovanie nad prirodzene utriedenými súbormi. Ak polia zostanú prázdne, použije sa celý rozsah `1:end` s krokom 1.
4. **`Interpolácia` a voľby spracovania:** tlačidlo `Vytvoriť model` (`createModelFromSelection.m`) spustí `PlanesToVolume.m` s jednou z troch metód:
   - `vypnutá`: priame ukladanie rezov bez interpolácie (vhodné pri kvantitatívnych mapách T1/T2/T2* a prekladaní);
   - `griddedInterpolant`: štruktúrovaná interpolácia paralelných zásobníkov podľa orientácie rovín s voliteľnou akceleráciou na CUDA GPU (FP32) a automatickým návratom na CPU;
   - `scatteredInterpolant`: všeobecná 3D interpolácia pre neštruktúrované alebo rôzne orientované rezy.
5. **Doplňujúce zaškrtávacie polia:**
   - **Vyhladiť šikmé rezy:** pri metóde `vypnutá` zapne lokálne trilineárne splatovanie bodov do 8 susedných voxelov na vyplnenie drobných medzier pri mierne šikmých rezoch.
   - **Vyrovnať jas medzi orientáciami:** multiplikatívne zosúladí intenzity pri spájaní viacerých anatomických orientácií (napríklad SWI). Ak je voľba zapnutá pri odvodenej kvantitatívnej mape (`ImageType` obsahuje `DERIVED`), aplikácia zobrazí varovný dialóg s možnosťou vyrovnanie pred výpočtom vypnúť.

### Presnosť spracovania, bezpečnosť a ukladanie

- **Fyzikálne intenzity a maskovanie pozadia:** `PlanesToVolume.m` uplatňuje DICOM tagy `RescaleSlope` a `RescaleIntercept`. V odvodených mapách `DERIVED` s `RescaleIntercept == 0` mení nulové pozadie na `NaN` a pri interpolácii normalizuje okraje podľa masky platných dát (`valDen >= 0,5`), aby nulové pozadie nesťahovalo hodnoty na okraji tkaniva nadol.
- **Kontroly metadát a stability:** pri chýbajúcom údaji `PixelSpacing` alebo pri nezhode `PatientID`, `StudyInstanceUID` či `FrameOfReferenceUID` (`checkSpatialCompatibility.m`, zohľadňuje generovanie samostatného `FrameOfReferenceUID` pre každú sériu pri skeneroch Bruker) sa používateľ musí rozhodnúť pred pokračovaním. Ochrana pamäte obmedzuje mriežku na 250 mil. voxelov a zámok `acquireUiLock.m` bráni súbežnému spusteniu viacerých operácií.
- **Formát `.mat` verzie 2:** funkcia `saveModelToFile.m` ukladá `formatVersion = 2`, maticu `Volume` typu `single`, jednorozmerné súradnice `x_vec`, `y_vec` a `z_vec` a štruktúru `metadata` s údajmi o pôvode modelu; pred prepísaním existujúceho súboru pýta potvrdenie. Načítanie (`loadSavedModels.m`) upozorní na staršie neoverziované súbory a pri prekladaní dvoch modelov overí zhodu metadát aj prekrytie 3D ohraničujúcich kvádrov.

> [!TIP]
> Pri kvantitatívnych mapách T1/T2/T2* nechajte interpoláciu **vypnutú** aj **Vyrovnať jas medzi orientáciami** odznačené, aby sa namerané hodnoty v `ms` nezmenili.

<img width="377" height="1000" alt="ui1" src="https://github.com/user-attachments/assets/55d7a5c5-e42f-4506-b842-a0ca5cf1b5e0" />

## Zobrazenie a nastavenia modelov

Na záložke `Zobrazenie` vyberiete hlavný `Model` a voliteľný `Model na preloženie`. Tlačidlo `Zobraziť vybrané modely` načíta zvolené súbory zo `savedData` a prepíše neuložený model vytvorený na záložke `Načítanie snímok`.

Spodný panel obsahuje tri záložky: `Nastavenia modelu`, `Nastavenia zobrazenia preloženého modelu` a `Ovládanie okna`.

- **Vykresľovacia metóda:** dispečer `modelVisualizer.m` prepína medzi tromi modulmi:
  - `scatter` (`modelVisualizerScatter.m`): vykreslenie cez `scatter3` s voliteľným markerom a veľkosťou bodov;
  - `patch` (`modelVisualizerPatch.m`): rýchle bodové vykreslenie s jednotnou veľkosťou bodov;
  - `surf` (`modelVisualizerSurf.m`): textúrované ortogonálne rezy v plnom rozlíšení s nezávislými farebnými škálami pre hlavný a preložený model.
  Pri zmene metódy funkcia `syncRenderMethodControls.m` vypína nepoužívané prvky (pri `surf` sú vypnuté `Veľkosť bodov`, `Marker` aj `Culling`).
- **Intervalový maskovací prah:** `computeModelStats.m` počíta farebnú škálu `clim` z 1. až 99. percentilu na potlačenie odľahlých hodnôt, kým rozsah posuvníka a číselníkov pokrýva celý interval `[vMin, vMax]` s uzavretou hranicou `[dolný, horný]`, takže horné 1 % dát sa neodrezáva.
- **Ortogonálne rezy v záložke `Ovládanie okna`:** prvky `Rez X (RL)`, `Rez Y (AP)`, `Rez Z (FH)`, `Hrúbka ± (mm)` a `Obnoviť celý objem` riadi `syncSliceControls.m` a okamžité aktualizácie bez `cla()` vykonáva `applyQuickViewUpdate.m`. Súradnice sú v `mm` a zosúladené pre hlavný aj preložený model naraz:
  - **Hustý `surf`:** kreslí najviac tri ostré nepriehľadné rezy (`alpha = 1,0`). Ak sú všetky tri zaškrtávacie polia vypnuté, zobrazia sa tri stredové rezy. Pri hrúbke `0 mm` sa použije najbližší rez, pri hrúbke `> 0 mm` priemer cez vrstvu s vynechaním `NaN` (thick-slab MPR). Pri súčasnom zobrazení dvoch `surf` modelov používa preložený model priehľadnosť `0,72` a obojstranný mikroposun `± 0,02` kroku voxelu proti preblikovaniu plôch.
  - **`scatter` a `patch`:** pri vypnutých osiach zobrazia celý 3D objem; pri jednej až troch zapnutých osiach vytvoria zjednotenie (kríž rezov `poloha ± Δ mm`) aktualizované priamo na existujúcich grafických objektoch.
- **Ďalšie parametre:** `Culling`, `Farebnosť modelu`, `Marker`, `Veľkosť bodov`, `Viditeľnosť` a `Farba pozadia`.

## Automatické testy

V priečinku `kod/` spustite v príkazovom riadku MATLABu:

```matlab
runTests
```

Sada `kod/runTests.m` vykoná 11 bezhlavých regresných testov (`fileSortingAndSkips`, `PlanesToVolume`, `computeModelStats`, `saveAndLoadModels`, `visualizers`, `uiLock`, `metadataFilter`, `orientationNorm`, `boundaryZeroMask`, `provenanceCompat`, `orthogonalSlices`).

## Štruktúra priečinka `kod`

- `kod/`
  - `userInterface.mlapp` (grafické rozhranie v App Designeri)
  - `runTests.m` (11 regresných testov bez otvárania GUI)
  - `compute/`
    - `PlanesToVolume.m` (rekonštrukcia 3D objemu, normalizácia okrajov a vyrovnanie jasu)
    - `scanDicomMetadata.m` (načítanie a cache DICOM hlavičiek)
    - `filterDicomFiles.m` (filtrovanie podľa metadát a záložného poradia)
    - `checkSpatialCompatibility.m` (kontrola metadát a 3D prieniku modelov)
    - `computeModelStats.m` (štatistiky, percentily a hustota objemu)
    - `visualizer/`
      - `modelVisualizer.m` (dispečer vykresľovacích metód)
      - `modelVisualizerScatter.m`, `modelVisualizerPatch.m`, `modelVisualizerSurf.m` (zásuvné moduly vykresľovania)
      - `prepareVisualizerData.m` (súradnice, maska, farby, culling a výber vrstvy pre kríž rezov)
  - `interfaceComponents/`
    - `acquireUiLock.m` (ochrana pred opätovným spustením dlhých akcií)
    - `applyQuickViewUpdate.m` (rýchle aktualizácie pozadia, viditeľnosti, bodov a rezov)
    - `clearModelBuffers.m` (čistenie načítaných modelov)
    - `createModelFromSelection.m` (tvorba modelu, kontroly `PixelSpacing`, metadát a poistka pri `DERIVED` mapách)
    - `loadSavedModels.m` (načítanie `.mat` v2 a kontrola kompatibility pri preložení)
    - `loadSourceData.m` (vytvorenie a načítanie priečinkov `sourceData` a `savedData`)
    - `previewFilteredSlice.m` (2D náhľad vyfiltrovaného rezu)
    - `redrawModelView.m` (úplné prekreslenie `app.UIAxes`)
    - `refreshSourceDataUI.m` (obnovenie zoznamov a stavového riadka pri štarte a refreši)
    - `resolveSliceFilter.m` (výber filtra podľa aktívnej záložky)
    - `saveModelToFile.m` (uloženie modelu vo formáte `.mat` verzie 2)
    - `syncMetadataFilterUI.m` (synchronizácia ponúk filtrovania podľa metadát)
    - `syncRenderMethodControls.m` (zapínanie a vypínanie ovládacích prvkov podľa metódy vykresľovania)
    - `syncSliceControls.m` (synchronizácia polôh a hrúbky ortogonálnych rezov)
  - `docs/source/DrawImageSlice3D.m` (archívny referenčný skript)
  - `guiResources/` (ikony rozhrania)
  - `sourceData/`
    - priečinok obsahujúci DICOM snímky
      - `01.dcm`, `02.dcm`, `03.dcm`… (na názve súborov nezáleží, snímky musia mať kompletné pozičné metadáta)
  - `savedData/`
    - `meno.mat` (uložené modely pomenované používateľom)

## Hlásenie chýb a návrhy

- [Otvorte issue v repozitári](https://github.com/cMonedula/Martin_APVV/issues).
- Kontaktujte autora cez GitHub profil.

[^1]: Ronald Ouwerkerk (2026). MRI slice viewer (https://www.mathworks.com/matlabcentral/fileexchange/27869-mri-slice-viewer), MATLAB Central File Exchange. Retrieved July 4, 2026.
[^2]: Compatibility Between Different Releases of App Designer (https://www.mathworks.com/help/matlab/creating_guis/compatibility-between-different-releases-of-app-designer.html), MATLAB Help Center. Retrieved July 6, 2026.
