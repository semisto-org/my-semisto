require "test_helper"

# #1331 (ISC-1406→1412) — LA GRILLE DU CALENDRIER SE LIT D'UN COUP D'ŒIL.
#
# Capture de Michael, 2026-09-19, septembre 2026 : sept titres sur quatorze
# illisibles sans survol, un mois uniformément prune, aucun moyen de savoir de
# quel projet vient un événement, un bandeau coupé net au bord du samedi, et
# deux flèches de navigation séparées par le titre du mois.
#
# Ce banc est l'INTÉGRATION : il prouve ce qui se lit dans le HTML servi —
# attributs, infobulles, chevrons, ordre du DOM, et le nombre de requêtes que
# coûte un mois chargé. Ce qui ne se prouve qu'une fois PEINT (deux lignes de
# titre, contraste de l'encre) vit dans `test/system/calendar_1331_test.rb`.
class Calendar1331Test < ActionDispatch::IntegrationTest
  setup do
    @hub       = hubs(:wallonie)
    @stagiaire = users(:two) # membre du hub, membre d'UN projet
    @patron    = users(:one) # admin du hub

    @sien      = projet_avec_agenda("Stage maraichage")
    en_tant_que_patron { @sien.project_memberships.create!(user: @stagiaire) }
    @collectif = projet_avec_agenda("Cursus 2026-2027")

    sign_in_as @stagiaire
    post switch_hub_path(@hub)
  end

  # ── Fabriques ───────────────────────────────────────────────────────────────
  #
  # Le décor est posé PAR @patron : depuis #1170 la garde d'écriture refuse
  # toute écriture dans un projet dont `Current.user` n'est pas membre.
  def en_tant_que_patron
    precedent = Current.user
    Current.user = @patron
    Current.projets_ecrivables = nil
    yield
  ensure
    Current.user = precedent
    Current.projets_ecrivables = nil
  end

  def projet_avec_agenda(nom)
    en_tant_que_patron do
      projet = Project.create!(hub: @hub, name: nom, kind: "circle",
                               access: "invite_only", creator: @patron)
      projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
      projet
    end
  end

  def evenement(projet, titre:, starts_at: Date.current.noon, ends_at: nil,
                all_day: false, participants: [])
    en_tant_que_patron do
      rec = Recording.compose!(
        bucket: projet, creator: @patron,
        parent: projet.tools.find_by(kind: "schedule").root_recording,
        recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
        title: titre
      )
      participants.each { |u| rec.recordable.participants << u }
      rec
    end
  end

  def agenda_de(projet) = projet.tools.find_by(kind: "schedule").root_recording

  def puce_de(titre)
    css_select("[data-testid=cal-event]").find { |n| n["title"].to_s.include?(titre) }
  end

  # Les requêtes réellement jouées, hors bruit (schéma, transactions) — le
  # patron de `current_event_button_test`, faute d'`assert_queries_count` maison
  # à l'`ActiveSupport::TestCase` de l'application.
  def mesurer
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA" ||
              charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
      requetes << charge[:sql].to_s
    end
    yield
    [ requetes.size, requetes ]
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  # ── ISC-1406 — le titre se replie sur deux lignes ───────────────────────────
  #
  # La MESURE (« deux lignes peintes, pas trois ») est au banc système : elle
  # demande un navigateur. Ici on garde la seule chose qu'un HTML servi puisse
  # dire, et c'est celle qui régresserait en silence — `truncate` revenu sur le
  # titre couperait à une ligne sans qu'aucune assertion de contenu bronche.

  test "ISC-1406 le titre de la puce n'est plus coupé à une ligne" do
    evenement(@collectif, titre: "Presentation pre-projet aux communes partenaires")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    titre = css_select("[data-testid=cal-event-title]").first
    assert titre, "la puce doit porter son titre"
    assert_includes titre["class"], "line-clamp-2",
      "le titre se replie sur deux lignes — Basecamp ne coupe pas au premier mot"
    assert_not_includes titre["class"].split, "truncate",
      "`truncate` et `line-clamp-2` ne cohabitent pas : le premier gagne, et on serait revenu à une ligne"
  end

  # ── ISC-1407 — le marquage « me concerne » s'allège ─────────────────────────

  test "ISC-1407 la pastille quitte la case, le drapeau reste en data-mine" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    # À l'heure du banc : posé à midi sans plus, l'événement devenait « en cours »
    # (`is-live`) quand la suite tournait entre midi et 13 h. On le pose demain,
    # ou hier le dernier jour du mois, pour rester dans la grille affichée.
    jour = Date.current == Date.current.end_of_month ? Date.current - 1 : Date.current + 1
    evenement(@collectif, titre: "Comite de pilotage", starts_at: jour.noon)

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event]", 2
    assert_select "[data-testid=cal-event] [data-testid=cal-event-mine]", 0,
      "trois canaux (anneau + fond + pastille) pour une information, c'était deux de trop"
    assert_select "[data-testid=cal-event][data-mine=true]", 1
    assert_select "[data-testid=cal-event][data-mine=false]", 1
  end

  test "ISC-1407 la puce mienne dit « Vous y participez » à qui survole comme à qui écoute" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    # À l'heure du banc : posé à midi sans plus, l'événement devenait « en cours »
    # (`is-live`) quand la suite tournait entre midi et 13 h. On le pose demain,
    # ou hier le dernier jour du mois, pour rester dans la grille affichée.
    jour = Date.current == Date.current.end_of_month ? Date.current - 1 : Date.current + 1
    evenement(@collectif, titre: "Comite de pilotage", starts_at: jour.noon)

    get calendar_path(view: "calendar", ancienne: 1)
    mienne = puce_de("Weekly Academy")
    autre  = puce_de("Comite de pilotage")

    assert_includes mienne["title"],      I18n.t("ui.cal_event_mine")
    assert_includes mienne["aria-label"], I18n.t("ui.cal_event_mine"),
      "ce que portait la pastille ne peut pas partir avec elle"
    assert_not_includes autre["title"], I18n.t("ui.cal_event_mine")
  end

  test "ISC-1407 le BANDEAU garde sa pastille — c'est le seul marqueur qu'il puisse porter" do
    debut = Date.current.beginning_of_month + 8
    evenement(@collectif, titre: "Stage immersion", starts_at: debut.to_time,
              ends_at: (debut + 2).to_time, all_day: true, participants: [ @stagiaire ])

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_select "[data-testid=cal-event-span] [data-testid=cal-event-mine]", 1,
      "sur un bandeau l'encre est blanche sur fond coloré : la pastille est tout ce qui reste"
  end

  # ── ISC-1408 — l'encre « autrui » est atténuée, pas éteinte ─────────────────
  #
  # Le CONTRASTE se mesure peint, au banc système. Ce qui se prouve ici est que
  # l'encre a bien changé de cran : `text-loam-400` sur `bg-loam-50` était
  # exactement l'habit d'un élément DÉSACTIVÉ (et celui d'un événement annulé).

  test "ISC-1408 l'événement d'autrui ne porte plus l'encre d'un élément désactivé" do
    # À l'heure du banc : posé à midi sans plus, l'événement devenait « en cours »
    # (`is-live`) quand la suite tournait entre midi et 13 h. On le pose demain,
    # ou hier le dernier jour du mois, pour rester dans la grille affichée.
    jour = Date.current == Date.current.end_of_month ? Date.current - 1 : Date.current + 1
    evenement(@collectif, titre: "Comite de pilotage", starts_at: jour.noon)

    get calendar_path(view: "calendar", ancienne: 1)
    classes = puce_de("Comite de pilotage")["class"].split
    # « Carnet de saison » (2026-11-27) : l'habit vit dans `.tn-cal-puce.is-other`
    # (encre loam-600, sans cadre) ; le contraste peint se mesure au banc système.
    assert_includes classes, "is-other"
    assert_not_includes classes, "is-cancelled",
      "l'habit gris d'un événement annulé ne s'applique pas à ce qui a bien lieu"
  end

  test "ISC-1408 un événement annulé garde son registre gris et barré" do
    rec = evenement(@collectif, titre: "Semisto Day")
    en_tant_que_patron { rec.recordable.cancel!(@patron) }

    get calendar_path(view: "calendar", ancienne: 1)
    assert_select "[data-testid=cal-event-title].line-through", minimum: 1
    assert_select "[data-testid=cal-event-cancelled]", minimum: 1
    assert_includes puce_de("Semisto Day")["class"].split, "is-cancelled",
      "l'annulation garde son registre — ISC-1408 ne touche qu'à « autrui »"
  end

  # ── ISC-1409 — l'infobulle dit le projet, l'heure et le titre ───────────────

  test "ISC-1409 sur le hub, l'infobulle dit « Projet · HH:MM · Titre »" do
    evenement(@collectif, titre: "Weekly Academy",
              starts_at: Date.current.beginning_of_month.in_time_zone.change(hour: 9, min: 30))

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_equal "Cursus 2026-2027 · 09:30 · Weekly Academy", puce_de("Weekly Academy")["title"]
  end

  test "ISC-1409 sans heure, l'infobulle se referme sur « Projet · Titre »" do
    jour = Date.current.beginning_of_month + 3
    evenement(@collectif, titre: "Journee portes ouvertes",
              starts_at: jour.to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_equal "Cursus 2026-2027 · Journee portes ouvertes",
                 puce_de("Journee portes ouvertes")["title"]
  end

  # ── ISC-1410 — un bandeau qui continue le DIT ───────────────────────────────

  test "ISC-1410 le bandeau coupé porte « › », celui qui reprend porte « ‹ »" do
    # Samedi → mardi : deux segments, dans deux semaines.
    samedi = Date.current.beginning_of_month.beginning_of_week(:monday) + 5
    evenement(@collectif, titre: "Hortifolies 2026", starts_at: samedi.to_time,
              ends_at: (samedi + 3).to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    bandes = css_select("[data-testid=cal-event-span]")
    assert_equal 2, bandes.size, "une grille revient à la ligne : le bandeau se coupe à la semaine"

    coupe  = bandes.find { |b| b.css("[data-testid=cal-band-continue]").any? }
    reprise = bandes.find { |b| b.css("[data-testid=cal-band-reprend]").any? }
    assert coupe,   "le segment qui continue la semaine suivante doit porter « › »"
    assert reprise, "le segment qui reprend doit porter « ‹ »"
    assert_not_equal coupe.to_s, reprise.to_s, "ce sont deux segments distincts"

    assert_equal "›", coupe.css("[data-testid=cal-band-continue]").first.text.strip
    assert_equal "‹", reprise.css("[data-testid=cal-band-reprend]").first.text.strip
    assert_equal "true", coupe.css("[data-testid=cal-band-continue]").first["aria-hidden"]
    assert_equal "true", reprise.css("[data-testid=cal-band-reprend]").first["aria-hidden"]

    # Le titre reste DANS le lien, aux deux bouts : une barre anonyme en tête de
    # semaine ne dit pas de quoi il s'agit.
    assert bandes.all? { |b| b.text.include?("Hortifolies 2026") }
  end

  test "ISC-1410 un bandeau contenu dans sa semaine ne porte aucun chevron" do
    mardi = Date.current.beginning_of_month.beginning_of_week(:monday) + 8
    evenement(@collectif, titre: "Chantier de la semaine", starts_at: mardi.to_time,
              ends_at: (mardi + 2).to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_select "[data-testid=cal-event-span]", 1
    assert_select "[data-testid=cal-band-continue]", 0
    assert_select "[data-testid=cal-band-reprend]", 0
  end

  # ── ISC-1411 — les deux flèches côte à côte, à gauche du titre ──────────────

  test "ISC-1411 les flèches sont groupées à gauche, le titre du mois après elles" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success

    corps    = response.body
    prev_pos = corps.index('data-testid="cal-prev"')
    next_pos = corps.index('data-testid="cal-next"')
    titre    = corps.index('data-testid="cal-month-picker"')
    aujourd  = corps.index('data-shortcut="today"')

    assert prev_pos && next_pos && titre && aujourd
    assert prev_pos < next_pos, "« mois précédent » d'abord"
    assert next_pos < titre,
      "les deux flèches se suivent : le curseur ne traverse plus la barre pour avancer puis reculer"
    assert titre < aujourd, "« Aujourd'hui » reste à droite"
  end

  test "ISC-1411 les flèches gardent leurs libellés, leurs raccourcis et leurs cibles" do
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_select "[data-testid=cal-prev][aria-label=?][data-shortcut=prev]", I18n.t("ui.cal_prev")
    assert_select "[data-testid=cal-next][aria-label=?][data-shortcut=next]", I18n.t("ui.cal_next")
    assert_select "[data-testid=cal-prev][href*=?]", "month=2026-08"
    assert_select "[data-testid=cal-next][href*=?]", "month=2026-10"
    # Le sélecteur de mois (#887 B) s'ouvre toujours au clic sur le titre.
    assert_select "[data-testid=cal-month-picker-toggle]", 1
    assert_select "[data-testid=calendar-title]", text: "Septembre 2026"
  end

  # ── ISC-1412 — les visages des participants, sur le hub aussi ───────────────

  # #1379 (ISC-1463) — le plafond du HUB passe de trois à CINQ visages : la puce
  # du hub a désormais sa propre ligne de visages (sous « heure + projet »), et
  # Michael veut « les avatars de tous les participants ». Le calendrier de
  # PROJET garde ses trois (test suivant) — un paramètre explicite (`hub: true`)
  # sépare les deux rendus.
  test "ISC-1412/1463 la puce du hub montre les visages, trois au plus et un « +N »" do
    sept = 7.times.map do |i|
      en_tant_que_patron do
        u = User.create!(email_address: "part#{i}-1331@example.com", password: "password",
                         full_name: "Participante #{i}")
        Membership.create!(user: u, hub: @hub, role: "member")
        u
      end
    end
    evenement(@collectif, titre: "Comite elargi", participants: sept)

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event] [data-testid=cal-event-participants]", 1
    grappe = css_select("[data-testid=cal-event] [data-testid=cal-event-participants]").first
    assert_equal 3, grappe.css("> span").count { |n| n["title"].present? },
      "trois visages au plus sur le hub (« Carnet de saison », 2026-11-27)"
    assert_includes grappe.text, "+4", "et le compte de ceux qui ne tiennent pas"
  end

  test "ISC-1412 un événement sans participant ne rend aucune grappe" do
    # À l'heure du banc : posé à midi sans plus, l'événement devenait « en cours »
    # (`is-live`) quand la suite tournait entre midi et 13 h. On le pose demain,
    # ou hier le dernier jour du mois, pour rester dans la grille affichée.
    jour = Date.current == Date.current.end_of_month ? Date.current - 1 : Date.current + 1
    evenement(@collectif, titre: "Comite de pilotage", starts_at: jour.noon)

    get calendar_path(view: "calendar", ancienne: 1)
    assert_select "[data-testid=cal-event]", 1
    assert_select "[data-testid=cal-event-participants]", 0
  end

  # LE CAS D'ÉCOLE DU N+1 : des visages sur une grille qui agrège tout le hub.
  # On ne mesure pas un plafond (qui dériverait au premier `preload` voisin) mais
  # la STABILITÉ : passer de 2 à 20 événements ne doit RIEN coûter de plus.
  #
  # Chaque événement a ses PROPRES participants, et c'est le point. Vingt
  # événements qui partagent trois personnes ne prouvent rien de l'avatar : le
  # préchargeur rend les mêmes trois objets `User` à tous les propriétaires, et
  # `avatar.attached?` se mémorise sur l'instance — la mesure resterait plate
  # même sans `avatar_attachment`. Avec des visages TOUS DIFFÉRENTS, le passage
  # de 6 à 60 personnes fait apparaître les deux N+1 possibles : la liste des
  # participants, et la pièce jointe de chaque visage.
  #
  # LE TEMPS EST FIGÉ, ET IL DOIT LE RESTER (#1415). La page ne rend pas que la
  # grille : la colonne « À venir » (`CalendarController#build_upcoming`) part
  # d'AUJOURD'HUI, en deux requêtes — `proches` (cette semaine et la suivante)
  # et `plus_tard` (au-delà). Or le `preload` d'ActiveRecord SAUTE ses
  # requêtes de préchargement quand la relation de tête revient vide. Sur le
  # mois en cours, la mesure dépendait donc du jour : le 2 octobre, les deux
  # événements du 1er et du 2 laissaient `plus_tard` vide, les vingt (jusqu'au
  # 20) le remplissaient — six préchargements de plus, constants, sans le
  # moindre N+1 — un faux rouge, vert ou rouge selon la place du jour dans le
  # mois. Retirer `travel_to` le rouvre.
  #
  # La date est choisie pour que les DEUX mesures remplissent les MÊMES
  # sections. Le mardi 20 octobre 2026, « À venir » court jusqu'au dimanche
  # 1er novembre (fin de la semaine prochaine), et c'est novembre qu'on mesure :
  # son 1er tombe dans `proches`, son 2 dans `plus_tard` — les deux requêtes
  # rendent des lignes dès DEUX événements, et préchargent donc dans les deux
  # mesures. Le 20 octobre est hors de la grille de novembre (qui commence le
  # lundi 26) : la case « aujourd'hui » n'y change rien non plus.
  test "ISC-1412 un mois à 20 événements ne coûte pas une requête de plus qu'un mois à 2" do
    travel_to Time.zone.local(2026, 10, 20, 9, 0)
    vivier = 60.times.map do |i|
      en_tant_que_patron do
        u = User.create!(email_address: "n1-#{i}-1331@example.com", password: "password",
                         full_name: "Membre #{i}")
        Membership.create!(user: u, hub: @hub, role: "member")
        u
      end
    end
    debut = Date.new(2026, 11, 1) # un dimanche : la frontière `proches` / `plus_tard`
    poser = ->(i) do
      evenement(@collectif, titre: "Reunion #{i}",
                starts_at: (debut + i).in_time_zone.change(hour: 10),
                participants: vivier[(i * 3), 3])
    end

    2.times { |i| poser.call(i) }
    # Une passe à blanc : le premier rendu charge des choses (traductions,
    # préférences) qu'on ne veut pas compter comme un coût de mois chargé.
    get calendar_path(view: "calendar", month: debut.strftime("%Y-%m"), ancienne: 1)
    petit, = mesurer { get calendar_path(view: "calendar", month: debut.strftime("%Y-%m"), ancienne: 1) }
    assert_response :success
    assert_select "[data-testid=cal-event-participants]", 2
    assert_select "[data-testid=upcoming-group-next_week] [data-testid=upcoming-event]", 1
    assert_select "[data-testid=upcoming-group-later] [data-testid=upcoming-event]", 1,
      "dès deux événements, `plus_tard` rend une ligne — sinon son préchargement sauterait et fausserait la mesure"

    (2...20).each { |i| poser.call(i) }
    get calendar_path(view: "calendar", month: debut.strftime("%Y-%m"), ancienne: 1)
    grand, sql = mesurer { get calendar_path(view: "calendar", month: debut.strftime("%Y-%m"), ancienne: 1) }
    assert_response :success
    assert_select "[data-testid=cal-event-participants]", 20,
      "les vingt puces montrent bien leurs visages — sans quoi la mesure serait vide de sens"
    assert_select "[data-testid=upcoming-group-next_week] [data-testid=upcoming-event]", 1
    assert_select "[data-testid=upcoming-group-later] [data-testid=upcoming-event]", 4

    assert_equal petit, grand,
      "dix fois plus d'événements, le même nombre de requêtes — sinon c'est un N+1 :\n#{sql.join("\n")}"
  end

  # L'isolation inter-hubs vaut aussi pour les visages : un participant est un
  # membre du projet, donc du hub, par construction — ce banc l'ancre.
  test "ISC-1412 aucun visage d'un autre hub n'entre dans la grille" do
    etranger = en_tant_que_patron do
      u = User.create!(email_address: "catalan-1331@example.com", password: "password",
                       full_name: "Jordi Catala")
      Membership.create!(user: u, hub: hubs(:catalunya), role: "member")
      u
    end
    evenement(@collectif, titre: "Comite de pilotage", participants: [ @stagiaire ])

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Jordi Catala/, response.body)
    assert_select "[data-testid=cal-event-participants] span[title=?]", @stagiaire.display_name
    assert_not_nil etranger
  end
end
