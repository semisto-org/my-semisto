require "test_helper"

# ISC-1434 (#1360) — LE CRITÈRE, ÉCRIT ET EXÉCUTABLE.
#
# ── Le piège, en une phrase ─────────────────────────────────────────────────
#
#   Une borne RELATIVE qui peut franchir minuit, devant une surface bornée à la
#   JOURNÉE.
#
# C'est la CONJONCTION qui fait le défaut, jamais l'un des deux termes seul.
# `40.minutes.from_now` est parfaitement sain tant que la requête qu'il exerce
# ne découpe pas le temps en journées ; et une surface bornée à la journée est
# parfaitement sûre devant un instant absolu. Mis ensemble, on obtient une
# bombe qui n'explose que dans une bande horaire — et qui, la moitié du temps,
# n'explose pas du tout : elle se contente de ne plus rien exercer.
#
# ── Les deux faces, et la pire est la seconde ───────────────────────────────
#
#   · LE ROUGE DU SOIR. À 22:30, l'événement posé à `40.minutes.from_now` tombe
#     demain, la requête ne le voit pas, l'assertion échoue. Bruyant, donc
#     réparable.
#   · LE FAUX VERT. À 02:30 (ou à 23:45 côté « À faire aujourd'hui »), la ligne
#     sort de la fenêtre sans qu'aucune assertion ne s'en aperçoive : le test
#     PASSE en n'exerçant rien. Mesuré par #1349 sur `CurrentEventsQuery` —
#     0 ligne SQL à 02:30 contre 1 à 22:30 et 1 à midi, pour le même vert — et
#     par #1360 sur `MyEventsController` — `@today=0` à 23:45 contre `@today=1`
#     aux quatre autres horloges, pour le même vert. Un test qui ne teste rien
#     ne se signale pas ; c'est la moitié coûteuse du défaut.
#
# ── Les DEUX surfaces bornées à la journée de `app/` ────────────────────────
#
#   1. `app/models/current_events_query.rb` — « les fenêtres de la JOURNÉE
#      COURANTE » (traitée par #1349 / PR #1359) ;
#   2. `app/controllers/my_events_controller.rb` — un bord, dans `tray` :
#      `between?(Time.current.beginning_of_day, 7.days.from_now.end_of_day)`.
#      (traitée par #1360 — ce fichier. Les deux bords de `index` sont partis
#      avec la page, supprimée le 2026-10-28 : `/my/events` mène à `/calendar`.)
#
# ── Répondre « ce test est-il exposé ? » sans rejouer l'analyse ─────────────
#
# Trois questions, dans cet ordre ; un seul « non » suffit à classer sain.
#
#   Q1. Le banc atteint-il l'une des deux surfaces ci-dessus ? Le décor compte :
#       `routes_smoke_test` ne crée aucun `ScheduleEntryParticipant`, donc la
#       liste est coupée AVANT la borne — il n'atteint rien.
#   Q2. La borne est-elle de granularité INFÉRIEURE À LA JOURNÉE ? Une borne en
#       JOURS (`2.days.from_now`) ne peut pas franchir un bord de journée par le
#       seul effet de l'heure ; une borne en minutes ou en heures, si. Une borne
#       ANCRÉE au jour (`Time.current.end_of_day - 1.hour`,
#       `Time.current.change(hour: 12)`, `[… , Time.current.end_of_day].min`) est
#       sûre par construction, à toute heure.
#   Q3. Une ASSERTION traverse-t-elle la borne ? Un `h2` de section est rendu
#       même quand sa section est vide ; le bandeau « imminent » n'est pas borné
#       à la journée. Si rien ne distingue les deux côtés de la borne, le banc
#       ne rougira jamais — mais c'est précisément le faux vert, et il se répare
#       en RENFORÇANT l'oracle, pas en déplaçant la borne.
#
# Remède selon le type de banc :
#   · intégration → FIGER l'instant en `setup`, `travel_to Time.zone.parse(…)`,
#     donc en `Europe/Brussels` — un instant posé en UTC se déplace d'une à deux
#     heures selon la saison, c'est le même défaut sous un autre nom ;
#   · système → PAS `travel_to` : deux horloges (Ruby et Chrome), figer l'une
#     sans l'autre les fait diverger. On clampe la BORNE à la journée, ou l'on
#     déplace l'horloge du NAVIGATEUR (`Page.addScriptToEvaluateOnNewDocument`,
#     retirée en fin de test — patron de #1349).
#
# ── Pourquoi un REGISTRE et pas un lint ────────────────────────────────────
#
# Un lint « borne relative sous la journée + surface bornée à la journée » a été
# écrit et MESURÉ le 2026-09-21. Sur les cinq fichiers qu'il signalait, deux
# étaient des faux positifs — 40 % :
#   · `my_events_test.rb` : ses `1.hour.from_now` / `20.minutes.from_now`
#     n'atteignent que le bandeau imminent, qui n'est pas borné à la journée ;
#   · `test/system/my_bar_trays_test.rb` : son `1.minute.ago` est le `created_at`
#     d'un `Event` d'activité, sans aucun rapport avec un calendrier.
# Aucune regex ne peut répondre à Q3 — savoir quelle ASSERTION une borne nourrit
# demande de lire le test. Un lint qu'on apprend à ignorer est pire que pas de
# lint : il n'a donc pas été livré.
#
# Ce qui est livré à la place est exact par construction : la liste des fichiers
# qui touchent une surface bornée à la journée est petite et mécaniquement
# dérivable. Ce test la recalcule et exige que CHACUN porte un verdict écrit.
# Il ne signale jamais un fichier « au cas où » — il signale un fichier NEUF,
# dont le verdict reste à écrire, ce qui est toujours vrai et toujours utile.
class BornesDeJourneeLintTest < ActiveSupport::TestCase
  # Ce qui, dans un fichier de test, trahit qu'il touche l'une des deux surfaces.
  SURFACES = /my_events_path|my_events_tray_path|MyEventsController|CurrentEventsQuery|current_event/

  # Le verdict de chaque banc, un par un. Un fichier qui touche une surface
  # bornée à la journée sans figurer ici fait rougir ce test — écrivez son
  # verdict, ce sont trois lignes.
  VERDICTS = {
    "test/helpers/my_bar_helper_test.rb" =>
      "SAIN par construction (2026-10-28) : il n'appelle jamais `CurrentEventsQuery` — il pose lui-même " \
      "des `Fenetre` à instants absolus (2026-10-28 09:00 / 14:00) dans `current_event_windows`, et " \
      "`my_bar_reunion_a_venir` reçoit son `maintenant` en argument : aucune horloge de machine n'est lue.",
    # ── La surface `CurrentEventsQuery` — relue par #1349 / PR #1359 ──────────
    "test/integration/current_event_button_test.rb" =>
      "EXPOSÉ, corrigé par #1349 : instant figé en setup (INSTANT = 2026-03-11 12:00, Europe/Brussels) " \
      "plus un garde qui nomme la borne qui déborderait. Rouge vu à 22:30, faux vert mesuré à 02:30 " \
      "(0 ligne SQL contre 1).",
    "test/models/current_events_query_test.rb" =>
      "SAIN par construction (#1349) : chacun de ses instants est absolu et passé au constructeur par " \
      "`now:` — la requête ne lit jamais l'horloge de la machine.",
    "test/system/current_event_button_test.rb" =>
      "EXPOSÉ sur un test, corrigé par #1349 : pas de `travel_to` (deux horloges), c'est l'horloge du " \
      "NAVIGATEUR qui recule via `Page.addScriptToEvaluateOnNewDocument`, et le décor par défaut " \
      "(`10.minutes.ago → 50.minutes.from_now`) chevauche toujours la journée courante.",

    # ── La surface `MyEventsController` — relue par #1360 ─────────────────────
    "test/integration/my_events_test.rb" =>
      "SAIN (relu #1349, confirmé #1360) : son événement du jour est ANCRÉ au jour " \
      "(`Time.current.end_of_day - 1.hour`), donc dans la journée courante à toute heure. Ses deux " \
      "bornes en minutes/heures ne nourrissent que le bandeau imminent (`(0..3600)`), qui n'est pas " \
      "borné à la journée — Q3 répond non.",
    "test/integration/calendar_recurrence_hub_test.rb" =>
      "SAIN (2026-11-02) : l'instant est figé en setup (`travel_to` 2026-10-26 12:30, Europe/Brussels), " \
      "et le banc qui lit le panneau et `CurrentEventsQuery` le refige à 2026-11-02 11:50 : la série " \
      "commence à 12:00 ce jour-là, aucune borne relative ne lit l'horloge de la machine.",
    "test/integration/calendar_1331_test.rb" =>
      "SAIN : il ne nomme la surface que dans un commentaire (le patron de mesure SQL de " \
      "`current_event_button_test`). Ses pages passent bien par `CurrentEventsQuery` (ApplicationController), " \
      "mais toutes ses bornes sont ANCRÉES au jour (`Date.current.noon`, `beginning_of_month + N`, " \
      "`change(hour: …)`) — aucune borne en minutes ou en heures — et aucune assertion ne lit le bouton " \
      "« événement en cours » : Q2 et Q3 répondent non.",
    "test/integration/my_bar_trays_test.rb" =>
      "SAIN : sa seule visite d'une surface bornée à la journée est `my_events_tray_path`, avec des " \
      "bornes en JOURS (2 et 40) devant une fenêtre de 7 jours — 2 jours de marge sous le bord bas, " \
      "33 au-dessus du bord haut. Sonde du 2026-09-21, cinq horloges : `datees=2 retenues=1 " \
      "ECARTEES=1 (Chantier d'automne)` à l'identique — et la fenêtre exerce vraiment (1 gardé, 1 rejeté).",
    "test/integration/routes_smoke_test.rb" =>
      "SAIN, coupé AVANT la borne : il ne crée aucun `ScheduleEntryParticipant`, donc `ids` est vide et " \
      "`index` n'atteint jamais la borne de journée (sonde : `participants=0 datees=0` aux cinq " \
      "horloges). Son oracle est de toute façon le statut HTTP et l'absence de « translation missing », " \
      "pas le contenu de la liste — Q1 et Q3 répondent non toutes les deux.",
    "test/integration/schedule_cancellation_web_test.rb" =>
      "EXPOSÉ, corrigé ici (#1360) : « Point imminent » à `20.minutes.from_now` quittait « À faire " \
      "aujourd'hui » passé 23h40 sans faire rougir quoi que ce soit (sonde : `@today=0` à 23:45 contre " \
      "`@today=1` aux quatre autres horloges). Instant figé en setup + garde de l'instant + l'oracle lit " \
      "désormais le vide des deux sections.",
    "test/system/my_bar_trays_test.rb" =>
      "SAIN : son décor est `2.days.from_now.change(hour: 10)` devant la fenêtre de 7 jours de `tray` — " \
      "borne en JOURS, insensible à l'heure. Le `1.minute.ago` du fichier est le `created_at` d'un " \
      "`Event` d'activité, hors de toute borne de journée."
  }.freeze

  test "tout banc qui touche une surface bornée à la journée porte un verdict écrit" do
    touchent = Dir.glob(Rails.root.join("test/**/*_test.rb")).filter_map do |chemin|
      relatif = Pathname.new(chemin).relative_path_from(Rails.root).to_s
      next if relatif == "test/integration/bornes_de_journee_lint_test.rb"

      relatif if File.read(chemin, encoding: "UTF-8").match?(SURFACES)
    end.sort

    sans_verdict = touchent - VERDICTS.keys
    assert_empty sans_verdict,
      "ces bancs exercent une surface bornée à la journée (`CurrentEventsQuery` ou " \
      "`MyEventsController`) sans verdict écrit. Répondez aux trois questions en tête de ce fichier, " \
      "puis ajoutez-les à VERDICTS avec leur raison — « sain » n'est une réponse que s'il NOMME la " \
      "propriété du décor qui met le banc hors d'atteinte de la borne : #{sans_verdict.join(", ")}"
  end

  test "le registre ne garde pas le verdict d'un banc qui n'existe plus" do
    disparus = VERDICTS.keys.reject { |relatif| File.exist?(Rails.root.join(relatif)) }
    assert_empty disparus,
      "ces verdicts nomment des fichiers absents — le registre ment sur l'état du dépôt : #{disparus.join(", ")}"
  end

  # Le registre ne sert à rien s'il tolère « sain, parce que oui ». Chaque verdict
  # doit dire lequel des deux termes du piège manque, et pourquoi.
  test "chaque verdict tranche, et un verdict « sain » nomme sa raison" do
    VERDICTS.each do |relatif, verdict|
      assert_match(/\A(SAIN|EXPOSÉ)/, verdict,
        "le verdict de #{relatif} ne commence pas par SAIN ou EXPOSÉ")
      assert_operator verdict.length, :>=, 80,
        "le verdict de #{relatif} est trop court pour nommer une raison — il tient lieu de constat, pas d'explication"
    end
  end
end
