# Monitor NL

Monitor NL è un'app per macOS che mostra, senza appesantire il Mac, cosa stanno facendo CPU, GPU, memoria, rete, ventole e modelli AI locali. I numeri restano nella barra in alto anche a finestra chiusa.

![Widget di Monitor NL nella barra superiore](docs/screenshots/barra-superiore.png)

## Cosa fa

- Tiene sotto controllo le risorse del Mac in tempo reale.
- Mostra nella barra superiore solo i valori che scegli tu.
- Spiega la memoria e il carico per app con nomi comprensibili, non solo con i nomi tecnici dei processi.
- Segue i modelli AI che girano in locale e mostra lo sforzo solo quando ce n'è uno attivo.
- Conserva una copia dei problemi di sistema, così restano consultabili anche se macOS cancella i report originali.

L'aggiornamento normale è ogni 2 secondi. Le letture più costose, come l'elenco dei processi, avvengono più di rado quando la finestra è chiusa.

## Barra superiore

Nella barra di macOS ogni valore ha il nome sopra, il numero sotto e, se lo attivi, un mini grafico accanto.

| Voce | Cosa indica |
| --- | --- |
| **CPU** | Uso del processore sull'intero Mac, da 0% a 100%. |
| **GPU** | Uso della scheda grafica Apple. |
| **RAM** | Percentuale di memoria unificata in uso. Nel riquadro sotto, lo stesso dato compare in GB. |
| **FAN** | Giri della ventola. Su un Mac senza ventola resta a 0. |
| **AI** | Compare solo quando un modello locale è caricato o sta lavorando. Il numero è la memoria usata, in GB. |
| **Rete** | Download e upload reali, misurati sulle interfacce di rete. |
| **Top app** | L'app che in quel momento usa più CPU. |

Sui Mac con notch lo spazio è poco: se attivi troppe voci insieme, Monitor NL riduce i mini grafici per restare visibile. Da **Widget Barra** puoi spegnere quello che non ti serve.

![Riquadro che si apre cliccando Monitor NL nella barra](docs/screenshots/riquadro-barra.png)

Cliccando i numeri si apre un riquadro rapido. Da lì puoi accendere o spegnere le voci della barra e aprire la finestra completa. Nel riquadro la RAM è in GB; nella barra è in percentuale. Per esempio 18,2 GB su un Mac da 32 GB sono circa il 57%.

![Scelta dei widget della barra](docs/screenshots/widget-barra.png)

## Finestra Overview

La finestra principale dà la fotografia del Mac: CPU, GPU, ventole, internet, grafico del carico e memoria.

![Overview di Monitor NL](docs/screenshots/overview.png)

La memoria è divisa in quattro parti:

- **App e programmi**: app aperte e servizi.
- **Riservata al sistema**: nucleo di macOS e driver.
- **Compressa**: dati poco usati, ristretti per fare spazio.
- **Cache dei file**: non conta come memoria occupata, si libera da sola se serve.

Sotto, **Carico per app** raggruppa i processi. Chrome, Cursor, Finder e gli altri compaiono con il loro nome. Cliccando una riga vedi da cosa è composta. Nella lista CPU, 100% significa un core pieno: un programma può quindi superare il 100% se usa più core. Nella barra e in Overview, invece, la CPU è già riportata sull'intero Mac.

## AI locale

![Sezione AI Locale](docs/screenshots/ai-locale.png)

La sezione **AI Locale** mostra se un modello è fermo, caricato in memoria o sotto sforzo. Riconosce, tra gli altri, Ollama, llama.cpp, ComfyUI, MLX, LM Studio e Whisper.

Il grafico dello sforzo parte solo quando c'è un modello o un programma AI aperto. Se non c'è niente in esecuzione, resta fermo e non viene aggiornato.

## Crash Debug

![Storico dei problemi del Mac](docs/screenshots/crash-debug.png)

**Crash Debug** raccoglie quattro tipi di evento:

- **Il Mac si è bloccato**: panic di sistema, seguito da un riavvio.
- **Riavvio di emergenza**: l'hardware ha riavviato il Mac perché non rispondeva più.
- **Memoria esaurita**: macOS ha chiuso un programma perché la memoria non bastava. Di solito il Mac resta acceso.
- **Spegnimento rallentato**: allo spegnimento o al riavvio un programma non si è chiuso in tempo. Non è un crash.

Ogni evento viene copiato in `~/Library/Application Support/Monitor NL/CrashArchive`. La copia resta anche se un aggiornamento di macOS cancella il file originale.

## Compatibilità

Monitor NL funziona solo su **Mac**. Non esiste una versione per Windows, Linux, iPhone o iPad.

| Requisito | Serve |
| --- | --- |
| Sistema | macOS 13 Ventura o successivo |
| Computer | Mac con processore **Apple Silicon** (M1 e successivi) |
| Memoria | Qualsiasi. I valori si adattano alla RAM del Mac |
| Rete | Nessun account e nessun servizio esterno |
| Spazio | Pochi MB |

È stata provata su MacBook Pro con Apple M5, 32 GB, macOS 27.3.1.

Su un Mac **Intel** l'app non è verificata: GPU e ventole vengono lette con interfacce pensate per Apple Silicon, quindi quei valori possono mancare o restare a zero. CPU, memoria e rete potrebbero comunque comparire, ma non è un uso supportato.

Altri limiti utili:

- Un Mac senza ventola, come molti MacBook Air, mostra la ventola a 0 giri.
- I report di crash si leggono da `/Library/Logs/DiagnosticReports`. Se macOS nega l'accesso, Crash Debug resta vuoto finché non compare un evento leggibile.
- L'app è firmata in locale, non pubblicata sul Mac App Store. Al primo avvio macOS può chiedere di confermare l'apertura.

## Installazione

Serve Xcode Command Line Tools, oppure Xcode.

```bash
git clone https://github.com/nicololucente4/Monitor-NL.git
cd Monitor-NL
./build_app.sh
```

Lo script compila l'app e la installa in `/Applications/Monitor NL.app`. Per aprirla:

```bash
open "/Applications/Monitor NL.app"
```

Per farla partire all'accensione: **Impostazioni di Sistema → Generali → Elementi login**, poi aggiungi Monitor NL.

Chiudere la finestra non chiude il monitoraggio: i numeri restano nella barra in alto. Per uscire del tutto, usa **Esci** nel riquadro della barra.
