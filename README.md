# VIZUALIZÁCIA MRI DÁT
Verzia 1.1, pretože 1.0 bola absolútny bolehlav na používanie. Táto verzia prináša kompletne prekopaný systém tvorby modelu bez nutnosti koregistrácie (namiesto toho využíva pozičné dáta uložené priamo v metadátach DICOM súborov) inšpirovaný skriptom MRI Slice Viewer od R. Ouwerkerka[^1] a jednoduchšie grafické rozhranie.

## Prerekvizity
- MATLAB (pri vývoji bola použitá verzia R2026a; pre komponenty `uicolorpicker` a `uislider.Step` je potrebná verzia R2023b a novšia[^2])
  - Image Processing Toolbox
  - Medical Imaging Toolbox
  - ~~Parallel Computing Toolbox~~[^a]

## Briefing (extrémne rýchly)
- lokálny klon repozitáru → spustiť `userInterface.mlapp` cez AppDesigner → naplniť priečinok `sourceData` (viď vzorová štruktúra) → navoliť sady dát → vytvoriť model → uložiť model → hotovo! môžete skladať!
- navoliť uložené modely → zobraziť → hotovo! môžete skúmať preložené modely!

## Ako začať
Spravte si lokálny klon repozitáru; otvorte súbor `userInterface.mlapp` a spustite ho cez rozhranie App Designer (Run / F5). Pokiaľ skript nenájde podpriečinky `sourceData` a `savedData`, vytvorí si ich, ale pri absencii podpriečinkov v `sourceData` (viď [Vzorová štruktúra priečinku](#vzorov%C3%A1-%C5%A1trukt%C3%BAra-prie%C4%8Dinku)) sa bude sťažovať na to, že sú prázdne.

Po naplnení priečinku `sourceData` môžete prejsť k tvorbe modelu. Používateľské rozhranie obsahuje vysvetlivky, ktoré by mali uľahčiť jeho používanie aj pokiaľ nedisponujete prístupom k tomuto návodu. 

<img width="731" height="529" alt="gui" src="https://github.com/user-attachments/assets/54c036f5-8b9b-47a3-92d7-ef69b80c9ede" />

Ľavý panel, záložka Načítanie snímok, sa skladá z prvkov:
1) a) opätovné načítanie obsahu `sourceData` a `savedData`, b) opätovné vykreslenie zobrazenia, c) vymazanie načítaných modelov z pamäte a vyčistenie grafu (ikona koša)
2) Zoznam dostupných sád snímok = priečinky v `sourceData`
3) Výber snímok -- predvolene nemá vyplnené hodnoty, teda sa nepoužíva (rozsah je 1:end s krokom 1 (všetko v priečinku)). Hodnoty, ktoré vyplníte, budú použité (teda pokiaľ zmeníte iba krok, rozsah bude stále 1:end).
4) Interpolácia má momentálne iba jednu dostupnú metódu, a to `scatteredInterpolant`, ktorá postačuje pre prípady, keď je vhodné mať celistvú snímku. Tlačidlom Vytvoriť model spustíte proces tvorby modelu na základe vybraných dát (2) a zadaných hodnôt (3). Funkcia `PlanesToVolume` uplatňuje tagy `RescaleSlope` a `RescaleIntercept`, takže zachováva fyzikálne DICOM intenzity (napr. hodnoty T1/T2 v ms); limity posuvníka a číselníka maskovacieho prahu v spodnom paneli sa automaticky prispôsobia rozsahu načítaného modelu. Pre uloženie modelu na neskoršie použitie vyplňte meno a stlačte Uložiť model. Model sa uloží do `savedData` ako kompaktný súbor `.mat` (matica `Volume` typu `single` a 1D vektory súradníc `x_vec`, `y_vec`, `z_vec`, pričom načítanie podporuje aj staršie `.mat` súbory s plnými 3D mriežkami) a hneď sa objaví v zoznamoch na záložke Zobrazenie.
> [!TIP]
> Pri prekladaní mapami interpoláciu **vypnite**. Skresľuje výsledné dáta.

<img width="391" height="839" alt="ui1" src="https://github.com/user-attachments/assets/dd0dc893-1875-4c34-8668-7886dd107473" />

## Vzorová štruktúra priečinku
- kod
  - guiResources
  - interfaceComponents (pomocné `.m` funkcie rozhrania)
  - *sourceData*
    - priečinok obsahujúci DICOM snímky
      - 01.dcm, 02.dcm, 03.dcm... (na pomenovaní nezáleží, jediná podmienka je, že snímky musia mať kompletné pozičné metadáta)
  - *savedData*
    - meno.mat (uložené dáta pomenované používateľom)

## Moja otázka v tejto dokumentácii nie je zodpovedaná alebo mi v skripte chýba featura
- [otvorte issue priamo tu v repozitári](https://github.com/cMonedula/Martin_APVV/issues)
- kontaktujte ma (viď napríklad môj GH profil)

[^a]: PCT nie je efektívne využiteľný pri metóde renderingu cez scatter plot ani pri interpolácii prostredníctvom spôsobu scatteredInterpolant, preto ho skript momentálne nevyužíva. V budúcnosti sa to môže zmeniť.
[^1]: Ronald Ouwerkerk (2026). MRI slice viewer (https://www.mathworks.com/matlabcentral/fileexchange/27869-mri-slice-viewer), MATLAB Central File Exchange. Retrieved July 4, 2026. 
[^2]: Compatibility Between Different Releases of App Designer (https://www.mathworks.com/help/matlab/creating_guis/compatibility-between-different-releases-of-app-designer.html), MATLAB Help Center. Retrieved July 6, 2026.
