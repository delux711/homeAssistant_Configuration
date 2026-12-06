# Kontext Home Assistant konfigurácie

Tento súbor je stručná mapa konfigurácie pre budúce úpravy. YAML súbory a
nastavenia spravované cez Home Assistant UI sú vždy zdroj pravdy; tento prehľad
udržiavať len natoľko, aby odrážal štruktúru a dôležité závislosti.

## Základ

- Konfiguračný adresár: koreň tohto workspace (`/HA`).
- Verzia Home Assistant uvedená v `.HA_VERSION`: `2025.8.3`.
- Hlavný vstupný súbor: `configuration.yaml`.
- Konfigurácia je kombináciou YAML a nastavení spravovaných cez UI (`.storage`).

## Načítanie YAML

`configuration.yaml` načítava:

- predvolené integrácie (`default_config`)
- témy z `themes/` (adresár v tomto workspace momentálne nie je viditeľný)
- automatizácie zo všetkých YAML súborov v `automations/` cez
  `!include_dir_merge_list`
- šablóny zo všetkých YAML súborov v `templates/` cez
  `!include_dir_merge_list`
- `input_boolean.yaml` ako `input_boolean`
- `sensors.yaml` ako `sensor`

`scripts.yaml` a `scenes.yaml` sú momentálne zakomentované.

## Obsah a hlavné väzby

### Automatizácie (`automations/`)

- `circulation.yaml`: ranné zapnutie o 06:30, v utorok a stredu aj krátke
  zapnutie o 04:45, spustenie pri zapnutí ktoréhokoľvek evidovaného svetla,
  večerné vypnutie podľa stavu svetiel a manuálny časovaný cyklus.
- `heating.yaml`: kúrenie a hysterézia; pracuje najmä s Tasmota spínačmi,
  teplotnými senzormi a `input_number` pre požadovanú teplotu.
- `kontrolkaPohyb.yaml`: krátke rozsvietenie virtuálneho svetla pri pohybe
  hore a kopírovanie stavu pohybu do Tasmota LED.
- `motion.yaml`: spracovanie MQTT správ pre `Switch7` na téme
  `stat/t_roz_hore/RESULT` a `tele/t_roz_hore/SENSOR`; aktualizuje
  `input_boolean.pohyb_hore_state`.
- `notifications.yaml`: upozornenie pri poklese vonkajšej teploty, odchod
  osoby zo zóny a testovacia push správa.
- `teplotaVonku.yaml`: ranné upozornenie, keď vonkajšia teplota prevýši
  vnútornú teplotu.
- `system.yaml` a `timers.yaml`: momentálne bez aktívnych YAML automatizácií.
- `switches.yaml`: obsahuje iba zakomentované staršie automatizácie.

### Pomocné entity a senzory

- `input_boolean.yaml`: stavy pohybu, upozornení na chlad a starý helper
  `input_boolean.cirkulacka_povolena`; nové riadenie cirkulačky ho nepoužíva.
- `sensors.yaml`: priemer vonkajšej teploty za 30 minút zo
  `sensor.vonku_teplota`.
- `templates/pohyb_hore.yaml`: každých 10 minút aktualizovaný
  `sensor.vonku_teplota` z atribútu `weather.ikromp1`.
- `templates/virtualLights.yaml`: binárny indikátor svetiel/alarmu z viacerých
  svetiel a `input_boolean.pohyb_hore_state`; obsahuje aj agregovaný stav
  evidovaných svetiel `binary_sensor.svetla_doma_zapnute`.

### Integrácie a ostatné

- V `custom_components/` sú `hacs`, `homeconnect_ws`, `localtuya` a
  `wundergroundpws`.
- `automations_Stare/` a `backup/` obsahujú staršie kópie; pri bežnej úprave
  nemením tieto súbory, pokiaľ to nie je výslovne potrebné.
- Entity a zariadenia môžu byť spravované cez UI; ich registre sú v `.storage`.

## Postup pri budúcich zmenách

1. Najprv určiť dotknuté súbory podľa tejto mapy a prečítať ich aktuálny obsah.
2. Skontrolovať súvisiace entity, automatizácie a UI konfiguráciu, ak zmena
   závisí od `.storage` alebo integrácie.
3. Urobiť čo najmenšiu zmenu a overiť YAML/konfiguráciu dostupným spôsobom.
   Nevykonávať reštart Home Assistant bez výslovnej požiadavky.
4. Tento prehľad upraviť len vtedy, ak sa zmení štruktúra alebo dôležitá väzba.

`secrets.yaml`, `.storage`, logy, databázu a zálohy netreba čítať ako súčasť
bežnej orientácie; pristupovať k nim iba vtedy, keď to konkrétny problém
vyžaduje.
