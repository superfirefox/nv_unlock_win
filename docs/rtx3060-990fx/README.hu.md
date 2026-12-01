# Egy RTX 3060 feloldása egy régi PC-n (Windows 10)

Ez egy sikeres kísérlet története: egy 2012-es ASUS alaplapon, AMD FX-8320
processzorral működő PC-be szerelt 12 GB-os NVIDIA RTX 3060 grafikus kártyán
sikerült újra bekapcsolni néhány olyan funkciót, amelyeket a kártya firmware-je
szoftveresen kikapcsolva tart. A feloldás után a Windows 10 elindul, és a
mesterséges intelligencia számításai nagyjából **72-76%-kal gyorsabbak**.

Ez nem végleges módosítás: csak az aktuális rendszerindításra érvényes. És nem
mindenkinek való: ha valami rosszul sül el, előfordulhat, hogy a PC soha többé
nem indul el. Ezért az angol nyelvű műszaki leírás ([README.md](README.md))
minden lépést és kockázatot elmagyaráz.

## Mit csináltunk

A kiinduló gép egy ASUS Sabertooth 990FX R2.0 alaplapos, 2901-es BIOS-szal, AMD
FX-8320 processzorral és egy 12 GB-os RTX 3060 kártyával szerelt PC volt.
Elkészítettünk egy USB-pendrive-ot egy kis programmal, amely a Windows előtt
indul (a *loader*), feloldottuk a kártyát, majd elindítottuk a Windows 10 LTSC
21H2-t az NVIDIA 621.24-es vezérlőjével.

A kártya a PC egyetlen grafikus kártyája: nincs integrált grafikus vezérlő a
processzorban, és nincs második kártya sem. Ez a részlet fontos, mert ez okozta
a problémát, amelyet meg kellett oldanunk.

## Miért számít

A feloldás után a kártya tensor-egységeit használó számítások sokkal
gyorsabbak lettek:

| Számítás típusa | Előtte | Utána | Változás |
| --- | ---: | ---: | ---: |
| FP32 (klasszikus egyszeres pontosság) | 9,72 | 9,49 | gyakorlatilag változatlan |
| TF32 | 13,59 | 23,74 | +74,7% |
| FP16 FP32-es akkumulációval | 27,42 | 47,15 | +71,9% |
| BF16 | 27,45 | 48,30 | +76,0% |

A számok TFLOPS-ban, azaz másodpercenként billió (ezermilliárd) műveletben értendők, és egy
8192 x 8192-es mátrixszorzás méréséből származnak. Azért számítanak, mert
ugyanazok a számítások, amelyeket a mesterséges intelligencia programjai
használnak. A pontosság nem romlik: a numerikus hiba előtte és utána azonos.

Az ára a nagyobb fogyasztás: a kártya körülbelül 129 W helyett 166 W-ot vesz
fel, a hőmérséklete pedig 50 °C helyett 57 °C. A tápegységnek és a hűtésnek
ezt bírnia kell.

## A probléma

Maga a feloldás azonnal működött: a loader beírta az új értékeket a kártya
regisztereibe, és a naplóban megjelent a `GA102 FEAT UNLOCKED` sor. A blokk
később jött, amikor a loadernek vissza kellett adnia a kártyát a Windowsnak.

Röviden: a feloldás után a loader egy *FLR*-t hajt végre, vagyis alaphelyzetbe
állítja a kártya és az alaplap közötti PCIe-kapcsolatot. Erre azért van
szükség, hogy a kártya tiszta állapotból induljon újra. Közvetlenül utána
megpróbálja újracsatlakoztatni a *GOP*-ot, a firmware azon részét, amely a
Windows igazi vezérlőjének betöltése előtt bekapcsolja a képernyőt.

Ezen a 2012-es alaplapon ez az újracsatlakoztatás lefagyott. A PC mozdulatlan
maradt, a napló utolsó sora a folyamat közepén állt meg, és a gépet a
be/kikapcsoló gombbal kellett kikapcsolni. Kipróbáltuk a normál (rekurzív) és
a nem rekurzív módot is: mindkettő lefagyott.

Kipróbáltuk azt is, hogy egyáltalán ne csatlakoztassuk újra a kártyát
(`reconnect_mode=none`). Így a loader már nem fagyott le, de a Windows Boot
Manager nem indult el: a napló nem sokkal a `StartImage` után megállt. Az ok az
volt, hogy újracsatlakoztatás nélkül a loader üresen (`NULL`) hagyta a
*konzolt* – azt a részt, amely a képernyőn a szöveget kezeli. A Windows Boot
Managernek érvényes konzolra van szüksége, enélkül megáll, mielőtt betöltené a
kernelt.

## A megoldás

A megoldás egy hamis konzol lett: `reconnect_mode=none_stub`.

A gyakorlatban a loader nem csatlakoztatja újra a kártyát (így nem fagy le), és
nem hagyja üresen a konzolt sem. Telepít egy hamis konzolt, amely nem rajzol
semmit, de mindig azt válaszolja, hogy minden rendben van. A Windows Boot
Manager érvényes konzolt kap, elindul, a kártyát pedig az NVIDIA vezérlője
kapcsolja be, amikor készen áll.

Ehhez a következőket is be kellett állítani:

- a BIOS-ban a **CSM** kikapcsolása, vagyis csak UEFI mód használata;
- a **Secure Boot** kikapcsolása, az **OS Type = Other OS** beállítással;
- a pendrive **UEFI** módban történő indítása;
- a Windows **gyorsindításának** (Fast Startup) kikapcsolása.

Indulás után a képernyő egy ideig fekete maradhat, amíg az NVIDIA vezérlője át
nem veszi a kártyát. Ez nem második POST és nem fagyás: várni kell.

## Hogyan zajlott a hibakeresés

1. Elolvastuk a pendrive-on lévő naplót. A feloldás egyértelműen sikerült; a
   blokk mindig az FLR utáni újracsatlakoztatásnál jött.
2. Kipróbáltuk a rendelkezésre álló két újracsatlakoztatási módot. Mindkettő
   ugyanott fagyott le, tehát nem az eszközkeresés módja volt a hiba, hanem a
   firmware-hívás.
3. Kipróbáltuk, hogy semmit nem csatlakoztatunk újra. A loader eljutott a
   Windows Boot Managerig, de a Windows nem indult el: hiányzott a konzol.
4. Hozzáadtunk egy hamis konzolt. A Windows elindult, és a mérések
   megerősítették, hogy a feloldás aktív.
5. Közben találtunk egy hibát a fordítási rendszerben is: egy programrész nem
   fordult újra egy szerkezet módosítása után, ezért egy beállítást rosszul
   olvasott (`skip_flr=0` helyett `1`-et látott). Most a szkript kényszerített
   teljes újrafordítást végez, ha egy fejlécfájl megváltozik.

## Mi kell az ismétléshez

- Nagyon hasonló hardver: AMD 990FX alaplap, egyetlen NVIDIA grafikus kártya,
  Windows 10. Más alaplapok vagy BIOS-verziók másképp viselkedhetnek.
- Egy FAT32-re formázott USB-pendrive, amely UEFI módban indul.
- Az Ampere-hez fordított loader és a hivatalos NVIDIA 610.43.03 fájlokból
  előállított Ampere firmware.
- A `config.ini` fájl `reconnect_mode=none_stub`, `skip_flr=0` és
  `targets=all` beállítással (vagy a kártya pontos PCI-címével).
- Egy helyreállítási terv: egy lemez vagy pendrive Windows-szal, és a
  lehetőség a BIOS visszaállítására, ha valami rosszul sül el.

A teljes útmutató, a parancsok és a fájlok az angol nyelvű
[README.md](README.md) dokumentumban vannak. A hivatalos NVIDIA csomagból való
firmware-kinyeréshez használt szkript:
[`scripts/extract_run_firmware.py`](scripts/extract_run_firmware.py).

## Második kártya: RTX 3070 Ti

Később egy második kártya is került a gépbe: egy 16 GB-os RTX 3070 Ti
(átalakított változat, GDDR6 memóriával). Az első próbánál a 3060 feloldódott,
a 3070 Ti viszont nem: a loader egy régi, ún. I/O-hozzáférést is kért, amelyet
ez a második kártya ezen az alaplapon nem támogat, ezért a firmware az egész
kérést elutasította. Semmi nem sérült, a kártya érintetlen maradt.

Javítottuk a loadert: most csak a memória- és buszhozzáférést kéri, az I/O-t
pedig csak akkor, ha a kártya támogatja. A második próbánál **mindkét kártya
feloldódott**. A 3070 Ti mérései (TFLOPS):

| Számítás típusa | Előtte | Utána | Változás |
| --- | ---: | ---: | ---: |
| FP32 | 13,92 | 13,99 | változatlan |
| TF32 | 21,60 | 34,93 | +62% |
| FP16 FP32-es akkumulációval | 42,97 | 69,55 | +62% |
| BF16 | 42,46 | 67,14 | +58% |

Négy percig mindkét kártya egyszerre teljes terhelésen dolgozott: egyetlen
számítási hiba és egyetlen vezérlőhiba sem volt.

A 3070 Ti teljesítménykorlátja 250 W volt, és a terhelés alatt végig ezen a
határon dolgozott. Szoftveresen, a VBIOS módosítása nélkül 270 W-ra emeltük,
ami a kártya saját maximuma. Ez csak a következő újraindításig érvényes, ezért
egy ütemezett feladat minden indításkor újra beállítja. A szkriptek a
`scripts/` mappában vannak (`Set-GpuPowerLimit.ps1`,
`Register-GpuPowerLimitTask.ps1`, `Test-GpuPowerLimitTask.ps1`).

## Figyelmeztetések

- **Hardveres kockázat.** Egy rosszul sikerült FLR, egy hibás firmware vagy egy
  áramszünet a folyamat közben tönkreteheti a kártyát vagy az alaplapot. Senki
  nem tudja garantálni, hogy a PC helyreáll.
- **Fogyasztás és hő.** A kártya több energiát vesz fel és jobban melegszik.
  Megfelelő tápegységre és jó hűtésre van szükség.
- **Ideiglenes feloldás.** Csak az aktuális rendszerindításra érvényes.
  Eltűnik újraindításkor, kikapcsoláskor, és egy vezérlőhiba után is
  elveszhet.
- **Csak hivatalos NVIDIA firmware.** Ne használj fórumokról vagy ismeretlen
  oldalakról letöltött fájlokat. Hivatalos csomagból nyerd ki a fájlokat, és
  ellenőrizd a SHA-256 értéket.
- **Secure Boot kikapcsolva.** A loader nincs aláírva. Ha végeztél a
  kísérletekkel, kapcsold vissza a védelmet.
- **Nem mindenkinek való.** Ne próbáld ki laptopon, vagy olyan PC-n, ahol a
  grafikus kártya az egyetlen módja annak, hogy bármit is láss, anélkül hogy
  előbb felkészülnél a rendszer helyreállítására.

Összefoglalva: a nyereség valódi és mérhető, de a folyamat kényes. Ha ugyanilyen
hardvered van, és ki akarod próbálni, előbb olvasd el a műszaki leírást, és
készülj fel arra, hogy vissza kell tudnod állni.
