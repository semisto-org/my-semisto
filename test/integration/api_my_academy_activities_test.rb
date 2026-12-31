require "test_helper"

# v2 : l'accueil « Activités » de l'Academy (`GET /api/v1/my/academy/activities`),
# pour l'écran React `/app/academy`. Les mêmes lectures que l'écran v1
# `/academio/activities`, la même garde (le grant `academio` dans le hub
# courant), et rien d'un autre hub.
class ApiMyAcademyActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  # `jours` : Date, ou { jour:, lieu:, point: } (lieu libre de la séance, point de rendez-vous).
  def session!(name, jours: [], statut: "planned", hub: @hub, membre: true, type: @type, places: nil)
    creator = @me
    project = Project.create!(hub: hub, name: name, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: creator, access: "invite_only", training_type: (hub == @hub ? type : nil),
                             max_participants: places.to_i)
    project.project_memberships.create!(user: @me) if membre
    project.project_memberships.create!(user: @other_one) unless membre
    unless jours.empty?
      calendar = project.install_tool!(kind: "schedule", name: "Calendrier", creator: creator).root_recording
      jours.each do |spec|
        day, venue, point = spec.is_a?(Hash) ? [ spec.fetch(:jour), spec[:lieu], spec[:point] ] : [ spec, nil, nil ]
        Recording.compose!(bucket: project, creator: creator, parent: calendar,
                           recordable: ScheduleEntry.new(starts_at: day.to_time.change(hour: 9), ends_at: day.to_time.change(hour: 17),
                                                         location: venue, meeting_point: point),
                           title: "Séance")
      end
    end
    project
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def register!(project, status)
    list = project.tools.find_by(kind: "participant_list")&.root_recording ||
            project.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    contact = project.hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
    Recording.compose!(bucket: project, creator: @me, parent: list,
                       recordable: Participant.new(contact: contact, status: status, source: "manual"), title: "Alice")
  end

  def read(params = {})
    get "/api/v1/my/academy/activities", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_activities")
  end

  test "échéanciers en retard : ceux des sessions que je vois, avec le montant et les relances ; rien d'une session invisible ni d'une inscription annulée" do
    mine = session!("Focus d'automne", jours: [ Date.current + 30 ])
    hidden = session!("Session d'une autre équipe", jours: [ Date.current + 30 ], membre: false)
    plan_for = lambda do |rec|
      travel_to(Date.current - 40) { PaymentPlan.define!(rec.recordable, [ { amount_cents: 30_000, due_on: Date.current + 10 }, { amount_cents: 50_000, due_on: Date.current + 60 } ]) }
    end
    overdue = register!(mine, "registered")
    plan_for.(overdue)
    cancelled = register!(mine, "cancelled")
    plan_for.(cancelled)
    plan_for.(register!(hidden, "registered"))
    memberships(:one_wallonie).update_column(:role, "member")

    delays = read.fetch("overdue_due_dates")
    assert_equal [ overdue.id ], delays.map { |r| r["id"] }
    row = delays.first
    assert_equal "Focus d'automne", row["session"]
    assert_match %r{\A/app/academy/sessions/\d+\?collect=#{overdue.id}\z}, row["url"]
    assert_equal 30_000, row.dig("retard", "overdue_cents")
    assert_equal 30, row.dig("retard", "jours")
    assert_equal 0, row.dig("retard", "follow_ups")
    assert_equal Date.current.iso8601, row.dig("retard", "next_follow_up")
  end

  test "les sessions : à venir par date, passées (faites ou annulées) repliées à part, inscrits et places" do
    late = session!("Greffe d'avril", jours: [ Date.current + 60 ], places: 12)
    early = session!("Taille d'hiver", jours: [ Date.current + 10, Date.current + 11 ])
    done = session!("Taille d'automne", jours: [ Date.current - 40 ], statut: "done")
    cancelled = session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    without = session!("Sans séance")
    register!(late, "registered")
    register!(late, "confirmed")
    register!(late, "cancelled")

    a = read
    assert_equal [ early.id, late.id, without.id ], a["a_venir"].map { |s| s["id"] }, "triées par séance ; sans séance, en dernier (valeur nil)"
    assert_nil a["a_venir"].last["du"], "« date à fixer » : pas de date"
    assert_equal [ cancelled.id, done.id ].sort, a["passees"].map { |s| s["id"] }.sort
    registry = a["a_venir"].find { |s| s["id"] == late.id }
    assert_equal 2, registry["inscrits"], "inscrit·es = registered + confirmed, comme le Remplissage"
    assert_equal 12, registry["capacity"]
    assert_equal({ "id" => @type.id, "nom" => "Taille" }, registry["type"])
    assert_equal "#EF4444", registry["couleur"]
    assert_equal (Date.current + 60).iso8601, registry["du"]
    winter = a["a_venir"].first
    assert_equal [ (Date.current + 10).iso8601, (Date.current + 11).iso8601 ], [ winter["du"], winter["au"] ]
    assert_nil winter["capacity"], "ni places ni quotas : illimité"
    assert a["passees"].find { |s| s["id"] == cancelled.id }["annulee"]
    assert_match %r{\A/}, registry["url"]
  end

  test "les sessions : plusieurs lieux de séances distincts, joints ; le lieu du projet en repli" do
    sources = @hub.training_locations.create!(name: "Les 4 Sources")
    multi = session!("Cursus deux lieux", jours: [
      { jour: Date.current + 20, lieu: "Les 4 Sources" },
      { jour: Date.current + 21, lieu: "Jardins d'ici" },
      { jour: Date.current + 22, lieu: "Les 4 Sources" }
    ])
    fallback = session!("Repli projet", jours: [ Date.current + 30 ])
    fallback.update!(training_location: sources)
    same = session!("Même lieu trois fois", jours: [
      { jour: Date.current + 40, lieu: "Erpent" },
      { jour: Date.current + 41, lieu: "Erpent" }
    ])
    visio = session!("Visio", jours: [ { jour: Date.current + 50, lieu: "https://visio.exemple.org/salle" } ])
    # No free-text location: the two dates live in the meeting point (the case
    # where the activity's single training location would hide the second place).
    rendezvous = session!("Deux rendez-vous", jours: [
      { jour: Date.current + 60, point: "9h, Maison du verger" },
      { jour: Date.current + 61, point: "9h, Les 4 Sources" }
    ])
    rendezvous.update!(training_location: sources)
    prime = session!("Lieu saisi prime", jours: [
      { jour: Date.current + 70, lieu: "Erpent", point: "8h30 au parking" }
    ])

    a = read
    assert_equal "Les 4 Sources · Jardins d'ici", a["a_venir"].find { |s| s["id"] == multi.id }["lieu"]
    assert_equal "Les 4 Sources", a["a_venir"].find { |s| s["id"] == fallback.id }["lieu"]
    assert_equal "Erpent", a["a_venir"].find { |s| s["id"] == same.id }["lieu"]
    assert_equal "En visio", a["a_venir"].find { |s| s["id"] == visio.id }["lieu"]
    assert_equal "9h, Maison du verger · 9h, Les 4 Sources", a["a_venir"].find { |s| s["id"] == rendezvous.id }["lieu"]
    assert_equal "Erpent", a["a_venir"].find { |s| s["id"] == prime.id }["lieu"], "un lieu saisi prime sur le point de rendez-vous"

    bubbles = timeline_class_sessions.select { |s| s["session"] == "Deux rendez-vous" }
    assert_equal [ "9h, Maison du verger", "9h, Les 4 Sources" ], bubbles.map { |s| s["lieu"] }
  end

  test "les onglets de la lentille : Activités mène à la v2, le reste à la v1" do
    a = read
    assert_equal %w[activities tasks contacts ideas reporting documents settings], a["onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy", a["onglets"].first["url"]
    assert_equal "Activités", a["onglets"].first["libelle"]
    assert_equal "/app/academy/settings/promo-codes", a["onglets"].find { |o| o["cle"] == "settings" }["url"]
    assert_equal [ [ "activities", "Prochainement", "/app/academy" ], [ "types", "Types d'activité", "/app/academy/types" ], [ "experience", "Experience", "/app/academy/experience" ] ],
                 a["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
    assert_equal "/app/academy/sessions/new", a.dig("actions", "add_activity")
  end

  test "le workflow d'une session : à lancer quand son type a des étapes et qu'il n'est pas lancé" do
    @type.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")
    session!("Taille d'hiver", jours: [ Date.current + 10 ])
    row = read["a_venir"].first
    assert_equal "a_lancer", row.dig("workflow", "etat")
  end

  def workflow_of_size!
    @step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                         offset_days: -7, at_time: "09:00", position: 0)
    @action = @step.actions.create!(kind: "email", title: "Infos pratiques", subject: "On se voit",
                                    body: "<p>Bonjour</p>", recipients: %w[participants], send_mode: "review")
  end

  def echeance!(project, title, due:, statut:, cle: "first_day")
    WorkflowRun.create!(project: project, step: @step, action: @action, kind: "email", occurrence_key: cle,
                        due_at: due, status: statut, title: title)
  end

  test "workflow : une session dont le type n'a pas d'étapes n'en annonce aucun, et « Cette semaine » est vide" do
    session!("Sans type", jours: [ Date.current + 10 ], type: nil)
    a = read
    assert_nil a["a_venir"].sole["workflow"]
    assert_equal 0, a.dig("cette_semaine", "total")
  end

  test "workflow : une session lancée montre sa phase, sa prochaine échéance et ce qui attend quelqu'un, et « Cette semaine » les rassemble" do
    workflow_of_size!
    project = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    project.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(project, "Infos pratiques", due: 2.days.ago, statut: "review")
    echeance!(project, "Rappel la veille", due: 3.days.from_now, statut: "planned", cle: "first_day-1")
    echeance!(project, "Bilan", due: 30.days.from_now, statut: "planned", cle: "last_day")

    a = read
    w = a["a_venir"].sole["workflow"]
    assert_equal [ "en_cours", "before", "Avant", 1 ], w.values_at("etat", "phase", "phase_label", "a_traiter")
    assert_equal "Rappel la veille", w.dig("prochaine", "titre")
    assert_equal 2, a.dig("cette_semaine", "total")
    assert_equal [ "Infos pratiques", "Rappel la veille" ], a.dig("cette_semaine", "echeances").map { |e| e["titre"] }
    assert_equal "review", a.dig("cette_semaine", "echeances").first["statut"]
    assert_not_includes a.dig("cette_semaine", "echeances").map { |e| e["titre"] }, "Bilan", "au-delà de sept jours"
  end

  test "workflow : plus rien d'ouvert, il est terminé ; une session annulée sort de « Cette semaine »" do
    workflow_of_size!
    done = session!("Faite", jours: [ Date.current + 10 ])
    done.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(done, "Infos pratiques", due: 1.day.ago, statut: "done")
    cancelled = session!("Annulée", jours: [ Date.current + 12 ])
    cancelled.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(cancelled, "Infos pratiques", due: 1.day.from_now, statut: "planned")
    cancelled.update!(academy_status: "cancelled")

    a = read
    assert_equal "termine", a["a_venir"].sole["workflow"]["etat"]
    assert_equal 0, a.dig("cette_semaine", "total")
    assert_nil a["passees"].sole["workflow"], "annulée : plus de workflow à suivre"
  end

  test "la frise : dix mois à partir de debut, trois mois avant et après, une ligne par type, les congés" do
    start = Date.new(Date.current.year + 1, 1, 1)
    inside = session!("Taille de janvier", jours: [ start + 14 ])
    session!("Greffe d'octobre", jours: [ Date.new(start.year, 10, 20) ], type: @hub.training_types.create!(name: "Greffe"))
    session!("Hors frise", jours: [ Date.new(start.year, 11, 3) ])
    @hub.training_holidays.create!(date: start + 1, label: "Congé d'hiver")

    f = read(debut: start.strftime("%Y-%m"))["frise"]
    assert_equal start.strftime("%Y-%m"), f["debut"]
    assert_equal Date.new(start.year, 10, 31).iso8601, f["fin"]
    assert_equal 10, f["mois"].size
    assert_equal Date.new(start.year - 1, 10, 1).strftime("%Y-%m"), f["previous"]
    assert_equal Date.new(start.year, 4, 1).strftime("%Y-%m"), f["following"]
    assert_equal %w[Taille Greffe], f["lignes"].map { |l| l["nom"] }
    class_session = f["lignes"].first["class_sessions"].first
    assert_equal inside.id, class_session["session_id"]
    assert_equal (start + 14).iso8601, class_session["du"]
    assert_equal "/app/academy/types/#{@type.id}/sessions", f["lignes"].first["url"]
    assert_not(f["lignes"].flat_map { |l| l["class_sessions"] }.any? { |s| s["session"] == "Hors frise" })
    assert_equal [ { "du" => (start + 1).iso8601, "au" => (start + 1).iso8601, "libelle" => "Congé d'hiver" } ], f["conges"]
    assert_equal %w[prepare publish before during after close], f["phases"].map { |p| p["cle"] }
  end

  def timeline_class_sessions(debut: Date.current.strftime("%Y-%m"))
    read(debut: debut)["frise"]["lignes"].flat_map { |l| l["class_sessions"] }
  end

  test "la frise : deux sessions au même lieu à la même heure se signalent l'une l'autre" do
    day = Date.current + 10
    venue = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    size = session!("Taille productive", jours: [ day ])
    registry = session!("Greffe", jours: [ day ])
    [ size, registry ].each { |p| p.update!(training_location: venue) }

    class_sessions = timeline_class_sessions
    assert_equal 2, class_sessions.size
    assert(class_sessions.all? { |x| x["conflicts"].any? })
    assert(class_sessions.any? { |x| x["conflicts"].include?("Même lieu que Greffe") })
    assert(class_sessions.any? { |x| x["conflicts"].include?("Même lieu que Taille productive") })
  end

  test "la frise : un·e formateur·rice dans deux sessions le même jour se signale ; un congé reste sur la frise sans conflit" do
    day = Date.current + 10
    christophe = @hub.contacts.create!(first_name: "Christophe", last_name: "Formateur", kind: "person")
    session!("Taille productive", jours: [ day ]).update!(facilitator_ids: [ christophe.id ])
    session!("Greffe", jours: [ day ]).update!(facilitator_ids: [ christophe.id ])
    TrainingHoliday.create_period!(hub: @hub, starts_on: day, label: "Pont")

    f = read(debut: Date.current.strftime("%Y-%m"))["frise"]
    conflicts = f["lignes"].flat_map { |l| l["class_sessions"] }.flat_map { |x| x["conflicts"] }
    assert(conflicts.any? { |c| c.start_with?("Même formateur·rice : #{christophe.display_name}") }, conflicts.inspect)
    assert(conflicts.none? { |c| c.start_with?("Congés scolaires") }, conflicts.inspect)
    assert_includes f["conges"].map { |c| c["libelle"] }, "Pont"
  end

  test "la frise : sans lieu ni formateur·rice partagé, aucun conflit ; un mois sans séance est vide" do
    day = Date.current + 10
    session!("Taille productive", jours: [ day ])
    session!("Greffe", jours: [ day ])
    TrainingHoliday.create_period!(hub: @hub, starts_on: day + 20, ends_on: day + 25, label: "Vacances")

    f = read(debut: Date.current.strftime("%Y-%m"))["frise"]
    assert_equal 2, f["lignes"].flat_map { |l| l["class_sessions"] }.size
    assert(f["lignes"].flat_map { |l| l["class_sessions"] }.all? { |x| x["conflicts"].empty? })
    assert_equal [ "Vacances" ], f["conges"].map { |c| c["libelle"] }
    assert_empty read(debut: ((Date.current + 10) >> 12).strftime("%Y-%m"))["frise"]["lignes"]
  end

  test "la frise : une séance porte de quoi remplir l'infobulle (session, lieu, animateur·rices, inscrit·es sur places, heures)" do
    day = Date.current + 10
    venue = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    christophe = @hub.contacts.create!(first_name: "Christophe", last_name: "Formateur", kind: "person")
    size = session!("Taille productive", jours: [ day ], places: 12)
    size.update!(training_location: venue, facilitator_ids: [ christophe.id ])
    register!(size, "registered")

    class_session = timeline_class_sessions.sole
    assert_equal "Taille productive", class_session["session"]
    assert_equal "Ferme d'Ahinvaux", class_session["lieu"]
    assert_equal [ christophe.display_name ], class_session["animateurs"]
    assert_equal [ 1, 12 ], class_session.values_at("inscrits", "capacity")
    assert_equal 8.hours, Time.zone.parse(class_session["fin"]) - Time.zone.parse(class_session["debut"]), "les heures de début et de fin"
  end

  test "un mois illisible vaut le mois courant, comme en v1" do
    assert_equal Date.current.strftime("%Y-%m"), read(debut: "pas-un-mois")["frise"]["debut"]
    assert_equal Date.current.strftime("%Y-%m"), read["frise"]["debut"]
  end

  test "une séance annulée ou d'une session annulée sort de la frise" do
    session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    assert_empty read["frise"]["lignes"]
  end

  # ISC-1038 (#1161) : une SÉANCE annulée (l'événement lui-même) sort de la frise, et revient au rétablissement ;
  # lever l'annulation d'une activité fait réapparaître ses séances, sans purge ni intervention.
  test "la frise : une séance annulée sort et revient au rétablissement ; lever l'annulation d'une activité rend ses séances" do
    live = session!("Taille des fruitiers", jours: [ Date.current + 10 ])
    class_session = Recording.find_by!(bucket: live, recordable_type: "ScheduleEntry")
    class_session.recordable.cancel!(@me)
    assert_empty read["frise"]["lignes"]
    class_session.recordable.reinstate!(@me)
    assert_equal [ "Taille des fruitiers" ], timeline_class_sessions.map { |x| x["session"] }

    cancelled = session!("Cursus annulé", jours: [ Date.current + 4 ], statut: "cancelled")
    assert_not_includes timeline_class_sessions.map { |x| x["session"] }, "Cursus annulé"
    cancelled.update!(academy_status: "confirmed")
    assert_includes timeline_class_sessions.map { |x| x["session"] }, "Cursus annulé", "on filtre, on ne supprime pas"
  end

  test "une session sans son outil Formation mène au projet, pas à une page qui n'existe pas" do
    orphaned = session!("Atelier sans outil", jours: [ Date.current + 10 ])
    assert_equal "/app/projects/#{orphaned.id}", read["a_venir"].first["url"]
  end

  test "sans le grant academio dans ce hub : 403, rien ne sort" do
    session!("Taille d'hiver", jours: [ Date.current + 10 ])
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @me, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @me }
    get "/api/v1/my/academy/activities"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_not_includes response.body, "Taille d'hiver"
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    get "/api/v1/my/academy/activities", headers: auth_for(@me, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/activities", headers: auth_for(@me, %w[projecto academio])
    assert_response :success
  end

  test "isolation : rien d'un autre hub, ni dans la liste ni dans la frise" do
    Membership.find_or_create_by!(user: @me, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @me, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @me }
    Current.set(user: @me, hub: hubs(:catalunya)) { session!("Poda catalana", jours: [ Date.current + 10 ], hub: hubs(:catalunya)) }
    session!("Taille d'hiver", jours: [ Date.current + 12 ])

    a = read
    assert_equal [ "Taille d'hiver" ], a["a_venir"].map { |s| s["nom"] }
    assert_not_includes response.body, "Poda catalana"
  end

  test "une activité de démonstration se voit dans la liste (elle ne se compte pas au Remplissage)" do
    session!("DÉMO Cursus", jours: [ Date.current + 10 ]).update!(demo: true)
    session!("Cursus 2026-2027", jours: [ Date.current + 20 ])
    assert_equal [ "DÉMO Cursus", "Cursus 2026-2027" ], read["a_venir"].map { |s| s["nom"] }
  end

  test "une session fermée dont je ne suis pas membre n'est pas dans la liste (simple membre du hub)" do
    session!("Session fermée", jours: [ Date.current + 10 ], membre: false)
    memberships(:one_wallonie).update_column(:role, "member")
    a = read
    assert_empty a["a_venir"]
    assert_empty a["frise"]["lignes"], "ni ses séances dans la frise (Recording.visible_to)"
  end
  test "cette semaine : un email à relire porte son état, un run prévu en retard n'en porte pas (comme la v1)" do
    step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                        offset_days: -7, at_time: "09:00", position: 0)
    action = step.actions.create!(kind: "email", title: "Infos pratiques", subject: "On se voit",
                                  body: "<p>Bonjour</p>", recipients: %w[participants], send_mode: "review")
    project = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    project.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    WorkflowRun.create!(project: project, step: step, action: action, kind: "email", occurrence_key: "a",
                        due_at: 2.days.ago, status: "review", title: "À relire")
    WorkflowRun.create!(project: project, step: step, action: action, kind: "email", occurrence_key: "b",
                        due_at: 1.day.ago, status: "planned", title: "Prévu")

    due_dates = read.dig("cette_semaine", "echeances").index_by { |e| e["titre"] }
    assert_equal "review", due_dates["À relire"]["statut"]
    assert_equal I18n.t("academio.workflow.session.statuses.review"), due_dates["À relire"]["status_label"]
    assert_nil due_dates["Prévu"]["status_label"]
    assert due_dates["Prévu"]["en_retard"]
  end

  test "une session avec son outil Formation mène à sa page v2, dans la liste et dans la frise" do
    project = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    list = project.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    a = read
    assert_equal "/app/academy/sessions/#{list.id}/overview", a["a_venir"].first["url"]
    assert_equal "/app/academy/sessions/#{list.id}/overview", a["frise"]["lignes"].first["class_sessions"].first["url"]
  end
end
