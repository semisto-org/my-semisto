require "test_helper"

# v2 : l'accueil « Activités » de l'Academy (`GET /api/v1/my/academy/activities`),
# pour l'écran React `/app/academy`. Les mêmes lectures que l'écran v1
# `/academio/activities`, la même garde (le grant `academio` dans le hub
# courant), et rien d'un autre hub.
class ApiMyAcademyActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  # `jours` : Date, ou { jour:, lieu:, point: } (lieu libre de la séance, point de rendez-vous).
  def session!(nom, jours: [], statut: "planned", hub: @hub, membre: true, type: @type, places: nil)
    createur = @moi
    projet = Project.create!(hub: hub, name: nom, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: createur, access: "invite_only", training_type: (hub == @hub ? type : nil),
                             max_participants: places.to_i)
    projet.project_memberships.create!(user: @moi) if membre
    projet.project_memberships.create!(user: @autre) unless membre
    unless jours.empty?
      calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: createur).root_recording
      jours.each do |spec|
        jour, lieu, point = spec.is_a?(Hash) ? [ spec.fetch(:jour), spec[:lieu], spec[:point] ] : [ spec, nil, nil ]
        Recording.compose!(bucket: projet, creator: createur, parent: calendrier,
                           recordable: ScheduleEntry.new(starts_at: jour.to_time.change(hour: 9), ends_at: jour.to_time.change(hour: 17),
                                                         location: lieu, meeting_point: point),
                           title: "Séance")
      end
    end
    projet
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def inscrire!(projet, statut)
    liste = projet.tools.find_by(kind: "participant_list")&.root_recording ||
            projet.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    contact = projet.hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
    Recording.compose!(bucket: projet, creator: @moi, parent: liste,
                       recordable: Participant.new(contact: contact, status: statut, source: "manual"), title: "Alice")
  end

  def lire(params = {})
    get "/api/v1/my/academy/activities", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_activities")
  end

  test "échéanciers en retard : ceux des sessions que je vois, avec le montant et les relances ; rien d'une session invisible ni d'une inscription annulée" do
    mienne = session!("Focus d'automne", jours: [ Date.current + 30 ])
    cachee = session!("Session d'une autre équipe", jours: [ Date.current + 30 ], membre: false)
    plan_pour = lambda do |rec|
      travel_to(Date.current - 40) { PaymentPlan.define!(rec.recordable, [ { amount_cents: 30_000, due_on: Date.current + 10 }, { amount_cents: 50_000, due_on: Date.current + 60 } ]) }
    end
    en_retard = inscrire!(mienne, "registered")
    plan_pour.(en_retard)
    annulee = inscrire!(mienne, "cancelled")
    plan_pour.(annulee)
    plan_pour.(inscrire!(cachee, "registered"))
    memberships(:one_wallonie).update_column(:role, "member")

    retards = lire.fetch("echeances_en_retard")
    assert_equal [ en_retard.id ], retards.map { |r| r["id"] }
    ligne = retards.first
    assert_equal "Focus d'automne", ligne["session"]
    assert_match %r{\A/app/academy/sessions/\d+\?collect=#{en_retard.id}\z}, ligne["url"]
    assert_equal 30_000, ligne.dig("retard", "en_retard_cents")
    assert_equal 30, ligne.dig("retard", "jours")
    assert_equal 0, ligne.dig("retard", "relances")
    assert_equal Date.current.iso8601, ligne.dig("retard", "prochaine_relance")
  end

  test "les sessions : à venir par date, passées (faites ou annulées) repliées à part, inscrits et places" do
    tard = session!("Greffe d'avril", jours: [ Date.current + 60 ], places: 12)
    tot = session!("Taille d'hiver", jours: [ Date.current + 10, Date.current + 11 ])
    faite = session!("Taille d'automne", jours: [ Date.current - 40 ], statut: "done")
    annulee = session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    sans = session!("Sans séance")
    inscrire!(tard, "registered")
    inscrire!(tard, "confirmed")
    inscrire!(tard, "cancelled")

    a = lire
    assert_equal [ tot.id, tard.id, sans.id ], a["a_venir"].map { |s| s["id"] }, "triées par séance ; sans séance, en dernier (valeur nil)"
    assert_nil a["a_venir"].last["du"], "« date à fixer » : pas de date"
    assert_equal [ annulee.id, faite.id ].sort, a["passees"].map { |s| s["id"] }.sort
    greffe = a["a_venir"].find { |s| s["id"] == tard.id }
    assert_equal 2, greffe["inscrits"], "inscrit·es = registered + confirmed, comme le Remplissage"
    assert_equal 12, greffe["capacite"]
    assert_equal({ "id" => @type.id, "nom" => "Taille" }, greffe["type"])
    assert_equal "#EF4444", greffe["couleur"]
    assert_equal (Date.current + 60).iso8601, greffe["du"]
    hiver = a["a_venir"].first
    assert_equal [ (Date.current + 10).iso8601, (Date.current + 11).iso8601 ], [ hiver["du"], hiver["au"] ]
    assert_nil hiver["capacite"], "ni places ni quotas : illimité"
    assert a["passees"].find { |s| s["id"] == annulee.id }["annulee"]
    assert_match %r{\A/}, greffe["url"]
  end

  test "les sessions : plusieurs lieux de séances distincts, joints ; le lieu du projet en repli" do
    sources = @hub.training_locations.create!(name: "Les 4 Sources")
    multi = session!("Cursus deux lieux", jours: [
      { jour: Date.current + 20, lieu: "Les 4 Sources" },
      { jour: Date.current + 21, lieu: "Jardins d'ici" },
      { jour: Date.current + 22, lieu: "Les 4 Sources" }
    ])
    repli = session!("Repli projet", jours: [ Date.current + 30 ])
    repli.update!(training_location: sources)
    meme = session!("Même lieu trois fois", jours: [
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

    a = lire
    assert_equal "Les 4 Sources · Jardins d'ici", a["a_venir"].find { |s| s["id"] == multi.id }["lieu"]
    assert_equal "Les 4 Sources", a["a_venir"].find { |s| s["id"] == repli.id }["lieu"]
    assert_equal "Erpent", a["a_venir"].find { |s| s["id"] == meme.id }["lieu"]
    assert_equal "En visio", a["a_venir"].find { |s| s["id"] == visio.id }["lieu"]
    assert_equal "9h, Maison du verger · 9h, Les 4 Sources", a["a_venir"].find { |s| s["id"] == rendezvous.id }["lieu"]
    assert_equal "Erpent", a["a_venir"].find { |s| s["id"] == prime.id }["lieu"], "un lieu saisi prime sur le point de rendez-vous"

    bulles = seances_de_la_frise.select { |s| s["session"] == "Deux rendez-vous" }
    assert_equal [ "9h, Maison du verger", "9h, Les 4 Sources" ], bulles.map { |s| s["lieu"] }
  end

  test "les onglets de la lentille : Activités mène à la v2, le reste à la v1" do
    a = lire
    assert_equal %w[activities tasks contacts ideas reporting documents settings], a["onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy", a["onglets"].first["url"]
    assert_equal "Activités", a["onglets"].first["libelle"]
    assert_equal "/app/academy/settings/promo-codes", a["onglets"].find { |o| o["cle"] == "settings" }["url"]
    assert_equal [ [ "activities", "Prochainement", "/app/academy" ], [ "types", "Types d'activité", "/app/academy/types" ], [ "experience", "Experience", "/app/academy/experience" ] ],
                 a["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
    assert_equal "/app/academy/sessions/new", a.dig("actions", "ajouter_activite")
  end

  test "le workflow d'une session : à lancer quand son type a des étapes et qu'il n'est pas lancé" do
    @type.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")
    session!("Taille d'hiver", jours: [ Date.current + 10 ])
    ligne = lire["a_venir"].first
    assert_equal "a_lancer", ligne.dig("workflow", "etat")
  end

  def workflow_de_taille!
    @step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                         offset_days: -7, at_time: "09:00", position: 0)
    @action = @step.actions.create!(kind: "email", title: "Infos pratiques", subject: "On se voit",
                                    body: "<p>Bonjour</p>", recipients: %w[participants], send_mode: "review")
  end

  def echeance!(projet, titre, due:, statut:, cle: "first_day")
    WorkflowRun.create!(project: projet, step: @step, action: @action, kind: "email", occurrence_key: cle,
                        due_at: due, status: statut, title: titre)
  end

  test "workflow : une session dont le type n'a pas d'étapes n'en annonce aucun, et « Cette semaine » est vide" do
    session!("Sans type", jours: [ Date.current + 10 ], type: nil)
    a = lire
    assert_nil a["a_venir"].sole["workflow"]
    assert_equal 0, a.dig("cette_semaine", "total")
  end

  test "workflow : une session lancée montre sa phase, sa prochaine échéance et ce qui attend quelqu'un, et « Cette semaine » les rassemble" do
    workflow_de_taille!
    projet = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    projet.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(projet, "Infos pratiques", due: 2.days.ago, statut: "review")
    echeance!(projet, "Rappel la veille", due: 3.days.from_now, statut: "planned", cle: "first_day-1")
    echeance!(projet, "Bilan", due: 30.days.from_now, statut: "planned", cle: "last_day")

    a = lire
    w = a["a_venir"].sole["workflow"]
    assert_equal [ "en_cours", "before", "Avant", 1 ], w.values_at("etat", "phase", "phase_libelle", "a_traiter")
    assert_equal "Rappel la veille", w.dig("prochaine", "titre")
    assert_equal 2, a.dig("cette_semaine", "total")
    assert_equal [ "Infos pratiques", "Rappel la veille" ], a.dig("cette_semaine", "echeances").map { |e| e["titre"] }
    assert_equal "review", a.dig("cette_semaine", "echeances").first["statut"]
    assert_not_includes a.dig("cette_semaine", "echeances").map { |e| e["titre"] }, "Bilan", "au-delà de sept jours"
  end

  test "workflow : plus rien d'ouvert, il est terminé ; une session annulée sort de « Cette semaine »" do
    workflow_de_taille!
    faite = session!("Faite", jours: [ Date.current + 10 ])
    faite.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(faite, "Infos pratiques", due: 1.day.ago, statut: "done")
    annulee = session!("Annulée", jours: [ Date.current + 12 ])
    annulee.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    echeance!(annulee, "Infos pratiques", due: 1.day.from_now, statut: "planned")
    annulee.update!(academy_status: "cancelled")

    a = lire
    assert_equal "termine", a["a_venir"].sole["workflow"]["etat"]
    assert_equal 0, a.dig("cette_semaine", "total")
    assert_nil a["passees"].sole["workflow"], "annulée : plus de workflow à suivre"
  end

  test "la frise : dix mois à partir de debut, trois mois avant et après, une ligne par type, les congés" do
    debut = Date.new(Date.current.year + 1, 1, 1)
    dedans = session!("Taille de janvier", jours: [ debut + 14 ])
    session!("Greffe d'octobre", jours: [ Date.new(debut.year, 10, 20) ], type: @hub.training_types.create!(name: "Greffe"))
    session!("Hors frise", jours: [ Date.new(debut.year, 11, 3) ])
    @hub.training_holidays.create!(date: debut + 1, label: "Congé d'hiver")

    f = lire(debut: debut.strftime("%Y-%m"))["frise"]
    assert_equal debut.strftime("%Y-%m"), f["debut"]
    assert_equal Date.new(debut.year, 10, 31).iso8601, f["fin"]
    assert_equal 10, f["mois"].size
    assert_equal Date.new(debut.year - 1, 10, 1).strftime("%Y-%m"), f["precedent"]
    assert_equal Date.new(debut.year, 4, 1).strftime("%Y-%m"), f["suivant"]
    assert_equal %w[Taille Greffe], f["lignes"].map { |l| l["nom"] }
    seance = f["lignes"].first["seances"].first
    assert_equal dedans.id, seance["session_id"]
    assert_equal (debut + 14).iso8601, seance["du"]
    assert_equal "/app/academy/types/#{@type.id}/sessions", f["lignes"].first["url"]
    assert_not(f["lignes"].flat_map { |l| l["seances"] }.any? { |s| s["session"] == "Hors frise" })
    assert_equal [ { "du" => (debut + 1).iso8601, "au" => (debut + 1).iso8601, "libelle" => "Congé d'hiver" } ], f["conges"]
    assert_equal %w[prepare publish before during after close], f["phases"].map { |p| p["cle"] }
  end

  def seances_de_la_frise(debut: Date.current.strftime("%Y-%m"))
    lire(debut: debut)["frise"]["lignes"].flat_map { |l| l["seances"] }
  end

  test "la frise : deux sessions au même lieu à la même heure se signalent l'une l'autre" do
    jour = Date.current + 10
    lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    taille = session!("Taille productive", jours: [ jour ])
    greffe = session!("Greffe", jours: [ jour ])
    [ taille, greffe ].each { |p| p.update!(training_location: lieu) }

    seances = seances_de_la_frise
    assert_equal 2, seances.size
    assert(seances.all? { |x| x["conflits"].any? })
    assert(seances.any? { |x| x["conflits"].include?("Même lieu que Greffe") })
    assert(seances.any? { |x| x["conflits"].include?("Même lieu que Taille productive") })
  end

  test "la frise : un·e formateur·rice dans deux sessions le même jour se signale ; un congé reste sur la frise sans conflit" do
    jour = Date.current + 10
    christophe = @hub.contacts.create!(first_name: "Christophe", last_name: "Formateur", kind: "person")
    session!("Taille productive", jours: [ jour ]).update!(facilitator_ids: [ christophe.id ])
    session!("Greffe", jours: [ jour ]).update!(facilitator_ids: [ christophe.id ])
    TrainingHoliday.create_period!(hub: @hub, starts_on: jour, label: "Pont")

    f = lire(debut: Date.current.strftime("%Y-%m"))["frise"]
    conflits = f["lignes"].flat_map { |l| l["seances"] }.flat_map { |x| x["conflits"] }
    assert(conflits.any? { |c| c.start_with?("Même formateur·rice : #{christophe.display_name}") }, conflits.inspect)
    assert(conflits.none? { |c| c.start_with?("Congés scolaires") }, conflits.inspect)
    assert_includes f["conges"].map { |c| c["libelle"] }, "Pont"
  end

  test "la frise : sans lieu ni formateur·rice partagé, aucun conflit ; un mois sans séance est vide" do
    jour = Date.current + 10
    session!("Taille productive", jours: [ jour ])
    session!("Greffe", jours: [ jour ])
    TrainingHoliday.create_period!(hub: @hub, starts_on: jour + 20, ends_on: jour + 25, label: "Vacances")

    f = lire(debut: Date.current.strftime("%Y-%m"))["frise"]
    assert_equal 2, f["lignes"].flat_map { |l| l["seances"] }.size
    assert(f["lignes"].flat_map { |l| l["seances"] }.all? { |x| x["conflits"].empty? })
    assert_equal [ "Vacances" ], f["conges"].map { |c| c["libelle"] }
    assert_empty lire(debut: ((Date.current + 10) >> 12).strftime("%Y-%m"))["frise"]["lignes"]
  end

  test "la frise : une séance porte de quoi remplir l'infobulle (session, lieu, animateur·rices, inscrit·es sur places, heures)" do
    jour = Date.current + 10
    lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    christophe = @hub.contacts.create!(first_name: "Christophe", last_name: "Formateur", kind: "person")
    taille = session!("Taille productive", jours: [ jour ], places: 12)
    taille.update!(training_location: lieu, facilitator_ids: [ christophe.id ])
    inscrire!(taille, "registered")

    seance = seances_de_la_frise.sole
    assert_equal "Taille productive", seance["session"]
    assert_equal "Ferme d'Ahinvaux", seance["lieu"]
    assert_equal [ christophe.display_name ], seance["animateurs"]
    assert_equal [ 1, 12 ], seance.values_at("inscrits", "capacite")
    assert_equal 8.hours, Time.zone.parse(seance["fin"]) - Time.zone.parse(seance["debut"]), "les heures de début et de fin"
  end

  test "un mois illisible vaut le mois courant, comme en v1" do
    assert_equal Date.current.strftime("%Y-%m"), lire(debut: "pas-un-mois")["frise"]["debut"]
    assert_equal Date.current.strftime("%Y-%m"), lire["frise"]["debut"]
  end

  test "une séance annulée ou d'une session annulée sort de la frise" do
    session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    assert_empty lire["frise"]["lignes"]
  end

  # ISC-1038 (#1161) : une SÉANCE annulée (l'événement lui-même) sort de la frise, et revient au rétablissement ;
  # lever l'annulation d'une activité fait réapparaître ses séances, sans purge ni intervention.
  test "la frise : une séance annulée sort et revient au rétablissement ; lever l'annulation d'une activité rend ses séances" do
    vivante = session!("Taille des fruitiers", jours: [ Date.current + 10 ])
    seance = Recording.find_by!(bucket: vivante, recordable_type: "ScheduleEntry")
    seance.recordable.cancel!(@moi)
    assert_empty lire["frise"]["lignes"]
    seance.recordable.reinstate!(@moi)
    assert_equal [ "Taille des fruitiers" ], seances_de_la_frise.map { |x| x["session"] }

    annulee = session!("Cursus annulé", jours: [ Date.current + 4 ], statut: "cancelled")
    assert_not_includes seances_de_la_frise.map { |x| x["session"] }, "Cursus annulé"
    annulee.update!(academy_status: "confirmed")
    assert_includes seances_de_la_frise.map { |x| x["session"] }, "Cursus annulé", "on filtre, on ne supprime pas"
  end

  test "une session sans son outil Formation mène au projet, pas à une page qui n'existe pas" do
    orpheline = session!("Atelier sans outil", jours: [ Date.current + 10 ])
    assert_equal "/app/projects/#{orpheline.id}", lire["a_venir"].first["url"]
  end

  test "sans le grant academio dans ce hub : 403, rien ne sort" do
    session!("Taille d'hiver", jours: [ Date.current + 10 ])
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    get "/api/v1/my/academy/activities"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_not_includes response.body, "Taille d'hiver"
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    get "/api/v1/my/academy/activities", headers: auth_for(@moi, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/activities", headers: auth_for(@moi, %w[projecto academio])
    assert_response :success
  end

  test "isolation : rien d'un autre hub, ni dans la liste ni dans la frise" do
    Membership.find_or_create_by!(user: @moi, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    Current.set(user: @moi, hub: hubs(:catalunya)) { session!("Poda catalana", jours: [ Date.current + 10 ], hub: hubs(:catalunya)) }
    session!("Taille d'hiver", jours: [ Date.current + 12 ])

    a = lire
    assert_equal [ "Taille d'hiver" ], a["a_venir"].map { |s| s["nom"] }
    assert_not_includes response.body, "Poda catalana"
  end

  test "une activité de démonstration se voit dans la liste (elle ne se compte pas au Remplissage)" do
    session!("DÉMO Cursus", jours: [ Date.current + 10 ]).update!(demo: true)
    session!("Cursus 2026-2027", jours: [ Date.current + 20 ])
    assert_equal [ "DÉMO Cursus", "Cursus 2026-2027" ], lire["a_venir"].map { |s| s["nom"] }
  end

  test "une session fermée dont je ne suis pas membre n'est pas dans la liste (simple membre du hub)" do
    session!("Session fermée", jours: [ Date.current + 10 ], membre: false)
    memberships(:one_wallonie).update_column(:role, "member")
    a = lire
    assert_empty a["a_venir"]
    assert_empty a["frise"]["lignes"], "ni ses séances dans la frise (Recording.visible_to)"
  end
  test "cette semaine : un email à relire porte son état, un run prévu en retard n'en porte pas (comme la v1)" do
    step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                        offset_days: -7, at_time: "09:00", position: 0)
    action = step.actions.create!(kind: "email", title: "Infos pratiques", subject: "On se voit",
                                  body: "<p>Bonjour</p>", recipients: %w[participants], send_mode: "review")
    projet = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    projet.update!(academy_status: "confirmed", workflow_started_at: Time.current)
    WorkflowRun.create!(project: projet, step: step, action: action, kind: "email", occurrence_key: "a",
                        due_at: 2.days.ago, status: "review", title: "À relire")
    WorkflowRun.create!(project: projet, step: step, action: action, kind: "email", occurrence_key: "b",
                        due_at: 1.day.ago, status: "planned", title: "Prévu")

    echeances = lire.dig("cette_semaine", "echeances").index_by { |e| e["titre"] }
    assert_equal "review", echeances["À relire"]["statut"]
    assert_equal I18n.t("academio.workflow.session.statuses.review"), echeances["À relire"]["statut_libelle"]
    assert_nil echeances["Prévu"]["statut_libelle"]
    assert echeances["Prévu"]["en_retard"]
  end

  test "une session avec son outil Formation mène à sa page v2, dans la liste et dans la frise" do
    projet = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    liste = projet.install_tool!(kind: "participant_list", name: "Formation", creator: @moi).root_recording
    a = lire
    assert_equal "/app/academy/sessions/#{liste.id}/overview", a["a_venir"].first["url"]
    assert_equal "/app/academy/sessions/#{liste.id}/overview", a["frise"]["lignes"].first["seances"].first["url"]
  end
end
