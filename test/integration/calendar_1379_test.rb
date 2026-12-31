require "test_helper"

# #1379 (ISC-1461→1470) — LE CALENDRIER DU HUB : COULEUR PAR PÔLE, BULLE,
# « À VENIR », AGENDA SANS VIDE, TÉLÉPHONE.
#
# Maquette de Michael du 2026-09-22, construite sur les vrais événements de
# septembre et octobre 2026. Ce banc est l'INTÉGRATION : il prouve ce que dit
# le HTML servi (couleurs posées, filtres, ordre des visages, contenu des
# bulles, groupes « À venir », repli de l'agenda) et ce que coûte un mois
# chargé en requêtes. Ce qui ne se prouve qu'une fois PEINT (bulle dans le
# viewport, largeur des colonnes, `border-radius` calculé, 390 px) vit dans
# `test/system/calendar_1379_test.rb`.
#
# Le temps est FIGÉ au mardi 22 septembre 2026, 10 h — le jour de la maquette.
# « Cette semaine » va donc jusqu'au dimanche 27, « Semaine prochaine » du 28
# septembre au 4 octobre, et octobre DOIT apparaître dans « À venir ».
class Calendar1379Test < ActionDispatch::IntegrationTest
  AUJOURDHUI = Time.zone.local(2026, 9, 22, 10, 0)

  # #1382 — la palette des pôles, celle de « Mes tâches » et du fil.
  ACADEMY    = DashboardHelper::POLE_HEX["academy"]    # grenade
  DESIGN_LAB = DashboardHelper::POLE_HEX["design_lab"] # artichaut
  PRUNE      = "#5b5781"                               # sans pôle

  setup do
    travel_to AUJOURDHUI
    @hub       = hubs(:wallonie)
    @lecteur   = users(:two) # membre du hub, pas admin
    @patron    = users(:one) # admin du hub
    @patron.update!(first_name: "Paul") if @patron.first_name.blank?
    @lecteur.update!(first_name: "Lou")

    # #1382 — LES VRAIS PÔLES DU HUB (`Pole`), et des types VOLONTAIREMENT
    # croisés : si la couleur, la pastille ou la bulle lisaient encore
    # `Project#kind`, chacun de ces trois projets sortirait sous le mauvais
    # pôle. Le projet du pôle Academy est « Standard », celui du Design Lab est
    # « Formation », le projet sans pôle est « Design ».
    @hub.ensure_default_poles!
    @pole_academy = @hub.poles.find_by!(canonical_key: "academy")
    @pole_design  = @hub.poles.find_by!(canonical_key: "design_lab")

    @formation   = projet("Cursus 2026-2027", kind: "circle", pole: @pole_academy, color: "#123456")
    @design      = projet("Design Labs", kind: "academy", pole: @pole_design, color: "#abcdef")
    @transversal = projet("Semisto HQ", kind: "design")

    sign_in_as @lecteur
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  # ── Fabriques ───────────────────────────────────────────────────────────────
  #
  # Le décor est posé PAR @patron : depuis #1170 la garde d'écriture refuse
  # toute écriture dans un projet dont `Current.user` n'est pas membre.
  def en_tant_que_patron
    previous = Current.user
    Current.user = @patron
    Current.projets_ecrivables = nil
    yield
  ensure
    Current.user = previous
    Current.projets_ecrivables = nil
  end

  def projet(name, kind:, color: nil, pole: nil)
    en_tant_que_patron do
      attrs = { hub: @hub, name: name, kind: kind, access: "all_access", creator: @patron, pole: pole }
      attrs[:color] = color if color
      p = Project.create!(**attrs)
      p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
      p
    end
  end

  def evenement(project, titre:, starts_at:, ends_at: nil, all_day: false,
                participants: [], organisateurs: [])
    en_tant_que_patron do
      rec = Recording.compose!(
        bucket: project, creator: @patron,
        parent: project.tools.find_by(kind: "schedule").root_recording,
        recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
        title: titre
      )
      participants.each  { |u| rec.recordable.participants << u }
      organisateurs.each { |u| rec.recordable.organizers << u }
      rec
    end
  end

  def a(day, hour = 9, min = 0) = Time.zone.local(2026, 9, day, hour, min)

  def membre(first_name, name = "Test")
    en_tant_que_patron do
      u = User.create!(email_address: "#{first_name.downcase}-#{SecureRandom.hex(3)}@example.com",
                       password: "password", first_name: first_name, full_name: "#{first_name} #{name}")
      Membership.create!(user: u, hub: @hub, role: "member")
      u
    end
  end

  def puce_de(title)
    css_select("[data-testid=calendar-grid] [data-testid=cal-event]").find { |n| n["title"].to_s.include?(title) }
  end

  def bulle_de(rec)
    css_select("template[data-bubble-id='#{rec.id}']").first
  end

  def mesurer
    queries = []
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA" ||
              charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
      queries << charge[:sql].to_s
    end
    yield
    [ queries.size, queries ]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  # ── ISC-1476 (#1382, remplace ISC-1461) — la couleur est celle du `Pole` ────

  test "ISC-1476 puce, bandeau, agenda, mini-mois, « À venir », bulle et liste des projets portent la couleur du Pole, jamais du type ni de project.color" do
    weekly = evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    evenement(@design, titre: "Chantier Beauvechain", starts_at: a(14).beginning_of_day,
              ends_at: a(16).beginning_of_day, all_day: true)
    evenement(@formation, titre: "Seance de rentree", starts_at: a(24, 14))
    semisto = evenement(@transversal, titre: "Semisto Day", starts_at: a(25, 10))

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_response :success

    # Pôle Academy, type « Standard » : grenade (le type aurait donné prune).
    assert_includes puce_de("Weekly Academy")["style"], ACADEMY
    # Pôle Design Lab, type « Formation » : artichaut (le type aurait donné grenade).
    banner = css_select("[data-testid=cal-event-span]").first
    assert_includes banner["style"], DESIGN_LAB
    # Sans pôle, type « Design » : la prune par défaut (le type aurait donné artichaut).
    assert_includes puce_de("Semisto Day")["style"], PRUNE
    assert css_select("[data-testid=minimonth-dot]").any? { |d| d["style"].include?(ACADEMY) }
    assert css_select("[data-testid=upcoming-pole]").any? { |d| d["style"].include?(ACADEMY) }
    assert css_select("[data-testid=agenda-event]").any? { |d| d["style"].include?(ACADEMY) }
    assert_includes bulle_de(weekly).to_s, ACADEMY
    assert_includes bulle_de(semisto).to_s, PRUNE

    # La liste des projets (modale « N projets… ») : la case de chaque projet.
    checkboxes = css_select("[data-testid=calendar-project-filter]").to_h { |n| [ n.text.squish, n.css("span").first["style"] ] }
    assert_includes checkboxes["Cursus 2026-2027"], ACADEMY
    assert_includes checkboxes["Design Labs"], DESIGN_LAB
    assert_includes checkboxes["Semisto HQ"], PRUNE

    assert_no_match(/#123456/i, response.body, "la couleur du projet n'est plus lue sur cet écran")
    assert_no_match(/#abcdef/i, response.body)
  end

  test "ISC-1476 la couleur est posée UNE fois par le contrôleur, sur l'item, d'après le pôle" do
    evenement(@design, titre: "Design Lab", starts_at: a(10))
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    item = @controller.view_assigns["items_by_day"].values.flatten.find { |i| i[:kind] == :event }
    assert_equal DESIGN_LAB, item[:color], "pôle Design Lab — le type « Formation » n'est pas lu"
    assert_equal DESIGN_LAB, @controller.view_assigns["project_colors"][@design.id]
    assert_equal ACADEMY, @controller.view_assigns["pole_colors"][@pole_academy.id.to_s]
    assert_equal PRUNE, @controller.view_assigns["pole_colors"]["none"]
  end

  test "ISC-1476 changer le pôle d'un projet change sa couleur ; aucun type n'est touché" do
    evenement(@transversal, titre: "Semisto Day", starts_at: a(25, 10))
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_includes puce_de("Semisto Day")["style"], PRUNE

    en_tant_que_patron { @transversal.update!(pole: @pole_academy) }
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_includes puce_de("Semisto Day")["style"], ACADEMY
    assert_equal %w[circle academy design], [ @formation, @design, @transversal ].map { |p| p.reload.kind },
      "l'écran lit le pôle ; les types restent ce qu'ils étaient (ISC-1480)"
  end

  # ── ISC-1477 (#1382, remplace ISC-1462) — le filtre par `Pole` ──────────────

  def pastilles
    css_select("[data-testid=calendar-pole-pill]").to_h { |p| [ p["data-pole"], p ] }
  end

  def compte(badge) = badge.css("[data-testid=calendar-pole-count]").text.strip

  test "ISC-1477 une pastille par Pole ACTIVÉ présent, ordre position, libellé Pole#label, puis « Transversal »" do
    # Un pôle ACTIVÉ sans projet (Pépinière-école) et un pôle DÉSACTIVÉ avec
    # projet (In Situ) : ni l'un ni l'autre n'a de pastille.
    in_situ = @hub.poles.find_by!(canonical_key: "in_situ")
    in_situ.update!(enabled: false)
    worksite = projet("Chantier Ciney", kind: "circle", pole: in_situ)
    evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    evenement(@formation, titre: "Weekly Academy 2", starts_at: a(16))
    evenement(@design, titre: "Design Morning", starts_at: a(10))
    evenement(@transversal, titre: "Semisto Day", starts_at: a(25, 10))
    evenement(worksite, titre: "Plantation Ciney", starts_at: a(26, 10))

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-projects-trigger]", 1, "« N projets… » ouvre toujours la modale"
    order = css_select("[data-testid=calendar-toolbar-2] [data-testid=calendar-pole-pill]").map { |p| p.text.squish.sub(/\s*\d+\z/, "") }
    assert_equal [ "Design Lab", "Academy", "Transversal" ], order,
      "Design Lab (position 0) puis Academy (1) ; Pépinière-école n'a pas de projet, In Situ est désactivé ; Transversal en dernier"
    p = pastilles
    assert_equal "2", compte(p[@pole_academy.id.to_s])
    assert_equal "1", compte(p[@pole_design.id.to_s])
    assert_equal "2", compte(p["none"]), "Semisto Day + le projet du pôle désactivé, rangé sous « Transversal »"
    assert_includes p[@pole_academy.id.to_s]["style"], ACADEMY
    assert_includes p["none"]["style"], PRUNE
    assert p.values.all? { |x| x["data-on"] == "true" }, "aucune pastille éteinte = tous les pôles"
    assert_equal "Academy : 2 événement(s) ce mois-ci", p[@pole_academy.id.to_s]["title"]
    assert_nil p[in_situ.id.to_s], "un pôle désactivé n'a pas de pastille"
    assert_no_match(/Formation|Standard|Quartier général/, css_select("[data-testid=calendar-pole-pills]").text,
      "plus aucun libellé de TYPE dans la rangée")
  end

  test "ISC-1477 pas de pastille « Transversal » quand tous les projets ont un pôle" do
    # Les projets des fixtures du hub n'ont pas de pôle : on les range tous.
    en_tant_que_patron { @hub.projects.where(pole_id: nil).update_all(pole_id: @pole_design.id) }
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_response :success
    assert_nil pastilles["none"]
    assert_equal [ @pole_design.id.to_s, @pole_academy.id.to_s ], pastilles.keys
  end

  test "ISC-1477 poles[] filtre l'écran, none = Transversal, intersection avec project_ids, « toutes éteintes » = toutes" do
    evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    evenement(@design, titre: "Design Morning", starts_at: a(10))
    evenement(@transversal, titre: "Semisto Day", starts_at: a(11))

    get calendar_path(view: "calendar", month: "2026-09", poles: [ @pole_academy.id ], ancienne: 1)
    assert puce_de("Weekly Academy")
    assert_nil puce_de("Design Morning"), "le pôle Design Lab est éteint"
    assert_nil puce_de("Semisto Day"), "« Transversal » est éteint"
    p = pastilles
    assert_equal "true",  p[@pole_academy.id.to_s]["data-on"]
    assert_equal "false", p[@pole_design.id.to_s]["data-on"]
    assert_equal "false", p["none"]["data-on"]
    assert_includes p["none"]["class"], "border-dashed", "éteinte = pointillée"
    # Le compteur d'une pastille éteinte reste : c'est ce qu'on rallumerait.
    assert_equal "1", compte(p[@pole_design.id.to_s])
    # Éteindre la dernière allumée les rallume toutes : le lien retire `poles`.
    assert_not_includes p[@pole_academy.id.to_s]["href"], "poles", "éteindre la dernière = tout rallumer"
    # Rallumer une pastille éteinte l'AJOUTE à l'ensemble allumé.
    assert_equal [ @pole_academy.id.to_s, "none" ].sort,
      Rack::Utils.parse_nested_query(URI(p["none"]["href"]).query)["poles"].sort

    # `none` sélectionne les projets sans pôle, et eux seuls.
    get calendar_path(view: "calendar", month: "2026-09", poles: [ "none" ], ancienne: 1)
    assert puce_de("Semisto Day")
    assert_nil puce_de("Weekly Academy")
    assert_nil puce_de("Design Morning")

    # Intersection avec project_ids : Academy ∩ {Design Labs} = rien.
    get calendar_path(view: "calendar", month: "2026-09", poles: [ @pole_academy.id ], project_ids: [ @design.id ], ancienne: 1)
    assert_nil puce_de("Weekly Academy")
    assert_nil puce_de("Design Morning")

    # Un pôle inconnu (ou d'un autre hub) ne filtre rien.
    get calendar_path(view: "calendar", month: "2026-09", poles: [ "999999" ], ancienne: 1)
    assert puce_de("Weekly Academy")
    assert puce_de("Design Morning")
    assert puce_de("Semisto Day")
  end

  test "ISC-1477 poles[] se combine avec starred" do
    evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    evenement(@design, titre: "Design Morning", starts_at: a(10))
    en_tant_que_patron do
      [ @formation, @design ].each { |p| ProjectMembership.create!(project: p, user: @lecteur, starred: true) }
    end

    get calendar_path(view: "calendar", month: "2026-09", starred: "1", poles: [ @pole_design.id ], ancienne: 1)
    assert puce_de("Design Morning")
    assert_nil puce_de("Weekly Academy")
  end

  test "ISC-1477 kinds[] n'est plus lu : une URL résiduelle affiche tous les pôles, sans erreur" do
    evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    evenement(@design, titre: "Design Morning", starts_at: a(10))
    evenement(@transversal, titre: "Semisto Day", starts_at: a(11))

    get calendar_path(view: "calendar", month: "2026-09", kinds: [ "academy" ], ancienne: 1)
    assert_response :success
    assert puce_de("Weekly Academy")
    assert puce_de("Design Morning")
    assert puce_de("Semisto Day")
    assert pastilles.values.all? { |x| x["data-on"] == "true" }
    assert pastilles.values.none? { |x| x["href"].include?("kinds") }, "les pastilles ne propagent pas le paramètre mort"
  end

  TOUS = [ "Weekly Academy", "Design Morning", "Semisto Day" ].freeze

  test "ISC-1477 le flux iCal honore poles[] (none compris) et ignore kinds[]" do
    evenement(@formation, titre: "Weekly Academy", starts_at: a(23))
    evenement(@design, titre: "Design Morning", starts_at: a(24))
    evenement(@transversal, titre: "Semisto Day", starts_at: a(25))
    token = @patron.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    TOUS.each { |t| assert_includes response.body, t }

    get calendar_feed_path(token: token, hub_id: @hub.id, poles: [ @pole_design.id ])
    assert_response :success
    assert_includes response.body, "Design Morning"
    assert_not_includes response.body, "Weekly Academy"
    assert_not_includes response.body, "Semisto Day"

    get calendar_feed_path(token: token, hub_id: @hub.id, poles: [ "none" ])
    assert_includes response.body, "Semisto Day"
    assert_not_includes response.body, "Design Morning"

    get calendar_feed_path(token: token, hub_id: @hub.id, kinds: [ "academy" ])
    assert_response :success
    TOUS.each { |t| assert_includes response.body, t }

    get calendar_feed_path(token: token, hub_id: @hub.id, poles: [ "zorglub" ])
    assert_response :success
    assert_includes response.body, "Design Morning", "une clé inconnue ne filtre rien"
  end

  test "ISC-1477 le lien d'abonnement de l'écran filtré porte poles[]" do
    get calendar_path(view: "calendar", month: "2026-09", poles: [ @pole_design.id ], ancienne: 1)
    link = css_select("[data-testid=upcoming-subscribe]").first
    assert_includes CGI.unescape(link["href"]), "poles[]=#{@pole_design.id}"
  end

  # ── ISC-1478 (#1382) — la bulle dit le pôle ─────────────────────────────────

  test "ISC-1478 l'en-tête de bulle dit « Pôle · Projet », ou « Transversal · Projet » sans pôle" do
    weekly  = evenement(@formation, titre: "Weekly Academy", starts_at: a(9))
    morning = evenement(@design, titre: "Design Morning", starts_at: a(10))
    semisto = evenement(@transversal, titre: "Semisto Day", starts_at: a(11))

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    header = ->(rec) { bulle_de(rec).css("[data-testid=bubble-pole]").text.squish }
    assert_equal "Academy · Cursus 2026-2027", header.call(weekly), "et non « Standard · … »"
    assert_equal "Design Lab · Design Labs", header.call(morning), "et non « Formation · … »"
    assert_equal "Transversal · Semisto HQ", header.call(semisto), "et non « Design · … »"
  end

  # ── ISC-1463 — la puce dit d'où vient l'événement et qui y est ──────────────

  test "ISC-1463 heure en gras + projet, puis les visages, organisateurs d'abord et cerclés" do
    organization  = membre("Olga")
    parts = %w[Ana Ben Cal].map { |n| membre(n) }
    # Olga est organisatrice ET participante : elle n'apparaît qu'une fois, en tête.
    evenement(@formation, titre: "Comite", starts_at: a(9, 14, 30),
              organisateurs: [ organization ], participants: parts + [ organization ])

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    bullet = puce_de("Comite")
    hour = bullet.css("[data-testid=cal-event-time]").first
    assert_equal "14:30", hour.text.strip
    assert_includes hour["class"], "font-bold"
    assert_equal "Cursus 2026-2027", bullet.css("[data-testid=cal-event-project]").text.strip
    assert_includes bullet.css("[data-testid=cal-event-project]").first["class"], "truncate"

    faces = bullet.css("[data-testid=cal-event-participants] > span[title]")
    assert_equal [ "Olga · organise", "Ana", "Ben" ], faces.map { |v| v["title"] },
      "organisateurs d'abord, dédoublonnés, infobulle « Nom · organise »"
    assert_includes faces.first["class"], "ring-brand-600", "l'organisatrice est cerclée de prune"
    assert_not_includes faces[1]["class"], "ring-brand-600"
  end

  test "ISC-1463 au-delà de trois visages, « +N » ; sans personne, pas de ligne" do
    evenement(@formation, titre: "Assemblee", starts_at: a(9), participants: 7.times.map { |i| membre("P#{i}") })
    evenement(@formation, titre: "Seul au monde", starts_at: a(10))

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    cluster = puce_de("Assemblee").css("[data-testid=cal-event-participants]").first
    # « Carnet de saison » (2026-11-27) : les visages rejoignent la ligne de
    # l'heure, à droite — trois au plus (maquette C).
    assert_equal 3, cluster.css("> span[title]").size
    assert_equal "+4", cluster.css("[data-testid=cal-event-more-people]").text.strip
    assert_empty puce_de("Seul au monde").css("[data-testid=cal-event-participants]")
  end

  # Le patron de `calendar_1331_test` : on ne mesure pas un plafond mais la
  # STABILITÉ. Chaque événement a ses PROPRES organisateurs et participants
  # (tous différents), sans quoi le préchargeur rendrait les mêmes objets et la
  # mesure resterait plate même avec un N+1.
  #
  # #1382 (ISC-1479) — les événements tournent sur TROIS projets de pôles
  # différents (Academy, Design Lab, sans pôle) : la couleur, la pastille et
  # l'en-tête de bulle lisent le `Pole` de chacun, et sans le préchargement
  # `bucket: :pole` le mois à 20 coûterait une requête de pôle par projet.
  # L'ORDRE de la rotation compte : le mois à 2 ne touche qu'UN pôle (Academy,
  # puis le projet sans pôle, qui n'en charge aucun), le mois à 20 en touche
  # deux. Avec la rotation Academy, Design Lab, sans pôle, les deux mois
  # chargeaient chacun deux pôles et un N+1 de pôle passait inaperçu (vérifié
  # en retirant `bucket: :pole` : le test restait vert).
  test "ISC-1463 ISC-1479 un mois à 20 événements de pôles différents coûte autant de requêtes qu'un mois à 2" do
    pool = 80.times.map { |i| membre("M#{i}") }
    projects = [ @formation, @transversal, @design ]
    set = ->(i) do
      evenement(projects[i % 3], titre: "Reunion #{i}", starts_at: a(1 + i, 10),
                organisateurs: [ pool[i * 4] ], participants: pool[(i * 4 + 1), 3])
    end

    2.times { |i| set.call(i) }
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    small, = mesurer { get calendar_path(view: "calendar", month: "2026-09", ancienne: 1) }
    assert_response :success
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-participants]", 2

    (2...20).each { |i| set.call(i) }
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    large, sql = mesurer { get calendar_path(view: "calendar", month: "2026-09", ancienne: 1) }
    assert_response :success
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-participants]", 20

    assert_equal small, large,
      "dix fois plus d'événements, le même nombre de requêtes — sinon c'est un N+1 :\n#{sql.join("\n")}"
  end

  # ── ISC-1464 — la teinte = participant ──────────────────────────────────────

  test "ISC-1464 data-mine vrai pour un participant, faux pour un organisateur qui ne participe pas" do
    evenement(@formation, titre: "J'y vais", starts_at: a(9), participants: [ @lecteur ])
    evenement(@formation, titre: "Je l'organise", starts_at: a(10), organisateurs: [ @lecteur ])
    evenement(@design, titre: "Chantier long", starts_at: a(14).beginning_of_day,
              ends_at: a(16).beginning_of_day, all_day: true, organisateurs: [ @lecteur ])

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_equal "true",  puce_de("J'y vais")["data-mine"]
    assert_equal "false", puce_de("Je l'organise")["data-mine"]
    assert_includes puce_de("J'y vais")["class"].split, "is-mine", "« Carnet de saison » : carte blanche, filet prune"
    assert_select "[data-testid=cal-event-span][data-mine=false]", 1, "le bandeau suit la même règle"

    get calendar_path(view: "agenda", month: "2026-09", ancienne: 1)
    cards = css_select("[data-testid=agenda-event]").to_h { |c| [ c["title"], c ] }
    assert_equal "true",  cards["J'y vais"]["data-mine"]
    assert_equal "false", cards["Je l'organise"]["data-mine"]
    assert_includes cards["J'y vais"]["class"], "bg-brand-50"
  end

  test "ISC-1464 « Ce qui me concerne » retient toujours l'organisateur non participant" do
    evenement(@formation, titre: "Je l'organise", starts_at: a(10), organisateurs: [ @lecteur ])
    evenement(@formation, titre: "Pas pour moi", starts_at: a(11))

    get calendar_path(view: "calendar", month: "2026-09", scope: "mine", ancienne: 1)
    assert puce_de("Je l'organise"), "le filtre garde la définition large (ISC-1079)"
    assert_nil puce_de("Pas pour moi")
  end

  # ── ISC-1465 — le détail en bulle ───────────────────────────────────────────

  test "ISC-1465 chaque déclencheur ouvre la bulle et reste un lien vers l'événement sans JS" do
    rec = evenement(@formation, titre: "Weekly Academy", starts_at: a(24, 9))
    evenement(@design, titre: "Chantier long", starts_at: a(14).beginning_of_day,
              ends_at: a(16).beginning_of_day, all_day: true)

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    %w[cal-event cal-event-span agenda-event upcoming-event].each do |testid|
      nodes = css_select("[data-testid=#{testid}]")
      assert nodes.any?, "#{testid} présent"
      nodes.each do |n|
        assert_equal "calendar-bubble#open", n["data-action"], "#{testid} ouvre la bulle"
        assert n["data-calendar-bubble-id-param"].present?
        assert_match %r{/schedule_entries/\d+}, n["href"], "#{testid} reste un lien vers l'événement"
      end
    end
    assert_select "[data-testid=cal-bubble][hidden]", 1, "un seul panneau, fermé au chargement"
    assert bulle_de(rec), "une fiche par événement"
  end

  test "ISC-1465 la bulle dit pôle · projet, titre, date, rôle, organisateurs, participants, projet — et un seul bouton" do
    organization = membre("Olga")
    rec = evenement(@formation, titre: "Weekly Academy", starts_at: a(9, 9),
                    organisateurs: [ organization, @lecteur ], participants: [ @lecteur, membre("Ana") ])

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    b = bulle_de(rec)
    text = ->(id) { b.css("[data-testid=#{id}]").text.squish }
    assert_equal "Academy · Cursus 2026-2027", text.call("bubble-pole")
    assert_equal "Weekly Academy", text.call("bubble-title")
    assert_equal "mercredi 9 septembre · 09:00", text.call("bubble-when")
    assert_equal "Tu organises · Tu y participes", text.call("bubble-role")
    assert_includes text.call("bubble-organizers"), "Olga"
    assert_includes text.call("bubble-organizers"), "Lou"
    assert_includes text.call("bubble-participants"), "Ana"
    assert_equal "Cursus 2026-2027", text.call("bubble-project")
    assert b.css("[data-testid=bubble-cancelled]").empty?

    links = b.css("a")
    assert_equal 1, links.size, "UN SEUL bouton : « Ouvrir »"
    assert_equal "Ouvrir", links.first.text.strip
    assert_equal schedule_entry_path(rec), links.first["href"]
  end

  test "ISC-1465 la date de la bulle : toute la journée, plusieurs jours, annulé" do
    day  = evenement(@formation, titre: "Journee", starts_at: a(12).beginning_of_day, all_day: true)
    range = evenement(@design, titre: "Hortifolies", starts_at: a(12).beginning_of_day,
                      ends_at: a(14).beginning_of_day, all_day: true)
    month  = evenement(@design, titre: "A cheval", starts_at: a(30).beginning_of_day,
                      ends_at: Time.zone.local(2026, 10, 2), all_day: true)
    cancelled = evenement(@formation, titre: "Semisto Day", starts_at: a(19, 10))
    en_tant_que_patron { cancelled.recordable.cancel!(@patron) }

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    at_time = ->(rec) { bulle_de(rec).css("[data-testid=bubble-when]").text.squish }
    assert_equal "samedi 12 septembre · toute la journée", at_time.call(day)
    assert_equal "Du samedi 12 au lundi 14 septembre", at_time.call(range)
    assert_equal "Du mercredi 30 septembre au vendredi 2 octobre", at_time.call(month)
    assert_equal "Annulé", bulle_de(cancelled).css("[data-testid=bubble-cancelled]").text.strip
    assert bulle_de(day).css("[data-testid=bubble-role]").empty?, "ni organisateur ni participant : pas de ligne de rôle"
  end

  # ── ISC-1466 — la colonne « À venir » ───────────────────────────────────────

  test "ISC-1466 trois groupes, traverse le mois, exclut annulés et passés, quatre au plus dans « Plus tard »" do
    evenement(@formation, titre: "Hier", starts_at: a(21, 10))
    evenement(@formation, titre: "Demain", starts_at: a(23, 10))
    cancelled = evenement(@formation, titre: "Annule jeudi", starts_at: a(24, 10))
    en_tant_que_patron { cancelled.recordable.cancel!(@patron) }
    evenement(@design, titre: "Lundi prochain", starts_at: a(28, 14))
    (5..9).each { |j| evenement(@formation, titre: "Octobre #{j}", starts_at: Time.zone.local(2026, 10, j, 9)) }

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    group = ->(key) { css_select("[data-testid=upcoming-group-#{key}] [data-testid=upcoming-title]").map { |n| n.text.strip } }
    assert_equal [ "Demain" ], group.call("this_week")
    assert_equal [ "Lundi prochain" ], group.call("next_week")
    assert_equal [ "Octobre 5", "Octobre 6", "Octobre 7", "Octobre 8" ], group.call("later"),
      "octobre apparaît le 22 septembre ; quatre au plus"
    assert_not_includes response.body.scan(/data-testid="upcoming-title">([^<]+)/).flatten, "Hier"

    entry = css_select("[data-testid=upcoming-event]").first
    assert_includes entry.text, "mer"
    assert_includes entry.text, "23"
    assert_includes entry.text, "sept."
    assert_includes entry.text, "10:00"
    assert_includes entry.text, "Cursus 2026-2027"
    assert_select "[data-testid=upcoming-subscribe-card] [data-testid=upcoming-subscribe]", 1
  end

  test "ISC-1466 « À venir » obéit aux filtres de l'écran, et dit « Rien de prévu. » quand un groupe est vide" do
    evenement(@formation, titre: "Weekly demain", starts_at: a(23, 10))
    evenement(@design, titre: "Design demain", starts_at: a(23, 11))

    get calendar_path(view: "calendar", month: "2026-09", poles: [ @pole_design.id ], ancienne: 1)
    titles = css_select("[data-testid=upcoming-title]").map { |n| n.text.strip }
    assert_equal [ "Design demain" ], titles
    assert_equal "Rien de prévu.", css_select("[data-testid=upcoming-group-next_week] [data-testid=upcoming-nothing]").text.strip

    get calendar_path(view: "calendar", month: "2026-09", q: "Weekly", ancienne: 1)
    assert_equal [ "Weekly demain" ], css_select("[data-testid=upcoming-title]").map { |n| n.text.strip }
  end

  test "ISC-1466 la requête est bornée : elle ne charge pas tout le hub" do
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    _, sql = mesurer { get calendar_path(view: "calendar", month: "2026-09", ancienne: 1) }
    upcoming = sql.select { |q| q.include?("cancelled_at IS NULL") }
    assert_equal 2, upcoming.size, "deux requêtes pour « À venir » :\n#{upcoming.join("\n")}"
    assert upcoming.all? { |q| q.match?(/LIMIT/i) }, "chacune plafonnée"
  end

  # ── ISC-1467 — la grille ────────────────────────────────────────────────────

  test "ISC-1467 hors mois hachuré, week-end, jours passés atténués, aujourd'hui cerclé, en-tête du jour prune" do
    evenement(@formation, titre: "Passe", starts_at: a(9))

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    headers = css_select("[data-testid=calendar-weekday]")
    assert_equal %w[lun mar mer jeu ven sam dim], headers.map { |n| n.text.strip }
    assert_includes headers[1]["class"], "text-brand-600", "mardi 22 : l'en-tête MAR est prune"
    assert_not_includes headers[0]["class"], "text-brand-600"
    assert_no_match(/semaine \d|week-number|S\d{2}\b/i, css_select("[data-testid=calendar-grid]").to_s)

    assert_includes css_select("[data-testid=day-cell-2026-08-31]").first["class"], "tn-cal-hors-mois"
    assert_equal "true", css_select("[data-testid=day-cell-2026-09-26]").first["data-weekend"]
    assert_includes css_select("[data-testid=day-cell-2026-09-26]").first["class"].split, "bg-loam-50"
    past = css_select("[data-testid=day-cell-2026-09-09]").first
    assert_equal "true", past["data-past"]
    assert_includes past.css("[data-testid=day-items]").first["class"], "opacity-60"
    assert_includes past.css("[data-testid=day-number]").first["class"], "text-loam-300"
    auj = css_select("[data-testid=day-cell-2026-09-22]").first
    assert_includes auj["class"], "is-today", "« Carnet de saison » : la tuile du jour, prune foncé (`.tn-cal-tuile.is-today`)"
    assert_includes auj.css("[data-testid=day-number]").first["class"], "text-white"

    addition = css_select("[data-testid=day-cell-2026-09-24] [data-testid=cal-add]").first
    assert_equal "+ Ajouter", addition.text.strip
    assert_includes addition["href"], "date=2026-09-24"
    assert_equal "schedule_modal", addition["data-turbo-frame"], "le même composer que le clic sur la case"
  end

  # ── ISC-1468 — l'agenda sans vide ───────────────────────────────────────────

  test "ISC-1468 les jours vides se replient, aujourd'hui reste, les semaines sont nommées" do
    evenement(@formation, titre: "Weekly Academy", starts_at: a(9, 9), organisateurs: [ @patron ])
    evenement(@design, titre: "Design Lab", starts_at: a(25, 14))

    get calendar_path(view: "agenda", month: "2026-09", ancienne: 1)
    assert_response :success
    fallbacks = css_select("[data-testid=calendar-agenda] [data-testid=agenda-empty-run]").map { |n| n.text.squish }
    assert_includes fallbacks, "1 – 6 sept. · rien de prévu"
    assert_includes fallbacks, "7 – 8 sept. · rien de prévu"
    assert_includes fallbacks, "lun. 21 · rien de prévu"
    assert_includes fallbacks, "23 – 24 sept. · rien de prévu"
    assert_operator css_select("[data-testid=agenda-empty-run]").size, :<, 12,
      "22 lignes « Rien de prévu. » pour 14 événements, c'était le défaut"
    assert_equal "Aujourd'hui : rien de prévu.", css_select("[data-testid=agenda-today-empty]").text.strip
    assert_select "[data-testid=agenda-day-2026-09-22][aria-current=date]", 1

    weeks = css_select("[data-testid=agenda-week]").map { |n| n.text.strip }
    assert_includes weeks, "Semaine du 7 septembre"
    assert_includes weeks, "Semaine du 31 août"

    card = css_select("[data-testid=agenda-event]").find { |c| c["title"] == "Weekly Academy" }
    assert_includes card["class"].split, "rounded-none", "cartes sans border-radius"
    assert_includes card["style"], "border-left: 3px solid #{ACADEMY}"
    assert_includes card.text.squish, "09:00"
    assert_includes card.text.squish, "Cursus 2026-2027 · organisé par #{@patron.display_name}"
    assert_includes css_select("[data-testid=agenda-day-2026-09-09]").first["class"], "opacity-60", "jour passé atténué"
    assert_not_includes css_select("[data-testid=agenda-day-2026-09-25]").first["class"], "opacity-60"
  end

  test "ISC-1468 chaque jour du mois a son ancre, même replié" do
    get calendar_path(view: "agenda", month: "2026-09", ancienne: 1)
    (1..30).each do |j|
      assert_select "#agenda-2026-09-#{format('%02d', j)}", 1
    end
  end

  # ── ISC-1469 — le téléphone ─────────────────────────────────────────────────

  test "ISC-1469 le mini-mois : un lien par jour vers l'agenda, trois pastilles de pôle au plus" do
    4.times { |i| evenement(@formation, titre: "Seance #{i}", starts_at: a(10, 8 + i)) }

    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    assert_select "[data-testid=calendar-minimonth].md\\:hidden", 1
    day = css_select("[data-testid=minimonth-day-2026-09-10]").first
    assert_equal "#agenda-2026-09-10", day["href"]
    assert_equal 3, day.css("[data-testid=minimonth-dot]").size
    assert_includes css_select("[data-testid=minimonth-day-2026-09-22] span").first["class"], "bg-brand-600"
    # La grille se masque sous 768 px ; l'agenda du téléphone est là.
    assert_includes css_select("[data-testid=calendar-grid]").first["class"], "hidden"
    assert_select "[data-testid=calendar-agenda-mobile]", 1
    # La bascule Grille/Agenda est masquée au téléphone.
    assert_select ".hidden.md\\:block [data-testid=calendar-view-toggle]", 1
  end

  # ── ISC-1470 — la barre d'outils ────────────────────────────────────────────

  test "ISC-1470 rangée 1 puis rangée 2, dans l'ordre, libellés français" do
    get calendar_path(view: "calendar", month: "2026-09", ancienne: 1)
    r1 = css_select("[data-testid=calendar-toolbar-1]").first.to_s
    order1 = [ 'data-testid="cal-prev"', 'data-testid="cal-next"', 'data-testid="cal-month-picker"',
               'data-shortcut="today"', 'data-testid="calendar-view-toggle"', 'data-testid="calendar-new-event"' ]
    positions = order1.map { |m| r1.index(m) }
    assert positions.all?, "rangée 1 complète : #{order1.zip(positions).inspect}"
    assert_equal positions.sort, positions, "rangée 1 dans l'ordre"
    assert_includes css_select("[data-testid=calendar-new-event]").text, "Nouvel événement"

    r2 = css_select("[data-testid=calendar-toolbar-2]").first
    html2 = r2.to_s
    order2 = [ "Tout le collectif", "Ce qui me concerne", 'data-testid="calendar-pole-pills"',
               "Voir l'agenda de…", 'placeholder="Filtrer…"', 'data-testid="calendar-projects-trigger"' ]
    positions2 = order2.map { |m| html2.index(m) || html2.index(ERB::Util.html_escape(m)) }
    assert positions2.all?, "rangée 2 complète : #{order2.zip(positions2).inspect}"
    assert_equal positions2.sort, positions2, "rangée 2 dans l'ordre"
    assert_match(/\d+ projets…/, r2.css("[data-testid=calendar-projects-trigger]").text)
  end
end
