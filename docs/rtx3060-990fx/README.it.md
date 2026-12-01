# Sbloccare una RTX 3060 su un PC vecchio (Windows 10)

Questa è la storia di un esperimento riuscito: una NVIDIA RTX 3060 da 12 GB
installata su una scheda madre ASUS del 2012, con un processore AMD FX-8320, è
riuscita a riattivare alcune funzioni che il firmware della scheda tiene spente.
Dopo lo sblocco Windows 10 parte e i calcoli di intelligenza artificiale vanno
circa il **72-76% più veloci**.

Non è una modifica permanente: vale solo fino al riavvio. E non è una procedura
per tutti: se qualcosa va storto, il PC può non partire più. Per questo il
documento tecnico in inglese ([README.md](README.md)) spiega ogni passaggio e
ogni rischio.

## Che cosa abbiamo fatto

Abbiamo preso un PC con una scheda madre ASUS Sabertooth 990FX R2.0, BIOS 2901,
un processore AMD FX-8320 e una RTX 3060 da 12 GB. Abbiamo preparato una
chiavetta USB con un piccolo programma che parte prima di Windows (il
*loader*), abbiamo sbloccato la scheda e abbiamo avviato Windows 10 LTSC 21H2
con il driver NVIDIA 621.24.

La scheda è l'unica scheda video del PC: non c'è una grafica integrata nel
processore e non c'è una seconda scheda. Questo dettaglio è importante, perché
è la causa del problema che abbiamo dovuto risolvere.

## Perché conta

Dopo lo sblocco, i calcoli che usano le unità tensor della scheda vanno molto
più veloci:

| Tipo di calcolo | Prima | Dopo | Variazione |
| --- | ---: | ---: | ---: |
| FP32 (precisione singola classica) | 9,72 | 9,49 | circa invariato |
| TF32 | 13,59 | 23,74 | +74,7% |
| FP16 con accumulo FP32 | 27,42 | 47,15 | +71,9% |
| BF16 | 27,45 | 48,30 | +76,0% |

I numeri sono in TFLOPS, cioè migliaia di miliardi di operazioni al secondo, misurati con
una moltiplicazione di matrici 8192 x 8192. Contano perché sono gli stessi
calcoli che usano i programmi di intelligenza artificiale. La precisione non
peggiora: l'errore numerico è identico prima e dopo.

Il prezzo è un consumo maggiore: la scheda passa da circa 129 W a 166 W e la
temperatura da circa 50 °C a 57 °C. L'alimentatore e il raffreddamento devono
tenerne conto.

## Il problema

Lo sblocco vero e proprio funzionava subito: il loader scriveva i nuovi valori
nei registri della scheda e il log diceva `GA102 FEAT UNLOCKED`. Il blocco
arrivava dopo, nel momento in cui il loader doveva riconsegnare la scheda a
Windows.

Per capirci: dopo lo sblocco il loader fa un *FLR*, cioè un reset del
collegamento tra la scheda e la scheda madre. Serve per far ripartire la scheda
da uno stato pulito. Subito dopo prova a ricollegare il *GOP*, la parte del
firmware che accende lo schermo prima che Windows carichi il driver vero.

Su questa scheda madre del 2012 quel ricollegamento si bloccava. Il PC restava
fermo, con l'ultima riga del log a metà della procedura, e bisognava spegnerlo
con il pulsante. Abbiamo provato sia la modalità normale (ricorsiva) sia quella
non ricorsiva: si bloccavano tutte e due.

Abbiamo provato anche a non ricollegare niente (`reconnect_mode=none`). Così il
loader non si bloccava più, ma Windows Boot Manager non partiva: il log si
fermava subito dopo `StartImage`. Il motivo è che senza ricollegamento il
loader lasciava la *console* — la parte che gestisce il testo a schermo — vuota
(`NULL`). Windows Boot Manager ha bisogno di una console valida e, senza,
si ferma prima di caricare il kernel.

## La soluzione

La soluzione è stata una console finta: `reconnect_mode=none_stub`.

In pratica il loader non ricollega la scheda (così non si blocca) e non lascia
nemmeno la console vuota. Installa una console finta, che non disegna niente
ma risponde sempre "tutto ok". Windows Boot Manager riceve una console valida,
parte, e poi è il driver NVIDIA che accende la scheda quando è pronto.

Per farlo funzionare abbiamo anche dovuto:

- disattivare il **CSM** nel BIOS, cioè usare solo la modalità UEFI;
- spegnere il **Secure Boot**, impostando **OS Type = Other OS**;
- avviare la chiavetta in modalità **UEFI**;
- disattivare l'**avvio rapido** di Windows.

Dopo l'avvio lo schermo può restare nero per un po', finché il driver NVIDIA non
prende in carico la scheda. Non è un secondo POST e non è un blocco: bisogna
aspettare.

## Come è andata la caccia

1. Abbiamo letto il log sulla chiavetta. Lo sblocco era chiaramente riuscito;
   il blocco arrivava sempre nella riconnessione dopo l'FLR.
2. Abbiamo provato le due modalità di riconnessione disponibili. Entrambe si
   bloccavano nello stesso punto, quindi il problema non era il tipo di
   ricerca delle periferiche, ma la chiamata al firmware.
3. Abbiamo provato a non riconnettere niente. Il loader arrivava fino a
   Windows Boot Manager, ma Windows non partiva: mancava la console.
4. Abbiamo aggiunto una console finta. Windows è partito e i benchmark hanno
   confermato che lo sblocco era attivo.
5. Strada facendo abbiamo trovato anche un bug nel sistema di compilazione: una
   parte del programma non veniva ricompilata dopo una modifica, e questo faceva
   leggere un'opzione sbagliata (`skip_flr=0` diventava `1`). Ora lo script
   forza la ricompilazione completa quando cambia un file di intestazione.

## Che cosa serve per rifarlo

- Un PC con hardware molto simile: scheda madre AMD 990FX, una sola scheda
  video NVIDIA, Windows 10. Altre schede madri o altri BIOS possono comportarsi
  diversamente.
- Una chiavetta USB formattata FAT32 e avviata in UEFI.
- Il loader compilato per Ampere e il firmware Ampere ricavato dai file
  ufficiali NVIDIA 610.43.03.
- Il file `config.ini` con `reconnect_mode=none_stub`, `skip_flr=0` e
  `targets=all` (o l'indirizzo PCI esatto della scheda).
- Un piano di recupero: un disco o una chiavetta con Windows, e la possibilità
  di ripristinare il BIOS se qualcosa va storto.

Le istruzioni complete, i comandi e i file si trovano nel documento tecnico
[README.md](README.md). Lo script per estrarre il firmware da un pacchetto
ufficiale NVIDIA è in [`scripts/extract_run_firmware.py`](scripts/extract_run_firmware.py).

## Seconda scheda: RTX 3070 Ti

In seguito nel PC è arrivata una seconda scheda: una RTX 3070 Ti da 16 GB, una
versione modificata con memoria GDDR6. Al primo tentativo la 3060 si è
sbloccata, la 3070 Ti no. Il loader chiedeva anche un vecchio tipo di accesso,
detto "I/O", che su questa scheda madre la seconda scheda non supporta, e il
firmware ha rifiutato tutta la richiesta. Non si è rotto niente: la scheda è
rimasta com'era.

Abbiamo corretto il loader: ora chiede solo l'accesso alla memoria e il
controllo del bus, e l'I/O solo se la scheda lo supporta. Al secondo tentativo
**si sono sbloccate tutte e due**. Le misure della 3070 Ti (TFLOPS):

| Tipo di calcolo | Prima | Dopo | Variazione |
| --- | ---: | ---: | ---: |
| FP32 | 13,92 | 13,99 | invariato |
| TF32 | 21,60 | 34,93 | +62% |
| FP16 con accumulo FP32 | 42,97 | 69,55 | +62% |
| BF16 | 42,46 | 67,14 | +58% |

Per quattro minuti le due schede hanno lavorato insieme al massimo: nessun
errore di calcolo e nessun errore del driver.

La 3070 Ti era limitata a 250 W e sotto carico restava sempre a quel limite.
L'abbiamo portata a 270 W, il massimo previsto dalla scheda stessa, via
software e senza toccare il VBIOS. L'impostazione vale fino al riavvio, quindi
un'attività pianificata la rimette a ogni avvio. Gli script sono nella cartella
`scripts/` (`Set-GpuPowerLimit.ps1`, `Register-GpuPowerLimitTask.ps1`,
`Test-GpuPowerLimitTask.ps1`).

## Avvertenze

- **Rischio hardware.** Un FLR andato male, un firmware sbagliato o un
  blackout durante la procedura possono danneggiare la scheda o la scheda
  madre. Nessuno può garantire che il PC si riprenda.
- **Consumo e calore.** La scheda consuma più energia e scalda di più. Serve un
  alimentatore adeguato e un buon raffreddamento.
- **Sblocco temporaneo.** Vale solo per la sessione corrente. Si perde al
  riavvio, allo spegnimento, e può perdersi anche dopo un errore del driver.
- **Solo firmware ufficiale NVIDIA.** Non usare file scaricati da forum o da
  siti sconosciuti. Estrai i file da un pacchetto ufficiale e controlla
  l'impronta SHA-256.
- **Secure Boot spento.** Il loader non è firmato. Riattiva le protezioni
  quando hai finito di provare.
- **Non è per tutti.** Non provarlo su un portatile o su un PC dove la scheda
  video è l'unica via per vedere qualcosa, senza prima esserti preparato un
  modo per recuperare il sistema.

In sintesi: il guadagno è reale e misurabile, ma la procedura è delicata. Se
hai lo stesso hardware e vuoi provarci, leggi prima il documento tecnico e
preparati a tornare indietro.
