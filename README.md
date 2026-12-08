# Gestione impresa pulizie

Gestionale per imprese di pulizia di uffici e condomini, con app per i dipendenti.

- **Gestionale del titolare**: https://lucioros.github.io/gestionepulizie/
- **App dipendenti** (installabile sul telefono): https://lucioros.github.io/gestionepulizie/dipendenti/

I dati stanno nel database Supabase. Il codice di questo repository non contiene dati né chiavi segrete.

## Contenuto

| Percorso | Cosa contiene |
|---|---|
| `index.html` | Gestionale del titolare: turni, agenda, clienti, personale, preventivi, qualità, fatture, prima nota, partite aperte, mastrini, timbrature |
| `dipendenti/` | App dipendenti: turni di oggi e dei prossimi giorni, timbratura di inizio e fine lavoro, ore del mese |
| `supabase/schema.sql` | Impostazioni, timbrature e permessi di base (da eseguire per primo) |
| `supabase/schema_v2.sql` | Tabelle collegate di tutti gli archivi, funzioni di salvataggio, registro dei moduli e permessi (da eseguire dopo) |
| `supabase/contabilita.sql` | Contabilità generale: piano dei conti di costo e ricavo, scritture senza movimento di cassa, voce del conto economico su prima nota e acquisti |
| `supabase/modulo_gare.sql` | Modulo facoltativo Gare d'appalto: tabelle, permessi legati al modulo, spazio file per gli allegati |
| `supabase/bandi.sql` | Bandi suggeriti: ricerca automatica ogni mattina degli avvisi ANAC dei servizi di pulizia (estensioni `http` e `pg_cron`) |
| `supabase/collaboratori.sql` | Collaboratori con nome utente e password e permessi per modulo su ogni tabella; va eseguito dopo i precedenti |
| `supabase/multiazienda.sql` | Più imprese nello stesso database: registrazione, 15 giorni di prova, abbonamento per moduli, pannello di gestione; va eseguito **per ultimo** |
| `config.js` | Indirizzo del progetto Supabase e chiave pubblica (anon) |
| `modelli/` | Modelli Word di base del modulo Gare (giustificazioni dell'offerta, domanda di partecipazione, clausola sociale, CAM, relazione tecnica) |
| `vendor/` | Librerie Supabase, JSZip, PizZip e docxtemplater (tutte MIT), incluse per non dipendere da CDN esterni |

## Messa in funzione (una volta sola)

### 1. Database
1. Supabase → **SQL Editor** → **New query**.
2. Incolla tutto il contenuto di `supabase/schema.sql` e premi **Run**. L'ultima riga mostra l'email del titolare (`luciorosalba@gmail.com`). Se vuoi usarne un'altra, cambiala nello script (sezione 1) e rilancialo.
3. Nuova query: incolla tutto il contenuto di `supabase/schema_v2.sql` e premi **Run**. Crea le tabelle collegate e le funzioni che usa il gestionale.
4. Nuova query con `supabase/contabilita.sql` → **Run** (conto economico).
5. Solo se serve il modulo Gare: nuova query con `supabase/modulo_gare.sql` → **Run**. Il modulo parte attivo; si spegne e si riaccende da Impostazioni → Moduli.
6. Con il modulo Gare, per i bandi suggeriti: nuova query con `supabase/bandi.sql` → **Run**, poi `select public.cerca_bandi(30);` per la prima ricerca sugli ultimi 30 giorni.
7. Per i collaboratori: nuova query con `supabase/collaboratori.sql` → **Run**. Va eseguito **per ultimo**: sostituisce le regole "solo titolare" con quelle per modulo. Se rilanci uno degli script precedenti, rilancia poi anche questo.
8. Per offrire il gestionale a più imprese: nuova query con `supabase/multiazienda.sql` → **Run**. Va eseguito **per ultimo**, dopo `collaboratori.sql`. I dati che ci sono già diventano la prima impresa, protetta e con tutti i moduli attivi fino al 2099; il suo titolare diventa anche gestore del servizio. Prima di lanciarlo fai un backup (Database → Backups). Una volta lanciato, non rilanciare gli script precedenti.

Entrambi gli script si possono rilanciare senza perdere dati. Se rilanci `schema.sql`, rilancia sempre anche `schema_v2.sql` subito dopo: il secondo aggiorna alcune funzioni del primo per farle lavorare sulle nuove tabelle.

### 2. Accesso con email
1. Supabase → **Authentication → URL Configuration**:
   - **Site URL**: `https://lucioros.github.io/gestionepulizie/`
   - **Redirect URLs**: aggiungi `https://lucioros.github.io/gestionepulizie/**`
2. **Authentication → Sign In / Providers → Email**: lascia attivo **Confirm email**. Senza la conferma, chiunque potrebbe registrarsi con l'email di un altro.

### 3. Pubblicazione su GitHub Pages
GitHub → repository → **Settings → Pages** → *Build and deployment*: **Deploy from a branch**, branch **main**, cartella **/ (root)** → **Save**. Dopo un paio di minuti il sito è online.

### 4. Primo accesso del titolare
1. Apri il gestionale, scrivi email e password e premi **Crea account**.
2. Conferma l'email dal messaggio ricevuto, poi torna al gestionale ed entra.
3. Per portare i dati dall'app su Claude: lì premi **Esporta dati per il nuovo gestionale** (in basso a sinistra), poi qui vai in **Impostazioni e app dipendenti → Importa dati**.

### 5. Collaboratori
Persone dell'ufficio che lavorano nel gestionale solo su alcuni moduli.
1. **Impostazioni → Collaboratori → Nuovo collaboratore**: nome, nome utente, password e moduli (Lavori e turni, Clienti, Personale, Fatture, Gare, Incassi e contabilità).
2. Consegna i dati di accesso che compaiono dopo il salvataggio. Il collaboratore apre lo stesso indirizzo del gestionale e scrive il **nome utente** al posto dell'email. Non serve un'email: l'account è creato direttamente nel database con l'indirizzo interno `<nomeutente>@utenti.invalid`, che non riceve mai messaggi.
3. Vede la pagina Oggi e solo i suoi moduli; le Impostazioni restano del titolare. Può cambiarsi la password; se la dimentica, il titolare ne imposta una nuova. Disattivato, non entra più e viene fatto uscire dai dispositivi.
4. I limiti valgono nel database (tabella `permessi_archivi`): clienti, sedi, dipendenti, fornitori e turni li consultano tutti i collaboratori, ma li modifica solo chi ha il modulo relativo; fatture, incassi, contabilità, timbrature e gare restano invisibili a chi non ha quel modulo.

### 6. Più imprese: prova gratuita e abbonamenti
Con `multiazienda.sql` ogni impresa ha i suoi dati, separati nel database (colonna `azienda_id` su ogni tabella e regole di accesso per impresa).
1. **Registrazione**: chi apre il gestionale preme **Crea account**, conferma l'email, poi indica ragione sociale e partita IVA e accetta condizioni e accordo sul trattamento dei dati. Se in `config.js` imposti `condizioniUrl` e `privacyUrl`, i due testi diventano link.
2. **Prova**: per 15 giorni l'impresa ha tutti i moduli. Un banner su Oggi indica i giorni rimasti.
3. **Moduli in abbonamento**: Base (obbligatorio), Fatturazione, Contabilità (richiede la Fatturazione), Gare d'appalto. Un modulo scaduto resta consultabile ma non modificabile; il blocco vale nel database, non solo nelle schermate.
4. **Gestione servizio** (Impostazioni → Gestione servizio, solo per i gestori nella tabella `gestori`): elenco delle imprese con filtri, attivazione dei moduli pagati con scadenza (pulsante **1 anno**), proroga della prova, impresa protetta, note, giorni di prova, giorni prima della cancellazione e istruzioni di pagamento mostrate ai titolari nella pagina **Abbonamento**.
5. **Cancellazione**: ogni notte `pulizia_aziende()` cancella le imprese non protette con tutti i moduli scaduti da più di 60 giorni (impostabile), insieme a tutti i loro dati e allegati.
6. I collaboratori e l'app dipendenti funzionano come prima, ciascuno dentro la propria impresa. Una stessa partita IVA non si registra due volte.

### 7. Dipendenti
1. Nella scheda di ogni dipendente compila **Email per l'app dipendenti**.
2. Manda al dipendente il link dell'app dipendenti. Lui sceglie **Prima volta? Crea account** con quella email, conferma l'email ed entra.
3. Sul telefono: Android/Chrome → **Installa app**; iPhone/Safari → **Condividi → Aggiungi alla schermata Home**.

## Il database

Ogni archivio ha la sua tabella, collegata alle altre con chiavi esterne:

- **Anagrafiche**: `clienti` (con `clienti_righe`, le righe abituali in fattura), `amministratori`, `fornitori`, `operatori`, `conti`, `pagamenti`, `azienda`, `elenchi` (con `elenchi_voci` e `codici_iva`).
- **Operatività**: `sedi` (con `sedi_operatori`, la squadra), `registro` (turni svolti o saltati), `variazioni` e `straordinari` (con le rispettive squadre), `assenze`, `ispezioni` (con `ispezioni_voti`), `preventivi` (con `preventivi_righe`).
- **Contabilità**: `fatture` (con `fatture_righe`, `fatture_scadenze`, `fatture_preventivi` e `fatture_sdi_storia`), `acquisti` (con `acquisti_righe` e `acquisti_scadenze`), `movimenti` di prima nota, `abbinamenti` (quale incasso, pagamento o nota di credito salda quale fattura e quale rata), `cu`.
- **App dipendenti**: `agenda` (turni pubblicati per ogni dipendente) e `timbrature`.

Il database stesso impedisce i dati incoerenti. Non si può eliminare un cliente che ha sedi o fatture, né registrare una fattura per un cliente che non esiste. Ogni salvataggio passa dalla funzione `salva_lotto`, che scrive il record e tutte le sue righe in un'unica transazione: o va a buon fine tutto o niente. Gli eventuali campi che l'app aggiungerà in futuro finiscono nella colonna `extra` (JSON) finché non avranno una colonna propria.

Per interrogare i dati usa le tabelle direttamente da Supabase (Table Editor o SQL Editor), ad esempio:

```sql
select f.numero, f.data, c.nome, sum(r.qta * r.prezzo) as imponibile
from fatture f
join clienti c on c.id = f.cliente_id
join fatture_righe r on r.fattura_id = f.id
group by f.id, c.nome
order by f.data desc;
```

### Passaggio dalla vecchia tabella `docs`

Fino a ottobre 2026 tutti i dati stavano nella tabella `docs` (un record JSON per riga). Dopo aver eseguito `schema_v2.sql`, alla prima apertura il gestionale propone **Trasferisci i dati**. Il trasferimento:
- copia tutto nelle nuove tabelle senza toccare `docs`, che resta come copia di sicurezza;
- quando un documento fa riferimento a un dato eliminato (per esempio una fattura di un cliente cancellato), crea un record "recuperato" al suo posto, così nessun documento va perso;
- alla fine mostra quanti record sono stati trasferiti per archivio e l'elenco delle sistemazioni fatte.

Da **Impostazioni → Ripeti il trasferimento** si possono aggiungere i record che mancassero, senza toccare quelli già presenti. Quando avrai verificato i dati per qualche settimana potrai eliminare la vecchia tabella con `drop table public.docs;`.

## Moduli facoltativi

Alcune funzioni sono **moduli** che si attivano per azienda, per poterle includere o no nell'abbonamento:

- L'elenco dei moduli attivi è la colonna `moduli` della tabella `impostazioni` (oggi c'è una sola azienda). Nella versione per più aziende passerà alla tabella delle aziende e potrà cambiarlo solo il fornitore dell'app.
- La tabella `archivi` dice a quale modulo appartiene ogni archivio. Con il modulo spento il database **non fa né leggere né salvare** i suoi dati (regole di sicurezza e funzione `salva_lotto`), e l'app nasconde il menu. I dati restano conservati e ricompaiono riaccendendolo.

### Modulo Gare d'appalto
- **Gare e offerte**: gare pubbliche e richieste di offerta private, con ente, CIG, procedura, criterio, importi, date (sopralluogo, chiarimenti, scadenza, apertura buste) e avanzamento.
- **Requisiti** confrontati con i **documenti dell'impresa** (DURC, visura, certificazioni ISO, fascia di classificazione, polizze) e le loro scadenze.
- **Documenti da presentare** con stato e file allegati (spazio file privato `allegati` di Supabase).
- **Calcolo dell'offerta**:
  - ore per ambiente (m² × passaggi ÷ resa) e costo del lavoro dalle tabelle per livello;
  - personale da assorbire (clausola sociale), materiali, spese generali e utile;
  - ribasso calcolato sulla parte ribassabile (senza manodopera e oneri) oppure su tutta l'offerta: si sceglie in Gare → Regole del ribasso per tutte le gare o solo per alcuni enti, e si può cambiare nella singola gara; avvisi rispetto alla stima dell'ente;
  - simulazione del punteggio economico (lineare, bilineare, proporzionale inversa).
- **Esito** con concorrenti, ribassi e punteggi. **Garanzie** (provvisoria e definitiva) e **contratto** con scadenze.
- Dalla gara vinta si crea **cliente e sedi** con un clic: codice ufficio PA, scissione dei pagamenti e CIG riportato nelle fatture.
- **Statistiche**: tasso di vittoria, ribassi vincenti per ente, concorrenti più frequenti, motivi delle sconfitte.
- **Avvisi** in Oggi per scadenze di offerte, sopralluoghi, chiarimenti, documenti, garanzie e contratti.
- **Percorso guidato dello stato**: nella scheda si avanza di una fase alla volta, con conferma se mancano documenti, requisiti o il calcolo; si può tornare indietro di un passo. Nel modulo Nuova gara lo stato resta libero per registrare gare passate.
- **Importa storico**: le gare degli anni passati si caricano da Excel (.xlsx) o CSV con anteprima, controllo degli errori e dei doppioni. Il modello da compilare è `modelli/storico-gare.xlsx` (fogli Gare, Esempio, Istruzioni).
- **Bandi suggeriti**: ogni mattina alle 6:20 il database scarica dalla Piattaforma di pubblicità a valore legale di ANAC (dove dal 2024 si pubblicano tutti i bandi pubblici italiani) i bandi, le indagini di mercato e gli esiti dei servizi di pulizia (codici CPV 909…) di tutta Italia. Nessuna password: sono dati pubblici. L'app li valuta per l'impresa e mostra un punteggio con i motivi:
  - zona: province e regioni scelte nei **Criteri di ricerca** (all'inizio quelle della sede dell'impresa);
  - importo rispetto ai limiti indicati e alla **fascia di classificazione** (DM 274/1997, importo annuo);
  - parole che indicano un altro mestiere (cassonetti, disinfestazione, spurgo…), modificabili;
  - giorni alla scadenza e documenti dell'impresa che a quella data saranno scaduti.

  Da un bando, con **Aggiungi alle mie gare** (anche un solo lotto) si apre la nuova gara già compilata: ente, CIG, procedura, criterio, base di gara, durata, scadenza e ora, piattaforma e link all'avviso. La scheda **Esiti in zona** mostra le gare aggiudicate vicine, con aggiudicatario e ribasso. In Oggi compare l'avviso dei nuovi bandi adatti. La ricerca si può anche avviare a mano (**Cerca ora**). Il servizio di ricerca di ANAC non è un'interfaccia documentata ufficialmente: se cambiasse, la pagina mostra l'errore dell'ultima ricerca.
- **Modelli Word**: dalla scheda di una gara si genera un documento Word già compilato con i dati dell'impresa, della gara e del calcolo dell'offerta (importi anche in lettere). Ci sono cinque modelli di base nella cartella `modelli/`; l'impresa può caricare i propri (tabella `modelli_gara`, file nello spazio `allegati`). Nei modelli i dati si indicano con segnaposto tra graffe, ad esempio `{impresa.denominazione}`, `{gara.cig}`, `{offerta.totale}`; le righe ripetute con `{#voci}…{/voci}`. L'elenco completo è in Gare → Modelli. La compilazione avviene nel browser, senza server aggiuntivi.

Chi aveva già installato il modulo prima dei modelli Word deve rilanciare `supabase/modulo_gare.sql` (si può rieseguire senza perdere dati): finché non lo fa, il resto del modulo funziona e la pagina Modelli spiega cosa fare.

I valori del costo del lavoro nei dati di esempio sono dimostrativi: vanno sostituiti con le tabelle del Ministero del Lavoro in vigore.

## Conto economico (contabilità generale)

In **Incassi e contabilità → Conto economico** l'impresa vede un bilancio di massima dell'anno, riclassificato: valore della produzione, valore aggiunto, margine operativo lordo, risultato operativo, risultato prima delle imposte e netto. Si può confrontare con l'anno precedente o vedere mese per mese, aprire ogni gruppo e ogni voce fino alle singole registrazioni, ed esportare in CSV.

- **Da dove vengono i numeri**: fatture di vendita (imponibile, per data della fattura), fatture d'acquisto (imponibile, per data del documento, sulla loro *voce di costo*), uscite ed entrate di prima nota che hanno una *voce del conto economico* (stipendi, contributi, spese bancarie, carburante…), e le **registrazioni senza movimento di cassa** (ammortamenti, costi di competenza).
- **Piano dei conti**: 23 voci predefinite raggruppate come nel conto economico; si rinominano, si aggiungono e si mettono "Non in uso" da *Piano dei conti*.
- **Facile da tenere**: la voce viene proposta dalla causale di prima nota e dalla categoria del fornitore; i movimenti che si ripetono (stipendi, affitti) si registrano una volta con "Ripeti ogni mese"; le registrazioni senza voce compaiono in "Da classificare" e si sistemano tutte da un'unica finestra.
- Incassi e pagamenti di fatture restano su "Non incide": la fattura è già nel conto economico. Gli importi sono senza IVA.

## Come funziona

- **Tipi di pagamento e incasso** (Contabilità → Tipi di pagamento): rimessa diretta, bonifico, RiBa, SDD, contanti, assegno, POS, PagoPA e tutti gli strumenti della fattura elettronica (MP01–MP23). Ogni tipo definisce i giorni delle rate, il calcolo da data fattura o fine mese, il giorno fisso, i mesi esclusi, l'IVA alla prima rata e il conto predefinito. Clienti e fornitori hanno il loro tipo; le fatture lo propongono e calcolano le rate, modificabili a mano. Lo **Scadenzario** elenca tutte le rate aperte.

- **Permessi**: il titolare (l'email in `impostazioni`) legge e scrive tutto. Ogni dipendente legge solo la propria agenda e le proprie timbrature, e può solo aggiungere timbrature proprie. Lo impone il database stesso (Row Level Security), non l'app.
- **Agenda dei dipendenti**: il gestionale pubblica per ogni dipendente con email i turni da ieri ai prossimi 14 giorni. Lo rifà ogni volta che cambi turni, sedi o assenze e ogni 15 minuti finché resta aperto. Se nessuno apre il gestionale per più di due settimane, l'agenda dei dipendenti si esaurisce.
- **Timbrature**: l'ora è quella del server, non del telefono. Si possono timbrare solo i turni della propria agenda, e solo il giorno stesso. La fine richiede prima l'inizio. Le correzioni del titolare restano segnate come "corretta".
- **Posizione GPS**: è disattivata finché non la attivi in Impostazioni. In Italia è un controllo a distanza (art. 4 Statuto dei Lavoratori): verifica prima con il consulente del lavoro.

## Fattura elettronica

1. **Impostazioni → Dati della tua impresa**: denominazione, partita IVA, regime fiscale, sede, IBAN, REA. Finiscono in ogni fattura.
2. Nelle schede **clienti** servono partita IVA (aziende) o codice fiscale (condomini e privati), indirizzo, CAP, comune e il codice destinatario SdI (o la PEC). Partita IVA e codice fiscale vengono controllati.
3. In **Fatture di vendita** il pulsante **XML** controlla i dati obbligatori e genera il file FatturaPA (formato 1.2, specifiche 1.9). Ogni riga ha la sua aliquota o natura (N6.7 inversione contabile, N1, N2.2...). Il file include anche la ritenuta 4% dei condomini (causale W), la scissione dei pagamenti, il bollo virtuale, le scadenze con IBAN, l'ordine/CIG/CUP e la fattura collegata alle note di credito. **Scarica XML da inviare** crea uno zip con tutte le fatture ancora da trasmettere.
4. Carica i file sul portale **Fatture e Corrispettivi** dell'Agenzia delle Entrate (Fatturazione elettronica → Trasmissione) o dal tuo intermediario, **entro 12 giorni** dalla data della fattura.
5. Aggiorna lo **stato SdI** (inviata, consegnata, non consegnata, scartata). Le fatture trasmesse non si possono eliminare: si corregge con una nota di credito. In **Oggi** compaiono gli avvisi per scarti e ritardi.
6. **Copia di cortesia**: versione stampabile o PDF da mandare al cliente, obbligatoria di fatto quando la fattura resta nell'area riservata (codice 0000000).
7. **Imposta di bollo**: in Impostazioni c'è il riepilogo trimestrale (2 € per fattura con più di 77,47 € senza IVA, F24 codici 2521–2524). Fa fede il calcolo dell'Agenzia nel portale.
8. **Fatture d'acquisto → Importa XML**: carica i file .xml, .xml.p7m o .zip scaricati dal portale. Crea il fornitore se manca e registra righe, IVA, ritenuta e scadenze, saltando i doppioni.

Prima di usarla in produzione fai controllare dal commercialista un XML di prova per ogni caso (condominio con ritenuta, azienda in inversione contabile, nota di credito). Puoi anche verificare i file con il controllo gratuito del portale.

## Da sapere

- **Piano gratuito di Supabase**: il progetto viene messo in pausa dopo una settimana senza utilizzo e non include backup automatici. Per dati contabili valuta il piano Pro; in ogni caso usa ogni tanto **Esporta dati** come copia di sicurezza.
- **Email di sistema**: il servizio email incluso in Supabase invia pochi messaggi all'ora. Se registri molti dipendenti insieme, alcuni potrebbero dover riprovare più tardi; per un uso intenso si configura un SMTP proprio (Authentication → Emails).
