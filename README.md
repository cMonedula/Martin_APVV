# Vizualizácia MRI dát

Verzia 1.1 zostavuje 3D modely priamo z pozičných metadát DICOM súborov bez manuálnej koregistrácie. Prístup vychádza zo skriptu MRI Slice Viewer od R. Ouwerkerka[^1]. Grafické rozhranie v `userInterface.mlapp` oddeľuje rozloženie prvkov od výpočtovej a zobrazovacej logiky, ktorá je rozdelená do samostatných `.m` súborov.

## Prerekvizity

- MATLAB R2023b a novšia (aplikácia sa vyvíja na verzii R2026a; komponenty `uicolorpicker`, `uislider.Step` a dvojbežcový rozsahový posuvník `uislider(..., 'range')` pribudli vo verzii R2023b[^2])
- **Image Processing Toolbox** (povinný pre `dicominfo` a `dicomread`)
- **Parallel Computing Toolbox** (voliteľný, odporúčaný): zabezpečuje viacvláknové čítanie DICOM hlavičiek a snímok cez `parpool('Threads')` pri 20 a viac súboroch a akceleráciu metódy `griddedInterpolant` na GPU NVIDIA CUDA v presnosti `single` po dávkach podľa voľnej VRAM. Bez tohto toolboxu alebo bez kompatibilnej GPU skript automaticky použije výpočet na CPU.

Medical Imaging Toolbox nie je na vetve `stable` potrebný.

## Rýchly prehľad

- **Tvorba a uloženie modelu:** vytvorte lokálny klon repozitára, otvorte `kod/userInterface.mlapp` v App Designeri, naplňte priečinok `sourceData` podpriečinkami s DICOM snímkami, vyberte sady, vytvorte model a uložte ho do `savedData`.
- **Prekladanie uložených modelov:** na záložke `Zobrazenie` vyberte hlavný a preložený model zo `savedData` a stlačte `Zobraziť vybrané modely`.

## Ako začať

Otvorte súbor `kod/userInterface.mlapp` a spustite ho cez App Designer (`Run` / `F5`). Ak aplikácia nenájde podpriečinky `sourceData` a `savedData`, funkcia `loadSourceData.m` ich automaticky vytvorí. Pri prázdnom priečinku `sourceData` (pozri [Štruktúra priečinka `kod`](#štruktúra-priečinka-kod)) sa na stavovom riadku zobrazí upozornenie.

Používateľské rozhranie obsahuje popisky a nápovedy priamo pri ovládacích prvkoch. Nasledujúce snímky zachytávajú základné rozloženie pred pridaním novších ovládacích prvkov (rozsahového posuvníka maskovacieho prahu, výberu vykresľovacej metódy a štyroch režimov interpolácie).

<img width="731" height="529" alt="gui" src="https://github.com/user-attachments/assets/54c036f5-8b9b-47a3-92d7-ef69b80c9ede" />

### Ľavý panel: záložka `Načítanie snímok`

1. **Horná lišta:** a) opätovné načítanie obsahu `sourceData` a `savedData`, b) prekreslenie 3D zobrazenia, c) vymazanie načítaných modelov z pamäte a vyčistenie grafu (ikona koša).
2. **`Dostupné sady snímok`:** zoznam podpriečinkov v `sourceData`. Podporuje viacnásobný výber pomocou klávesov `Shift` alebo `Ctrl`.
3. **Výber snímok** (`použiť každú`, `s počiatočnou snímkou`, `a koncovou snímkou`): súbory sa triedia prirodzeným číselným poradím. Predvolene polia zostávajú prázdne, takže sa použije celý rozsah `1:end` s krokom 1. Ak vyplníte iba krok, rozsah zostane `1:end`.
4. **`Interpolácia`, tvorba a uloženie modelu:** tlačidlo `Vytvoriť model` spustí funkciu `PlanesToVolume.m` s jednou zo štyroch metód:
   - `vypnutá`: priame ukladanie rezov bez interpolácie (vhodné pri kvantitatívnych mapách T1/T2/T2* a prekladaní),
   - `trilineárne splatovanie`: lokálne rozloženie každého bodu do 8 susedných voxelov podľa subvoxelovej polohy (vyplní drobné medzery pri mierne šikmých rezoch bez globálnej interpolácie),
   - `griddedInterpolant`: štruktúrovaná interpolácia paralelných zásobníkov podľa orientácie rovín s voliteľnou akceleráciou na CUDA GPU (`single` / FP32) a automatickým návratom na CPU,
   - `scatteredInterpolant`: všeobecná 3D interpolácia pre neštruktúrované alebo rôzne orientované rezy.

Funkcia `PlanesToVolume.m` uplatňuje DICOM tagy `RescaleSlope` a `RescaleIntercept`, čím zachováva fyzikálne intenzity bez normalizácie do intervalu `[0, 1]`. Obsahuje ochranu pred vyčerpaním pamäte RAM s limitom 250 miliónov voxelov, aktualizuje stavový riadok a počas dlhších operácií prepína kurzor na čakanie.

Po vyplnení poľa `Meno súboru` a stlačení `Uložiť model` sa model uloží do `savedData` ako kompaktný súbor `.mat` s maticou `Volume` typu `single` a jednorozmernými vektormi súradníc `x_vec`, `y_vec` a `z_vec`. Načítanie zachováva spätnú kompatibilitu so staršími `.mat` súbormi obsahujúcimi plné 3D mriežky `X_grid`, `Y_grid` a `Z_grid`.

> [!TIP]
> Pri prekladaní kvantitatívnych máp nechajte interpoláciu **vypnutú**, aby sa namerané hodnoty neskreslili.

<img width="391" height="839" alt="ui1" src="https://github.com/user-attachments/assets/dd0dc893-1875-4c34-8668-7886dd107473" />

## Zobrazenie a nastavenia modelov

Na záložke `Zobrazenie` vyberiete hlavný `Model` a voliteľný `Model na preloženie`. Tlačidlo `Zobraziť vybrané modely` načíta zvolené súbory zo `savedData` a prepíše neuložený model vytvorený na záložke `Načítanie snímok`.

Spodný panel obsahuje tri záložky: `Nastavenia modelu`, `Nastavenia zobrazenia preloženého modelu` a `Ovládanie okna`.

- **Vykresľovacia metóda:** dispečer `modelVisualizer.m` prepína medzi tromi zásuvnými modulmi:
  - `scatter` (`modelVisualizerScatter.m`): vykreslenie cez `scatter3` s voliteľným markerom a veľkosťou bodov,
  - `patch` (`modelVisualizerPatch.m`): rýchle bodové vykreslenie s jednotnou veľkosťou bodov,
  - `surf` (`modelVisualizerSurf.m`): textúrované ortogonálne rezy s priehľadnosťou a matným osvetlením.
  Pri zmene metódy funkcia `syncRenderMethodControls.m` automaticky vypne nepoužívané prvky (`Veľkosť bodov`, `Marker`, prípadne `Culling` pri riedkych modeloch pod metódou `surf`).
- **Intervalový maskovací prah:** dvojbežcový rozsahový posuvník prepojený s číselníkmi `Dolný maskovací prah` a `Horný maskovací prah`. Funkcia `computeModelStats.m` po načítaní modelu vypočíta 1. a 99. percentil na potlačenie odľahlých hodnôt, podľa ktorých sa automaticky nastavia limity posuvníka, číselníkov a farebná škála.
- **Rýchle zmeny zobrazenia:** `applyQuickViewUpdate.m` upravuje farbu pozadia, viditeľnosť, veľkosť bodov a tvar markera priamo na existujúcich grafických objektoch bez opakovaného prekreslenia celej scény.
- **Ďalšie parametre:** `Culling`, `Farebnosť modelu`, `Marker`, `Veľkosť bodov`, `Viditeľnosť` a `Farba pozadia` (v záložke `Ovládanie okna`).

## Štruktúra priečinka `kod`

- `kod/`
  - `userInterface.mlapp` (grafické rozhranie v App Designeri)
  - `PlanesToVolume.m` (rekonštrukcia 3D objemu z DICOM súborov)
  - `loadSourceData.m` (vytvorenie a načítanie priečinkov `sourceData` a `savedData`)
  - `computeModelStats.m` (výpočet štatistík, percentilov a hustoty objemu)
  - `prepareVisualizerData.m` (príprava súradníc, masky, farieb a culling pre vizualizéry)
  - `modelVisualizer.m` (dispečer vykresľovacích metód)
  - `modelVisualizerScatter.m`, `modelVisualizerPatch.m`, `modelVisualizerSurf.m` (zásuvné moduly vykresľovania)
  - `interfaceComponents/` (7 pomocných `.m` funkcií rozhrania)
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
