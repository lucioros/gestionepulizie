-- =====================================================================
--  Gestione impresa pulizie · PIÙ IMPRESE NELLO STESSO DATABASE
--  Registrazione autonoma, prova gratuita, abbonamenti per modulo.
--
--  Da eseguire in Supabase (SQL Editor) PER ULTIMO, dopo schema.sql,
--  schema_v2.sql, modulo_gare.sql, contabilita.sql, bandi.sql e
--  collaboratori.sql. Si può rieseguire.
--
--  Cosa fa
--  - aziende: le imprese registrate. Ogni dato del gestionale appartiene a
--    un'impresa (colonna azienda_id) e le regole di accesso lo tengono
--    separato da quello delle altre. Le chiavi diventano "impresa + codice",
--    così codici come "banca" o "c_stipendi" possono ripetersi tra imprese,
--    e un dato non può mai collegarsi a quello di un'altra impresa.
--  - membri: chi entra nel gestionale di un'impresa (titolare e collaboratori).
--  - abbonamenti: per ogni impresa i moduli base, fatture, contabilita, gare,
--    con stato (prova, attivo, sospeso) e scadenza. Si legge sempre; si
--    modifica solo con il modulo attivo. Scaduto tutto, l'impresa resta in
--    sola lettura e dopo "giorni_cancellazione" viene cancellata.
--  - gestori: chi gestisce il servizio (tu): vede le imprese, prolunga le
--    prove, attiva i moduli.
--  - registra_azienda(): crea l'impresa del nuovo utente, con 15 giorni di
--    prova di tutti i moduli e i dati di partenza.
--
--  Se il database ha già i dati di un'impresa (installazione con un solo
--  titolare), diventano la prima impresa, con tutti i moduli attivi e
--  protetta dalla cancellazione automatica.
-- =====================================================================
set client_min_messages = warning;

-- ---------------------------------------------------------------------
-- 1. Imprese, membri, abbonamenti, gestori, impostazioni del servizio
-- ---------------------------------------------------------------------
create table if not exists public.aziende (
  id               uuid primary key default gen_random_uuid(),
  ragione_sociale  text not null,
  piva             text,
  email            text,
  creata_il        timestamptz not null default now(),
  condizioni_il    timestamptz,             -- accettazione condizioni di servizio
  privacy_il       timestamptz,             -- accettazione accordo sul trattamento dei dati
  protetta         boolean not null default false,  -- mai cancellata in automatico
  file_vecchi      boolean not null default false,  -- file caricati prima del multi-azienda
  note             text
);

create table if not exists public.membri (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  azienda_id    uuid not null references public.aziende (id) on delete cascade,
  ruolo         text not null check (ruolo in ('titolare', 'collaboratore')),
  utente        text unique check (utente is null or utente ~ '^[a-z0-9][a-z0-9._-]{2,29}$'),
  nome          text,
  moduli        text[] not null default '{}',
  attivo        boolean not null default true,
  creato_il     timestamptz not null default now(),
  aggiornato_il timestamptz not null default now()
);
create index if not exists membri_azienda on public.membri (azienda_id);

create table if not exists public.abbonamenti (
  azienda_id    uuid not null references public.aziende (id) on delete cascade,
  modulo        text not null check (modulo in ('base', 'fatture', 'contabilita', 'gare')),
  stato         text not null default 'prova' check (stato in ('prova', 'attivo', 'sospeso')),
  scade         date not null,
  note          text,
  aggiornato_il timestamptz not null default now(),
  primary key (azienda_id, modulo)
);

create table if not exists public.gestori (
  email text primary key check (email = lower(email))
);

create table if not exists public.servizio (
  id                    int primary key default 1 check (id = 1),
  prova_giorni          int not null default 15,
  giorni_cancellazione  int not null default 60,
  pagamento             text   -- istruzioni per il pagamento mostrate nell'app (IBAN, causale...)
);
insert into public.servizio (id) values (1) on conflict (id) do nothing;

-- piano dei conti predefinito, copiato in ogni nuova impresa
create table if not exists public.modello_conti_economici (
  id text primary key, nome text not null, tipo text not null, gruppo text not null, ordine int);
insert into public.modello_conti_economici (id, nome, tipo, gruppo, ordine) values
  ('r_servizi','Servizi di pulizia (fatture emesse)','ricavo','vendite',10),
  ('r_altri','Altri ricavi e rimborsi','ricavo','altri_ricavi',20),
  ('r_contributi','Contributi e agevolazioni','ricavo','altri_ricavi',21),
  ('r_interessi','Interessi attivi','ricavo','fin_proventi',30),
  ('c_prodotti','Prodotti di pulizia','costo','materiali',100),
  ('c_attrezzature','Attrezzature e piccoli macchinari','costo','materiali',101),
  ('c_dpi','Divise e DPI','costo','materiali',102),
  ('c_carburante','Carburante e trasporti','costo','servizi',110),
  ('c_professionali','Consulenze e servizi professionali','costo','servizi',111),
  ('c_manutenzioni','Manutenzioni','costo','servizi',112),
  ('c_assicurazioni','Assicurazioni','costo','servizi',113),
  ('c_subappalti','Subappalti e collaborazioni','costo','servizi',114),
  ('c_utenze','Utenze e telefonia','costo','servizi',115),
  ('c_affitto','Affitti','costo','beni_terzi',120),
  ('c_noleggi','Noleggi','costo','beni_terzi',121),
  ('c_stipendi','Stipendi netti','costo','personale',130),
  ('c_contributi','Contributi INPS e INAIL','costo','personale',131),
  ('c_tfr','TFR e altri costi del personale','costo','personale',132),
  ('c_ammortamenti','Ammortamenti','costo','ammortamenti',140),
  ('c_tasse','Tributi, bolli e tasse diverse','costo','oneri_diversi',150),
  ('c_altri','Altri costi','costo','oneri_diversi',151),
  ('c_banca','Spese e interessi bancari','costo','fin_oneri',160),
  ('c_imposte','Imposte sul reddito (IRES, IRAP, IRPEF)','costo','imposte',170)
on conflict (id) do nothing;

-- tabelle che NON appartengono a un'impresa
create or replace function public.tabelle_comuni() returns text[]
language sql immutable set search_path = public as $$
  select array['aziende','membri','abbonamenti','gestori','servizio','modello_conti_economici',
               'archivi','archivi_figli','permessi_archivi','collaboratori']
$$;

-- ---------------------------------------------------------------------
-- 2. Colonna azienda_id e prima impresa (solo la prima volta)
-- ---------------------------------------------------------------------
do $$
declare
  t text; az uuid; tit uuid; tit_email text; ha_dati boolean;
  tenant text[];
begin
  select array_agg(table_name::text order by table_name) into tenant
    from information_schema.tables
   where table_schema = 'public' and table_type = 'BASE TABLE'
     and not (table_name::text = any(public.tabelle_comuni()));

  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'clienti' and column_name = 'azienda_id') then
    return;  -- già migrato
  end if;

  select lower(email_titolare) into tit_email from public.impostazioni where id = 1;
  select id into tit from auth.users where lower(email) = tit_email;
  select exists (select 1 from public.clienti) or exists (select 1 from public.operatori)
      or exists (select 1 from public.fatture) or exists (select 1 from public.gare) into ha_dati;

  if tit_email is not null then
    insert into public.gestori (email) values (tit_email) on conflict do nothing;
  end if;

  if tit is not null or ha_dati then
    insert into public.aziende (ragione_sociale, piva, email, protetta, file_vecchi, condizioni_il, privacy_il)
    values (coalesce((select nullif(trim(denominazione), '') from public.azienda where id = 'azienda'), 'La mia impresa'),
            (select piva from public.azienda where id = 'azienda'), tit_email, true, true, now(), now())
    returning id into az;
    insert into public.abbonamenti (azienda_id, modulo, stato, scade)
    select az, m, 'attivo', date '2099-12-31' from unnest(array['base','fatture','contabilita','gare']) m;
    if tit is not null then
      insert into public.membri (user_id, azienda_id, ruolo, nome) values (tit, az, 'titolare', tit_email);
    end if;
    if to_regclass('public.collaboratori') is not null then
      insert into public.membri (user_id, azienda_id, ruolo, utente, nome, moduli, attivo)
      select id, az, 'collaboratore', utente, nome, moduli, attivo from public.collaboratori
      on conflict (user_id) do nothing;
    end if;
  end if;

  foreach t in array tenant loop
    execute format('alter table public.%I add column azienda_id uuid', t);
    if az is not null then
      execute format('update public.%I set azienda_id = $1', t) using az;
    else
      execute format('delete from public.%I', t);  -- database nuovo: i dati di partenza si creano per ogni impresa
    end if;
    execute format('alter table public.%I alter column azienda_id set not null', t);
    execute format('alter table public.%I add constraint %I foreign key (azienda_id) references public.aziende (id) on delete cascade',
                   t, t || '_azienda_fk');
    execute format('create index if not exists %I on public.%I (azienda_id)', t || '_azienda_idx', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. Chiavi "impresa + codice" e collegamenti dentro la stessa impresa
-- ---------------------------------------------------------------------
do $$
declare
  r record; m text[]; cols text; rest text; tenant text[];
begin
  select array_agg(table_name::text) into tenant
    from information_schema.tables
   where table_schema = 'public' and table_type = 'BASE TABLE'
     and not (table_name::text = any(public.tabelle_comuni()));

  create temp table _fk on commit drop as
    select c.conrelid::regclass::text tab, c.conname::text nome, pg_get_constraintdef(c.oid) def
      from pg_constraint c
     where c.contype = 'f' and c.connamespace = 'public'::regnamespace
       and c.conrelid::regclass::text = any(tenant)
       and c.confrelid <> 'public.aziende'::regclass
       and pg_get_constraintdef(c.oid) not like '%azienda_id%';

  for r in select * from _fk loop
    execute format('alter table public.%I drop constraint %I', r.tab, r.nome);
  end loop;

  for r in select c.conrelid::regclass::text tab, c.conname::text nome, c.contype, pg_get_constraintdef(c.oid) def
             from pg_constraint c
            where c.contype in ('p', 'u') and c.connamespace = 'public'::regnamespace
              and c.conrelid::regclass::text = any(tenant)
              and pg_get_constraintdef(c.oid) not like '%azienda_id%' loop
    m := regexp_match(r.def, '^(PRIMARY KEY|UNIQUE) \((.*)\)$');
    execute format('alter table public.%I drop constraint %I', r.tab, r.nome);
    execute format('alter table public.%I add constraint %I %s (azienda_id, %s)', r.tab, r.nome, m[1], m[2]);
  end loop;

  for r in select * from _fk loop
    m := regexp_match(r.def, '^FOREIGN KEY \((.*?)\) REFERENCES ([^(]+)\((.*?)\)(.*)$');
    cols := m[1];
    rest := replace(m[4], 'ON DELETE RESTRICT', '');                    -- NO ACTION: si controlla a fine istruzione
    rest := replace(rest, 'ON DELETE SET NULL', 'ON DELETE SET NULL (' || cols || ')');
    execute format('alter table public.%I add constraint %I foreign key (azienda_id, %s) references %s (azienda_id, %s) %s',
                   r.tab, r.nome, cols, m[2], m[3], rest);
  end loop;
end $$;

-- indici unici fuori dai vincoli
drop index if exists public.timbrature_una_per_tipo;
create unique index if not exists timbrature_una_per_tipo on public.timbrature (azienda_id, operatore_id, turno_id, tipo);
-- l'email dell'app dipendenti resta unica in tutto il servizio: identifica impresa e dipendente

-- ---------------------------------------------------------------------
-- 4. Chi è collegato: impresa, ruolo, moduli
-- ---------------------------------------------------------------------
create or replace function public.mia_azienda() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select azienda_id from membri where user_id = auth.uid() and attivo),
    (select azienda_id from operatori
      where lower(email_app) = lower(auth.jwt() ->> 'email') and coalesce(attivo, true) limit 1))
$$;

do $$
declare t text;
begin
  for t in select table_name::text from information_schema.columns
            where table_schema = 'public' and column_name = 'azienda_id'
              and not (table_name::text = any(public.tabelle_comuni())) loop
    execute format('alter table public.%I alter column azienda_id set default public.mia_azienda()', t);
  end loop;
end $$;

create or replace function public.is_titolare() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membri where user_id = auth.uid() and attivo and ruolo = 'titolare')
$$;

create or replace function public.is_gestore() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from gestori where email = lower(auth.jwt() ->> 'email'))
$$;

create or replace function public.mio_operatore() returns text
language sql stable security definer set search_path = public as $$
  select id from operatori
   where lower(email_app) = lower(auth.jwt() ->> 'email') and coalesce(attivo, true)
     and azienda_id = public.mia_azienda()
   limit 1
$$;

create or replace function public.gps_attivo() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select gps_attivo from impostazioni where azienda_id = public.mia_azienda() limit 1), false)
$$;

-- moduli di lavoro del membro collegato (il titolare li ha tutti); null se non è un membro attivo
create or replace function public.miei_moduli() returns text[]
language sql stable security definer set search_path = public as $$
  select case when ruolo = 'titolare' then public.moduli_collaboratori() else moduli end
    from membri where user_id = auth.uid() and attivo
$$;

-- il modulo è pagato (o in prova) e non scaduto?
create or replace function public.modulo_attivo(p_modulo text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from abbonamenti
                  where azienda_id = public.mia_azienda() and modulo = p_modulo
                    and stato in ('prova', 'attivo') and scade >= (now() at time zone 'Europe/Rome')::date)
$$;

-- può leggere (p_scrivi = false) o modificare (true) la tabella?
create or replace function public.puo(p_tab text, p_scrivi boolean) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case when m.ruolo = 'titolare' then true
                else (case when p_scrivi then a.scrivi else a.leggi end) && (m.moduli || '{*}'::text[]) end
      from membri m left join permessi_archivi a on a.tab = p_tab
     where m.user_id = auth.uid() and m.attivo), false)
$$;

-- ---------------------------------------------------------------------
-- 5. Modulo in abbonamento di ogni tabella
-- ---------------------------------------------------------------------
alter table public.permessi_archivi drop constraint if exists permessi_archivi_modulo_check;
update public.permessi_archivi set modulo = case
  when tab in ('fatture','fatture_righe','fatture_scadenze','fatture_preventivi','fatture_sdi_storia',
               'acquisti','acquisti_righe','acquisti_scadenze','cu','fornitori','conti_economici') then 'fatture'
  when tab in ('movimenti','abbinamenti','scritture','conti') then 'contabilita'
  when tab in ('gare','gare_voci','gare_personale','gare_documenti','gare_concorrenti','costi_lavoro',
               'costi_lavoro_livelli','documenti_impresa','modelli_gara','bandi','bandi_ricerche') then 'gare'
  else 'base' end;
alter table public.permessi_archivi add constraint permessi_archivi_modulo_check
  check (modulo in ('base', 'fatture', 'contabilita', 'gare'));
update public.archivi a set modulo = p.modulo from public.permessi_archivi p where p.tab = a.tab;

-- ---------------------------------------------------------------------
-- 6. Regole di accesso (Row Level Security)
--    lettura: stessa impresa + permesso del membro
--    scrittura: in più il modulo deve essere attivo (pagato o in prova)
-- ---------------------------------------------------------------------
do $$
declare r record; p record; l text; s text;
begin
  for r in select a.tab, a.modulo from permessi_archivi a
            where to_regclass('public.' || a.tab) is not null loop
    for p in select policyname from pg_policies where schemaname = 'public' and tablename = r.tab loop
      execute format('drop policy %I on public.%I', p.policyname, r.tab);
    end loop;
    l := format('azienda_id = (select public.mia_azienda()) and (select public.puo(%L, false))', r.tab);
    s := format('azienda_id = (select public.mia_azienda()) and (select public.puo(%L, true)) and (select public.modulo_attivo(%L))',
                r.tab, r.modulo);
    execute format('alter table public.%I enable row level security', r.tab);
    execute format('create policy accesso_lettura on public.%I for select to authenticated using (%s)', r.tab, l);
    execute format('create policy accesso_inserimento on public.%I for insert to authenticated with check (%s)', r.tab, s);
    execute format('create policy accesso_modifica on public.%I for update to authenticated using (%s) with check (%s)', r.tab, s, s);
    execute format('create policy accesso_eliminazione on public.%I for delete to authenticated using (%s)', r.tab, s);
  end loop;
end $$;

-- app dipendenti: la propria agenda e le proprie timbrature, nella propria impresa
create policy agenda_dipendente on public.agenda for select to authenticated
  using (azienda_id = (select public.mia_azienda()) and operatore_id = (select public.mio_operatore()));
create policy timb_dip_lettura on public.timbrature for select to authenticated
  using (azienda_id = (select public.mia_azienda()) and operatore_id = (select public.mio_operatore()));
create policy timb_dip_inserimento on public.timbrature for insert to authenticated
  with check (azienda_id = (select public.mia_azienda()) and operatore_id = (select public.mio_operatore())
              and (select public.modulo_attivo('base')));

-- impostazioni: le leggono i membri, le cambia il titolare
do $$ declare p record; begin
  for p in select policyname, tablename from pg_policies where schemaname = 'public' and tablename in ('impostazioni', 'docs') loop
    execute format('drop policy %I on public.%I', p.policyname, p.tablename);
  end loop;
end $$;
create policy imp_lettura on public.impostazioni for select to authenticated
  using (azienda_id = (select public.mia_azienda()) and (select public.miei_moduli()) is not null);
create policy imp_titolare on public.impostazioni for all to authenticated
  using (azienda_id = (select public.mia_azienda()) and (select public.is_titolare()))
  with check (azienda_id = (select public.mia_azienda()) and (select public.is_titolare()));
-- vecchio archivio a documenti (prima versione dell'app)
create policy docs_titolare on public.docs for all to authenticated
  using (azienda_id = (select public.mia_azienda()) and (select public.is_titolare()))
  with check (azienda_id = (select public.mia_azienda()) and (select public.is_titolare()));
create policy docs_agenda_dipendente on public.docs for select to authenticated
  using (azienda_id = (select public.mia_azienda()) and col = 'agenda' and id = (select public.mio_operatore()));

-- tabelle comuni: si leggono solo i propri dati; si modificano con le funzioni
alter table public.aziende enable row level security;
alter table public.membri enable row level security;
alter table public.abbonamenti enable row level security;
alter table public.gestori enable row level security;
alter table public.servizio enable row level security;
alter table public.modello_conti_economici enable row level security;
drop policy if exists lettura on public.aziende;
create policy lettura on public.aziende for select to authenticated using (id = (select public.mia_azienda()));
drop policy if exists lettura on public.membri;
create policy lettura on public.membri for select to authenticated
  using (user_id = auth.uid() or (azienda_id = (select public.mia_azienda()) and (select public.is_titolare())));
drop policy if exists lettura on public.abbonamenti;
create policy lettura on public.abbonamenti for select to authenticated using (azienda_id = (select public.mia_azienda()));
drop policy if exists lettura on public.servizio;
create policy lettura on public.servizio for select to authenticated using (true);
revoke all on public.aziende, public.membri, public.abbonamenti, public.gestori, public.servizio,
              public.modello_conti_economici from anon, authenticated;
grant select on public.aziende, public.membri, public.abbonamenti, public.servizio to authenticated;
grant all on public.aziende, public.membri, public.abbonamenti, public.gestori, public.servizio,
             public.modello_conti_economici to service_role;

-- file allegati: ogni impresa nella sua cartella (il primo pezzo del percorso è l'id dell'impresa)
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    drop policy if exists allegati_titolare on storage.objects;
    drop policy if exists allegati_accesso on storage.objects;
    create policy allegati_accesso on storage.objects for all to authenticated
      using (bucket_id = 'allegati' and (select public.miei_moduli()) is not null
             and ((storage.foldername(name))[1] = (select public.mia_azienda())::text
                  or exists (select 1 from public.aziende where id = (select public.mia_azienda()) and file_vecchi)))
      with check (bucket_id = 'allegati' and (select public.miei_moduli()) is not null
             and (storage.foldername(name))[1] = (select public.mia_azienda())::text);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 7. Funzioni esistenti adattate all'impresa
-- ---------------------------------------------------------------------
do $$
declare d text;
begin
  d := pg_get_functiondef('public.salva_lotto(jsonb)'::regprocedure);
  if position('on conflict (id)' in d) > 0 then
    d := replace(d, 'on conflict (id)', 'on conflict (azienda_id, id)');
    d := replace(d, 'raise exception ''Il modulo "%" non è attivo'', m',
                    'raise exception ''Il modulo "%" non è attivo: attivalo dall''''abbonamento'', m');
    execute d;
  end if;
end $$;

create or replace function public.controlla_timbratura() returns trigger
language plpgsql security definer set search_path = public as $$
declare op text; az uuid := public.mia_azienda();
begin
  if public.puo('timbrature', true) then
    new.corretta := (tg_op = 'UPDATE') or new.corretta;
    return new;
  end if;
  op := public.mio_operatore();
  if op is null then
    raise exception 'Il tuo account non è collegato a nessun dipendente attivo';
  end if;
  new.azienda_id   := az;
  new.operatore_id := op;
  new.ts           := now();
  new.utente       := auth.uid();
  new.corretta     := false;
  if new.data < (now() at time zone 'Europe/Rome')::date - 1
     or new.data > (now() at time zone 'Europe/Rome')::date + 1 then
    raise exception 'Si può timbrare solo un turno di oggi';
  end if;
  if not exists (
    select 1 from agenda a,
         jsonb_array_elements(coalesce(a.data->'giorni', '[]'::jsonb)) g,
         jsonb_array_elements(coalesce(g->'turni', '[]'::jsonb)) t
     where a.azienda_id = az and a.operatore_id = op and t->>'id' = new.turno_id) then
    raise exception 'Questo turno non è nella tua agenda';
  end if;
  if new.tipo = 'fine' and not exists (
    select 1 from timbrature
     where azienda_id = az and operatore_id = op and turno_id = new.turno_id and tipo = 'inizio') then
    raise exception 'Segna prima l''inizio del lavoro';
  end if;
  return new;
end $$;

create or replace function public.prossimo_progressivo() returns integer
language plpgsql volatile security definer set search_path = public as $$
declare n integer;
begin
  if not (public.puo('fatture', true) and public.modulo_attivo('fatture')) then
    raise exception 'Serve il modulo Fatture' using errcode = '42501';
  end if;
  update azienda set progressivo = coalesce(progressivo, 0) + 1
   where id = 'azienda' and azienda_id = public.mia_azienda() returning progressivo into n;
  if n is null then raise exception 'Inserisci prima i dati della tua impresa' using errcode = 'P0002'; end if;
  return n;
end $$;

-- bandi: ogni impresa ha i suoi, cercati con i suoi criteri
drop function if exists public.bandi_importa(jsonb);
create or replace function public.bandi_importa(j jsonb, p_az uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; b public.bandi; n_letti int := 0; n_nuovi int := 0; ins boolean;
begin
  for x in select * from jsonb_array_elements(coalesce(j->'content', '[]')) loop
    n_letti := n_letti + 1;
    b := public.bandi_normalizza(x);
    if b.id is null then continue; end if;
    insert into public.bandi as t (azienda_id, id, fonte, tipologia, momento, titolo, descrizione, ente, ente_cf, procedura, criterio, valore,
        valore_vincente, aggiudicatari, provincia, comune, pubblicazione, scadenza, ora_scadenza, lotti, link_documenti, link_ted, url)
    values (p_az, b.id, b.fonte, b.tipologia, b.momento, b.titolo, b.descrizione, b.ente, b.ente_cf, b.procedura, b.criterio, b.valore,
        b.valore_vincente, b.aggiudicatari, b.provincia, b.comune, b.pubblicazione, b.scadenza, b.ora_scadenza, b.lotti, b.link_documenti,
        b.link_ted, b.url)
    on conflict (azienda_id, id) do update set titolo = excluded.titolo, descrizione = excluded.descrizione, ente = excluded.ente,
        procedura = excluded.procedura, criterio = excluded.criterio, valore = excluded.valore, valore_vincente = excluded.valore_vincente,
        aggiudicatari = excluded.aggiudicatari, provincia = excluded.provincia, comune = excluded.comune, scadenza = excluded.scadenza,
        ora_scadenza = excluded.ora_scadenza, lotti = excluded.lotti, link_documenti = excluded.link_documenti,
        link_ted = excluded.link_ted, aggiornato_il = now()
    returning (xmax = 0) into ins;
    if ins then n_nuovi := n_nuovi + 1; end if;
  end loop;
  return jsonb_build_object('letti', n_letti, 'nuovi', n_nuovi);
end $$;

create or replace function public.cerca_bandi_per(p_az uuid, p_giorni integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cpv text; da date; a date; fine date := (now() at time zone 'Europe/Rome')::date; j jsonb; r jsonb;
  tot_letti int := 0; tot_nuovi int := 0; err text; avviso text := null;
begin
  p_giorni := least(greatest(coalesce(p_giorni, 3), 1), 90);
  select string_agg(c, ',') into cpv from (
    select regexp_replace(v #>> '{}', '\D', '', 'g') c from public.elenchi e, jsonb_array_elements(coalesce(e.extra->'cpv', '[]')) v
     where e.azienda_id = p_az and e.id = 'bandiRicerca') z where length(c) between 3 and 8;
  cpv := coalesce(cpv, '909');
  da := fine - p_giorni;
  begin
    while da <= fine loop
      a := least(da + 9, fine);
      j := public.bandi_scarica('https://pubblicitalegale.anticorruzione.it/api/v0/avvisi-full-text-specializzata?page=0&pageSize=1000'
        || '&dataPubblicazioneStart=' || to_char(da, 'DD/MM/YYYY') || '&dataPubblicazioneEnd=' || to_char(a, 'DD/MM/YYYY')
        || '&cpv=' || cpv || '&sortField=dataPubblicazione&sortDirection=desc&operatore=AND');
      r := public.bandi_importa(j, p_az);
      tot_letti := tot_letti + (r->>'letti')::int; tot_nuovi := tot_nuovi + (r->>'nuovi')::int;
      if coalesce((j->>'count')::numeric, 0) > jsonb_array_length(coalesce(j->'content', '[]')) then
        avviso := 'Troppi avvisi in un solo periodo: alcuni potrebbero mancare';
      end if;
      da := a + 1;
    end loop;
  exception when others then err := sqlerrm;
  end;
  delete from public.bandi where azienda_id = p_az and pubblicazione < fine - 180 and stato in ('nuovo', 'visto', 'scartato');
  delete from public.bandi_ricerche where azienda_id = p_az and quando < now() - interval '60 days';
  insert into public.bandi_ricerche (azienda_id, dal, al, letti, nuovi, errore)
  values (p_az, fine - p_giorni, fine, tot_letti, tot_nuovi, coalesce(err, avviso));
  return jsonb_build_object('letti', tot_letti, 'nuovi', tot_nuovi, 'errore', err, 'avviso', avviso);
end $$;

-- dall'app: per la propria impresa; dalla ricerca automatica (nessun utente): per tutte le imprese con le Gare attive
create or replace function public.cerca_bandi(p_giorni integer default 3) returns jsonb
language plpgsql security definer set search_path = public as $$
declare az uuid; n int := 0;
begin
  if auth.uid() is not null then
    if not (public.puo('bandi', true) and public.modulo_attivo('gare')) then
      raise exception 'Serve il modulo Gare per cercare i bandi';
    end if;
    return public.cerca_bandi_per(public.mia_azienda(), p_giorni);
  end if;
  for az in select azienda_id from abbonamenti
             where modulo = 'gare' and stato in ('prova', 'attivo') and scade >= (now() at time zone 'Europe/Rome')::date loop
    perform public.cerca_bandi_per(az, p_giorni); n := n + 1;
  end loop;
  return jsonb_build_object('imprese', n);
end $$;

-- ---------------------------------------------------------------------
-- 8. Profilo di chi è collegato
-- ---------------------------------------------------------------------
create or replace function public.mio_profilo() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m membri; a aziende; ab jsonb; oggi date := (now() at time zone 'Europe/Rome')::date;
begin
  select * into m from membri where user_id = auth.uid();
  if not found then
    return jsonb_build_object('ruolo', null, 'gestore', public.is_gestore(),
      'dipendente', public.mio_operatore() is not null);
  end if;
  select * into a from aziende where id = m.azienda_id;
  select coalesce(jsonb_agg(jsonb_build_object('modulo', modulo, 'stato', stato, 'scade', scade,
           'attivo', stato in ('prova', 'attivo') and scade >= oggi) order by modulo), '[]')
    into ab from abbonamenti where azienda_id = m.azienda_id;
  return jsonb_build_object(
    'ruolo', case when not m.attivo then 'disattivato' else m.ruolo end,
    'nome', m.nome, 'utente', m.utente,
    'moduli', to_jsonb(case when m.ruolo = 'titolare' then public.moduli_collaboratori() else m.moduli end),
    'azienda', jsonb_build_object('id', a.id, 'nome', a.ragione_sociale, 'protetta', a.protetta),
    'abbonamenti', ab,
    'cancellazione', (select giorni_cancellazione from servizio where id = 1),
    'pagamento', (select pagamento from servizio where id = 1),
    'gestore', public.is_gestore());
end $$;

-- ---------------------------------------------------------------------
-- 9. Registrazione di una nuova impresa (dal nuovo utente, dopo l'accesso)
-- ---------------------------------------------------------------------
create or replace function public.registra_azienda(p_ragione text, p_piva text, p_accetto boolean)
returns uuid language plpgsql volatile security definer set search_path = public as $$
declare az uuid; em text := lower(auth.jwt() ->> 'email'); giorni int; fine date; v_piva text := regexp_replace(coalesce(p_piva, ''), '\s', '', 'g');
begin
  if auth.uid() is null then raise exception 'Accedi prima di registrare l''impresa' using errcode = '42501'; end if;
  if exists (select 1 from membri where user_id = auth.uid()) then
    raise exception 'Il tuo account è già collegato a un''impresa' using errcode = '23505';
  end if;
  if em like '%@utenti.invalid' then raise exception 'Gli account dei collaboratori non possono registrare un''impresa' using errcode = '42501'; end if;
  if coalesce(trim(p_ragione), '') = '' then raise exception 'Scrivi la ragione sociale' using errcode = '22023'; end if;
  if v_piva !~ '^[0-9]{11}$' then raise exception 'La partita IVA deve avere 11 cifre' using errcode = '22023'; end if;
  if not coalesce(p_accetto, false) then
    raise exception 'Per continuare accetta le condizioni di servizio e l''accordo sul trattamento dei dati' using errcode = '22023';
  end if;
  -- una partita IVA si registra (e prova) una volta sola
  if exists (select 1 from aziende x where x.piva = v_piva) then
    raise exception 'Questa partita IVA è già registrata: chiedi al titolare di aggiungerti come collaboratore' using errcode = '23505';
  end if;
  select prova_giorni into giorni from servizio where id = 1;
  fine := (now() at time zone 'Europe/Rome')::date + coalesce(giorni, 15);

  insert into aziende (ragione_sociale, piva, email, condizioni_il, privacy_il)
  values (trim(p_ragione), v_piva, em, now(), now()) returning id into az;
  insert into membri (user_id, azienda_id, ruolo, nome) values (auth.uid(), az, 'titolare', em);
  insert into abbonamenti (azienda_id, modulo, stato, scade)
  select az, m, 'prova', fine from unnest(array['base', 'fatture', 'contabilita', 'gare']) m;

  -- dati di partenza
  insert into impostazioni (azienda_id, id, email_titolare) values (az, 1, em);
  insert into azienda (azienda_id, id, denominazione, piva) values (az, 'azienda', trim(p_ragione), v_piva);
  insert into conti (azienda_id, id, nome, saldo_iniziale) values (az, 'cassa', 'Cassa contanti', 0), (az, 'banca', 'Banca', 0);
  insert into conti_economici (azienda_id, id, nome, tipo, gruppo, ordine)
  select az, id, nome, tipo, gruppo, ordine from modello_conti_economici;
  return az;
end $$;

-- ---------------------------------------------------------------------
-- 10. Collaboratori (ora membri dell'impresa)
-- ---------------------------------------------------------------------
create or replace function public.elenco_collaboratori()
returns table (id uuid, utente text, nome text, moduli text[], attivo boolean, creato_il timestamptz, ultimo_accesso timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform solo_titolare();
  return query select m.user_id, m.utente, m.nome, m.moduli, m.attivo, m.creato_il, u.last_sign_in_at
    from membri m left join auth.users u on u.id = m.user_id
   where m.azienda_id = public.mia_azienda() and m.ruolo = 'collaboratore' order by m.nome;
end $$;

create or replace function public.crea_collaboratore(p_utente text, p_nome text, p_password text, p_moduli text[])
returns uuid language plpgsql volatile security definer set search_path = public as $$
declare uid uuid := gen_random_uuid(); u text := lower(trim(p_utente)); em text; mods text[];
begin
  perform solo_titolare();
  if u !~ '^[a-z0-9][a-z0-9._-]{2,29}$' then
    raise exception 'Nome utente non valido: da 3 a 30 caratteri tra lettere minuscole, numeri, punto, trattino e trattino basso, senza spazi' using errcode = '22023';
  end if;
  if coalesce(trim(p_nome), '') = '' then raise exception 'Scrivi nome e cognome del collaboratore' using errcode = '22023'; end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'La password deve avere almeno 8 caratteri' using errcode = '22023'; end if;
  mods := controlla_moduli(p_moduli);
  em := u || '@utenti.invalid';
  if exists (select 1 from membri where utente = u) or exists (select 1 from auth.users where lower(email) = em) then
    raise exception 'Il nome utente "%" è già usato: scegline un altro', u using errcode = '23505';
  end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em,
      extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', jsonb_build_object('nome', trim(p_nome), 'collaboratore', true),
      now(), now(), '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
    values (uid::text, uid, jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true, 'phone_verified', false),
      'email', now(), now());
  insert into membri (user_id, azienda_id, ruolo, utente, nome, moduli)
  values (uid, public.mia_azienda(), 'collaboratore', u, trim(p_nome), mods);
  return uid;
end $$;

create or replace function public.aggiorna_collaboratore(p_id uuid, p_nome text, p_moduli text[], p_attivo boolean)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_titolare();
  if coalesce(trim(p_nome), '') = '' then raise exception 'Scrivi nome e cognome del collaboratore' using errcode = '22023'; end if;
  update membri set nome = trim(p_nome), moduli = controlla_moduli(p_moduli), attivo = coalesce(p_attivo, true), aggiornato_il = now()
   where user_id = p_id and azienda_id = public.mia_azienda() and ruolo = 'collaboratore';
  if not found then raise exception 'Collaboratore non trovato' using errcode = 'P0002'; end if;
  update auth.users set banned_until = case when coalesce(p_attivo, true) then null else timestamptz '2999-12-31' end,
    updated_at = now() where id = p_id;
  if not coalesce(p_attivo, true) then delete from auth.sessions where user_id = p_id; end if;
end $$;

create or replace function public.password_collaboratore(p_id uuid, p_password text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_titolare();
  if length(coalesce(p_password, '')) < 8 then raise exception 'La password deve avere almeno 8 caratteri' using errcode = '22023'; end if;
  if not exists (select 1 from membri where user_id = p_id and azienda_id = public.mia_azienda() and ruolo = 'collaboratore') then
    raise exception 'Collaboratore non trovato' using errcode = 'P0002';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now()
   where id = p_id;
  delete from auth.sessions where user_id = p_id;
end $$;

create or replace function public.elimina_collaboratore(p_id uuid)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_titolare();
  if not exists (select 1 from membri where user_id = p_id and azienda_id = public.mia_azienda() and ruolo = 'collaboratore') then
    raise exception 'Collaboratore non trovato' using errcode = 'P0002';
  end if;
  delete from membri where user_id = p_id;
  delete from auth.users where id = p_id and email like '%@utenti.invalid';
end $$;

drop table if exists public.collaboratori;

-- ---------------------------------------------------------------------
-- 11. Gestione del servizio (solo i gestori)
-- ---------------------------------------------------------------------
create or replace function public.solo_gestore() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_gestore() then raise exception 'Riservato a chi gestisce il servizio' using errcode = '42501'; end if;
end $$;

create or replace function public.gestione_aziende() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare oggi date := (now() at time zone 'Europe/Rome')::date;
begin
  perform solo_gestore();
  return coalesce((select jsonb_agg(x order by x->>'creata_il' desc) from (
    select jsonb_build_object(
      'id', a.id, 'ragione_sociale', a.ragione_sociale, 'piva', a.piva, 'email', a.email, 'creata_il', a.creata_il,
      'protetta', a.protetta, 'note', a.note,
      'membri', (select count(*) from membri m where m.azienda_id = a.id),
      'ultimo_accesso', (select max(u.last_sign_in_at) from membri m join auth.users u on u.id = m.user_id where m.azienda_id = a.id),
      'dipendenti', (select count(*) from operatori o where o.azienda_id = a.id and coalesce(o.attivo, true)),
      'clienti', (select count(*) from clienti c where c.azienda_id = a.id),
      'abbonamenti', (select coalesce(jsonb_agg(jsonb_build_object('modulo', b.modulo, 'stato', b.stato, 'scade', b.scade,
                        'attivo', b.stato in ('prova', 'attivo') and b.scade >= oggi) order by b.modulo), '[]')
                      from abbonamenti b where b.azienda_id = a.id)) x
    from aziende a) z), '[]');
end $$;

-- imposta un modulo: stato e scadenza
create or replace function public.gestione_abbonamento(p_azienda uuid, p_modulo text, p_stato text, p_scade date)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_gestore();
  if p_modulo not in ('base', 'fatture', 'contabilita', 'gare') then raise exception 'Modulo non previsto' using errcode = '22023'; end if;
  if p_stato not in ('prova', 'attivo', 'sospeso') then raise exception 'Stato non previsto' using errcode = '22023'; end if;
  insert into abbonamenti (azienda_id, modulo, stato, scade) values (p_azienda, p_modulo, p_stato, p_scade)
  on conflict (azienda_id, modulo) do update set stato = excluded.stato, scade = excluded.scade, aggiornato_il = now();
end $$;

-- prolunga la prova di tutti i moduli ancora in prova
create or replace function public.gestione_prolunga_prova(p_azienda uuid, p_giorni int)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_gestore();
  update abbonamenti set scade = greatest(scade, (now() at time zone 'Europe/Rome')::date) + p_giorni, aggiornato_il = now()
   where azienda_id = p_azienda and stato = 'prova';
end $$;

create or replace function public.gestione_azienda(p_azienda uuid, p_protetta boolean, p_note text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_gestore();
  update aziende set protetta = coalesce(p_protetta, protetta), note = p_note where id = p_azienda;
end $$;

create or replace function public.gestione_servizio(p_prova_giorni int, p_giorni_cancellazione int, p_pagamento text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform solo_gestore();
  update servizio set prova_giorni = greatest(1, coalesce(p_prova_giorni, prova_giorni)),
                      giorni_cancellazione = greatest(7, coalesce(p_giorni_cancellazione, giorni_cancellazione)),
                      pagamento = p_pagamento where id = 1;
end $$;

-- ---------------------------------------------------------------------
-- 12. Pulizia: imprese con tutto scaduto da più di "giorni_cancellazione"
-- ---------------------------------------------------------------------
create or replace function public.pulizia_aziende() returns int
language plpgsql volatile security definer set search_path = public as $$
declare az uuid; n int := 0; g int; oggi date := (now() at time zone 'Europe/Rome')::date;
begin
  select giorni_cancellazione into g from servizio where id = 1;
  for az in select a.id from aziende a
             where not a.protetta
               and not exists (select 1 from abbonamenti b where b.azienda_id = a.id and b.scade >= oggi - coalesce(g, 60))
               and a.creata_il < now() - make_interval(days => coalesce(g, 60)) loop
    delete from auth.users where id in (select user_id from membri where azienda_id = az and ruolo = 'collaboratore')
                             and email like '%@utenti.invalid';
    delete from aziende where id = az;   -- tutti i dati dell'impresa vanno via con lei
    n := n + 1;
  end loop;
  return n;
end $$;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'pulizia-aziende';
    perform cron.schedule('pulizia-aziende', '40 3 * * *', 'select public.pulizia_aziende()');
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 13. Protezione delle funzioni
-- ---------------------------------------------------------------------
revoke execute on function public.mia_azienda(), public.is_gestore(), public.registra_azienda(text, text, boolean),
  public.gestione_aziende(), public.gestione_abbonamento(uuid, text, text, date), public.gestione_prolunga_prova(uuid, int),
  public.gestione_azienda(uuid, boolean, text), public.gestione_servizio(int, int, text)
  from public, anon;
grant execute on function public.mia_azienda(), public.is_gestore(), public.registra_azienda(text, text, boolean),
  public.gestione_aziende(), public.gestione_abbonamento(uuid, text, text, date), public.gestione_prolunga_prova(uuid, int),
  public.gestione_azienda(uuid, boolean, text), public.gestione_servizio(int, int, text)
  to authenticated;
revoke execute on function public.cerca_bandi_per(uuid, integer), public.bandi_importa(jsonb, uuid),
  public.pulizia_aziende(), public.solo_gestore(), public.tabelle_comuni() from public, anon, authenticated;

-- Fatto. Verifica: numero di imprese e di tabelle con i dati separati per impresa.
select (select count(*) from public.aziende) as imprese,
       (select count(*) from information_schema.columns where table_schema = 'public' and column_name = 'azienda_id') as tabelle_per_impresa;
