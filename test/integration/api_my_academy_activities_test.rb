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

  def session!(nom, jours: [], statut: "planned", hub: @hub, membre: true, type: @type, places: nil)
    createur = @moi
    projet = Project.create!(hub: hub, name: nom, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: createur, access: "invite_only", training_type: (hub == @hub ? type : nil),
                             max_participants: places.to_i)
    projet.project_memberships.create!(user: @moi) if membre
    projet.project_memberships.create!(user: @autre) unless membre
    unless jours.empty?
      calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: createur).root_recording
      jours.each do |jour|
        Recording.compose!(bucket: projet, creator: createur, parent: calendrier,
                           recordable: ScheduleEntry.new(starts_at: jour.to_time.change(hour: 9), ends_at: jour.to_time.change(hour: 17)),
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

  test "les sessions : à venir par date, passées (faites ou annulées) repliées à part, inscrits et places" do
    tard = session!("Greffe d'avril", jours: [ Date.current + 60 ], places: 12)
    tot = session!("Taille d'hiver", jours: [ Date.current + 10, Date.current + 11 ])
    faite = session!("Taille d'automne", jours: [ Date.current - 40 ], statut: "done")
    annulee = session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    inscrire!(tard, "registered")
    inscrire!(tard, "confirmed")
    inscrire!(tard, "cancelled")

    a = lire
    assert_equal [ tot.id, tard.id ], a["a_venir"].map { |s| s["id"] }
    assert_equal [ annulee.id, faite.id ].sort, a["passees"].map { |s| s["id"] }.sort
    greffe = a["a_venir"].last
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

  test "les onglets de la lentille : Activités mène à la v2, le reste à la v1" do
    a = lire
    assert_equal %w[activities tasks contacts ideas reporting documents settings], a["onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy", a["onglets"].first["url"]
    assert_equal "Activités", a["onglets"].first["libelle"]
    assert_equal [ [ "activities", "Activités", "/app/academy" ], [ "types", "Types d'activité", "/app/academy/types" ], [ "experience", "Experience", "/app/academy/experience" ] ],
                 a["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
    assert_equal "/app/academy/nouvelle", a.dig("actions", "ajouter_activite")
  end

  test "le workflow d'une session : à lancer quand son type a des étapes et qu'il n'est pas lancé" do
    @type.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")
    session!("Taille d'hiver", jours: [ Date.current + 10 ])
    ligne = lire["a_venir"].first
    assert_equal "a_lancer", ligne.dig("workflow", "etat")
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

  test "un mois illisible vaut le mois courant, comme en v1" do
    assert_equal Date.current.strftime("%Y-%m"), lire(debut: "pas-un-mois")["frise"]["debut"]
    assert_equal Date.current.strftime("%Y-%m"), lire["frise"]["debut"]
  end

  test "une séance annulée ou d'une session annulée sort de la frise" do
    session!("Visite annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    assert_empty lire["frise"]["lignes"]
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
    assert_equal "/app/academy/sessions/#{liste.id}", a["a_venir"].first["url"]
    assert_equal "/app/academy/sessions/#{liste.id}", a["frise"]["lignes"].first["seances"].first["url"]
  end
end
