require "test_helper"

# Durcissement Academy (relectures de sécurité, A1 à A8) : une règle par bloc,
# vérifiée par chaque porte qui l'emprunte.
class AcademioDurcissementTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "academio") { |g| g.granted_by = @user }
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto academio])
    @auth = { "Authorization" => "Bearer #{token.raw_token}" }

    @session = session_avec_tarif!("Taille douce", "Adulte")
    @autre = session_avec_tarif!("Greffe", "Tarif de l'autre session")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org")
    @ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org")
  end

  def session_avec_tarif!(nom, tarif)
    projet = Project.create!(hub: @hub, name: nom, kind: "academy", creator: @user)
    projet.project_memberships.create!(user: @user)
    liste = projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    categorie = Recording.compose!(bucket: projet, creator: @user, parent: liste,
                                   recordable: ParticipantCategory.new(label: tarif, price_cents: 10_000), title: tarif)
    { projet: projet, liste: liste, categorie: categorie }
  end

  # ── 1. Le tarif d'une inscription est un tarif de SA session, dès la création ──

  test "1. compose! sous la liste : le tarif d'une autre session est refusé" do
    assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @session[:projet], creator: @user, parent: @session[:liste], title: "Alice",
                         recordable: Participant.new(contact: @contact, participant_category: @autre[:categorie].recordable,
                                                     status: "registered", source: "manual"))
    end
    ok = Recording.compose!(bucket: @session[:projet], creator: @user, parent: @session[:liste], title: "Alice",
                            recordable: Participant.new(contact: @contact, participant_category: @session[:categorie].recordable,
                                                        status: "registered", source: "manual"))
    assert_equal @session[:categorie].recordable, ok.recordable.participant_category
  end

  test "1. API spine (POST /recordings) : le tarif d'une autre session est refusé" do
    assert_no_difference -> { Participant.count } do
      post "/api/v1/recordings", headers: @auth, as: :json, params: {
        project_id: @session[:projet].id, parent_id: @session[:liste].id, type: "Participant",
        contact_id: @contact.id, participant_category_id: @autre[:categorie].recordable_id
      }
    end
    assert_response :unprocessable_entity

    post "/api/v1/recordings", headers: @auth, as: :json, params: {
      project_id: @session[:projet].id, parent_id: @session[:liste].id, type: "Participant",
      contact_id: @contact.id, participant_category_id: @session[:categorie].recordable_id
    }
    assert_response :created
  end

  test "1. API inscription (POST /registrations) : le tarif d'une autre session est refusé" do
    assert_no_difference -> { Participant.count } do
      post "/api/v1/registrations", headers: @auth, as: :json, params: {
        participant_list_id: @session[:liste].id,
        registration: { first_name: "Inès", last_name: "Exemple", email: "ines@exemple.org", participant_category_id: @autre[:categorie].id }
      }
    end
    assert_response :unprocessable_entity

    post "/api/v1/registrations", headers: @auth, as: :json, params: {
      participant_list_id: @session[:liste].id,
      registration: { first_name: "Inès", last_name: "Exemple", email: "ines@exemple.org", participant_category_id: @session[:categorie].id }
    }
    assert_response :created
  end

  # ── 2. Les formateur·rices sont des contacts du hub ──

  test "2. TrainingType : trainer_ids d'un autre hub refusés à l'écriture, type ancien intact" do
    type = @hub.training_types.new(name: "Stage", trainer_ids: [ @contact.id, @ailleurs.id ])
    assert_not type.valid?
    assert type.errors.of_kind?(:trainer_ids, :other_hub)

    type.trainer_ids = [ @contact.id ]
    assert type.save

    # Un type déjà en base qui garderait un id étranger s'enregistre encore
    # tant qu'on ne touche pas à sa liste.
    type.update_columns(trainer_ids: [ @ailleurs.id ])
    assert type.reload.update(description: "Cinq jours")
  end

  test "2. API types : trainer_ids d'un autre hub, 422 et rien d'écrit" do
    type = @hub.training_types.create!(name: "Stage", trainer_ids: [ @contact.id ])
    patch "/api/v1/academio/types/#{type.id}", headers: @auth, as: :json, params: { trainer_ids: [ @ailleurs.id ] }
    assert_response :unprocessable_entity
    assert_equal [ @contact.id ], type.reload.trainer_ids
  end

  test "2. v1 Nouvelle activité : un animateur d'un autre hub est écarté" do
    type = @hub.training_types.create!(name: "Stage court")
    sign_in_as @user
    post switch_hub_path(@hub)
    post academio_activities_path, params: { session: {
      training_type_id: type.id, name: "Stage court, mars", start_workflow: "0",
      facilitator_ids: [ "", @contact.id, @ailleurs.id, 999_999 ],
      days: [ { date: "2027-03-15", starts: "09:00", ends: "17:00" } ]
    } }
    projet = @hub.projects.order(:id).last
    assert_equal "Stage court, mars", projet.name
    assert_equal [ @contact.id ], projet.facilitator_ids
    seance = projet.schedule_root!(creator: @user).children.active.where(recordable_type: "ScheduleEntry").first.recordable
    assert_equal [ @contact.id ], seance.facilitator_ids
  end

  # ── 3. Nouvelle session : 60 journées au plus, une TVA entre 0 et 100 ──

  test "3. NewSession : nombre de journées plafonné" do
    type = @hub.training_types.create!(name: "Cursus")
    jours = (0...61).map { |i| { "date" => (Date.new(2027, 1, 1) + i).iso8601, "starts" => "09:00", "ends" => "17:00" } }
    form = Academio::NewSession.new(hub: @hub, training_type_id: type.id, name: "Cursus", days: jours)
    assert_not form.valid?
    assert_includes form.errors[:base], I18n.t("academio.session_form.errors.too_many_days", max: 60)

    form.days = jours.first(60)
    assert form.valid?, form.errors.full_messages.inspect
  end

  test "3. NewSession : taux de TVA numérique entre 0 et 100" do
    type = @hub.training_types.create!(name: "Cursus")
    message = I18n.t("academio.session_form.errors.bad_vat_rate")
    { "150" => false, "-1" => false, "abc" => false, "21" => true, "5,5" => true, "0" => true, "" => true }.each do |taux, valide|
      form = Academio::NewSession.new(hub: @hub, training_type_id: type.id, name: "Cursus", vat_rate: taux)
      assert_equal valide, form.valid?, "TVA #{taux.inspect}"
      assert_equal !valide, form.errors[:base].include?(message), "TVA #{taux.inspect}"
    end
  end

  # ── 4. Le HTML riche sort de l'API assaini ──

  PIEGE = %(<p onclick="alert(1)">Bonjour<script>alert(2)</script><img src="x" onerror="alert(3)"><a href="javascript:alert(4)">lien</a> <strong>gras</strong></p>).freeze

  def refute_piege(html)
    %w[<script onclick onerror javascript:].each { |motif| refute_includes html, motif }
    assert_includes html, "<strong>gras</strong>"
  end

  test "4. API types : les notes sortent assainies" do
    type = @hub.training_types.create!(name: "Stage")
    patch "/api/v1/academio/types/#{type.id}", headers: @auth, as: :json, params: { notes: PIEGE }
    assert_response :success
    refute_piege JSON.parse(response.body).dig("type", "notes")

    post "/api/v1/academio/types", headers: @auth, as: :json, params: { name: "Cursus", notes: PIEGE }
    assert_response :created
    refute_piege JSON.parse(response.body).dig("type", "notes")
  end

  test "4. API v2 fiche d'un type (/my/academy/types/:id) : les notes sortent assainies" do
    type = @hub.training_types.create!(name: "Stage", notes: PIEGE)
    get "/api/v1/my/academy/types/#{type.id}", headers: @auth
    assert_response :success
    refute_piege JSON.parse(response.body).values.first["notes"]
  end

  test "4. API workflow : le message d'une action sort assaini" do
    type = @hub.training_types.create!(name: "Stage")
    post "/api/v1/academio/types/#{type.id}/workflow/steps", headers: @auth, as: :json, params: {
      title: "Rappel", phase: "before", anchor: "each_block", offset_days: -1, at_time: "17:00",
      actions: [ { kind: "email", title: "Rappel", recipients: [ "participants" ], subject: "À demain", body: PIEGE } ]
    }
    assert_response :created
    refute_piege JSON.parse(response.body).dig("step", "actions", 0, "body")

    get "/api/v1/academio/types/#{type.id}/workflow", headers: @auth
    assert_response :success
    refute_piege JSON.parse(response.body).dig("workflow", "steps", 0, "actions", 0, "body")
  end

  test "4. API v2 workflow d'un type (/my/academy/types/:id/workflow) : le message sort assaini" do
    type = @hub.training_types.create!(name: "Stage")
    etape = type.workflow_steps.create!(title: "Rappel", phase: "before", anchor: "each_block", offset_days: -1, at_time: "17:00",
                                        actions_attributes: [ { kind: "email", title: "Rappel", recipients: [ "participants" ], subject: "À demain", body: PIEGE } ])
    get "/api/v1/my/academy/types/#{type.id}/workflow", headers: @auth
    assert_response :success
    phase = JSON.parse(response.body)["academy_workflow"]["phases"].find { |p| p["cle"] == etape.phase }
    refute_piege phase["etapes"].first["actions"].first["message"]
  end

  test "8. API v2 fiche d'un contact : le LinkedIn ne sort que s'il est http(s)" do
    Recording.compose!(bucket: @session[:projet], creator: @user, parent: @session[:liste], title: "Alice",
                       recordable: Participant.new(contact: @contact, participant_category: @session[:categorie].recordable,
                                                   status: "registered", source: "manual"))
    @contact.update_columns(linkedin_url: "javascript:alert(1)")
    get "/api/v1/my/academy/contacts/#{@contact.id}", headers: @auth
    assert_response :success
    assert_nil JSON.parse(response.body).dig("academy_contact", "contact", "linkedin")

    @contact.update_columns(linkedin_url: "https://www.linkedin.com/in/alice")
    get "/api/v1/my/academy/contacts/#{@contact.id}", headers: @auth
    assert_equal "https://www.linkedin.com/in/alice", JSON.parse(response.body).dig("academy_contact", "contact", "linkedin")
  end

  # ── 5. v1 rôles du workflow : les quatre rôles, nommément ──

  test "5. v1 rôles : clés inconnues ignorées, formulaire non conforme sans erreur" do
    type = @hub.training_types.create!(name: "Stage")
    sign_in_as @user
    post switch_hub_path(@hub)

    patch roles_academio_type_workflow_path(type), params: { roles: { coordination: users(:two).id, pirate: users(:two).id } }
    assert_redirected_to academio_type_workflow_path(type)
    assert_equal({ "coordination" => users(:two).id }, type.reload.workflow_roles)

    patch roles_academio_type_workflow_path(type), params: { roles: "coordination" }
    assert_redirected_to academio_type_workflow_path(type)
    assert_equal({}, type.reload.workflow_roles)
  end

  # ── 7. Animateur·rices et accès accordés d'une session : contacts du hub ──

  test "7. API PATCH /projects/:id/training : un contact d'un autre hub, 422 et rien d'écrit" do
    projet = @session[:projet]
    %i[facilitator_ids access_contact_ids].each do |champ|
      patch "/api/v1/projects/#{projet.id}/training", headers: @auth, as: :json, params: { champ => [ @contact.id, @ailleurs.id ] }
      assert_response :unprocessable_entity, champ
      assert_empty projet.reload.public_send(champ), champ

      patch "/api/v1/projects/#{projet.id}/training", headers: @auth, as: :json, params: { champ => [ @contact.id ] }
      assert_response :success, champ
      assert_equal [ @contact.id ], projet.reload.public_send(champ), champ
    end
  end

  test "7. v1 réglages de la session : un contact d'un autre hub n'est pas enregistré" do
    sign_in_as @user
    post switch_hub_path(@hub)
    projet = @session[:projet]
    patch project_training_path(projet), params: { project: { access_contact_ids: [ @contact.id, @ailleurs.id ], facilitator_ids: [ @ailleurs.id ] } }
    assert_response :redirect
    assert_empty projet.reload.access_contact_ids
    assert_empty projet.facilitator_ids
  end

  test "7. portail : un contact d'un autre hub resté en base n'ouvre pas l'activité" do
    membre = Member.create!(email: "bruno@exemple.org", name: "Bruno Ailleurs", locale: "fr")
    @ailleurs.update!(member: membre)
    projet = @session[:projet]
    projet.update_columns(access_contact_ids: [ @ailleurs.id ], facilitator_ids: [ @ailleurs.id ])

    acces = MySemisto::AccessibleActivities.for(membre)
    assert_empty acces.send(:granted_access_project_ids)
    assert_not_includes MySemisto::TrainerActivities.for(membre).project_ids, projet.id
    assert_not_includes acces.send(:project_ids), projet.id
    assert_empty projet.access_contacts

    # Le même membre, avec un contact DU hub de la session : l'accès s'ouvre.
    ici = @hub.contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org", member: membre)
    projet.update!(access_contact_ids: [ ici.id ])
    assert_equal [ projet.id ], MySemisto::AccessibleActivities.for(membre).send(:granted_access_project_ids)
  end

  # ── 9. Ids restés d'un contact supprimé : ni blocage, ni recopie ──

  test "9. formateur supprimé : créer une session de son type, appliquer le gabarit" do
    parti = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Parti")
    type = @hub.training_types.create!(name: "Stage", trainer_ids: [ parti.id, @contact.id ])
    parti.destroy!

    form = Academio::NewSession.for_type(@hub, type.reload)
    assert_equal [ @contact.id ], form.facilitator_ids
    form.days = [ { "date" => "2027-03-15", "starts" => "09:00", "ends" => "17:00" } ]
    form.start_workflow = false
    projet = form.save(creator: @user)
    assert projet, form.errors.full_messages.inspect
    assert_equal [ @contact.id ], projet.reload.facilitator_ids

    autre = Project.create!(hub: @hub, name: "Stage bis", kind: "academy", creator: @user, training_type: type)
    autre.apply_template!(creator: @user)
    assert_equal [ @contact.id ], autre.reload.facilitator_ids
  end

  test "9. ajouter un formateur à côté d'un id disparu : accepté ; un id étranger ajouté : refusé" do
    parti = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Parti")
    nouveau = @hub.contacts.create!(kind: "person", first_name: "Nina", last_name: "Nouvelle")
    type = @hub.training_types.create!(name: "Stage", trainer_ids: [ parti.id ])
    projet = @session[:projet]
    projet.update!(facilitator_ids: [ parti.id ], access_contact_ids: [ parti.id ])
    parti.destroy!

    assert type.reload.update(trainer_ids: [ parti.id, nouveau.id ]), type.errors.full_messages.inspect
    assert_not type.update(trainer_ids: [ parti.id, nouveau.id, @ailleurs.id ])
    assert projet.reload.update(facilitator_ids: [ parti.id, nouveau.id ], access_contact_ids: [ parti.id, nouveau.id ])
    assert_not projet.update(facilitator_ids: [ parti.id, nouveau.id, @ailleurs.id ])

    # Les écrans reçoivent la liste filtrée : ce qu'ils renvoient reste valide.
    get "/api/v1/my/academy/types/#{type.id}", headers: @auth
    assert_equal [ nouveau.id ], JSON.parse(response.body).values.first["formateurs"]
    get "/api/v1/my/academy/sessions/#{@session[:liste].id}/reglages", headers: @auth
    assert_response :success
    reglages = JSON.parse(response.body)["academy_session_reglages"]
    champs = reglages.values.find { |v| v.is_a?(Hash) && v.key?("facilitator_ids") }
    assert_equal [ nouveau.id ], champs["facilitator_ids"]
    assert_equal [ nouveau.id ], champs["access_contact_ids"]
  end

  test "9. séance : un animateur d'un autre hub n'a aucun droit, et ne s'ajoute pas" do
    schedule = @session[:projet].schedule_root!(creator: @user)
    assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @session[:projet], creator: @user, parent: schedule, title: "Jour 1",
                         recordable: ScheduleEntry.new(starts_at: 2.days.from_now, ends_at: 2.days.from_now + 2.hours, facilitator_ids: [ @ailleurs.id ]))
    end

    seance = Recording.compose!(bucket: @session[:projet], creator: @user, parent: schedule, title: "Jour 1",
                                recordable: ScheduleEntry.new(starts_at: 2.days.from_now, ends_at: 2.days.from_now + 2.hours, facilitator_ids: [ @contact.id ]))
    seance.recordable.update_columns(facilitator_ids: [ @ailleurs.id ]) # ligne ancienne

    membre = Member.create!(email: "bruno@exemple.org", name: "Bruno Ailleurs", locale: "fr")
    @ailleurs.update!(member: membre)
    assert_not_includes MySemisto::TrainerActivities.for(membre).project_ids, @session[:projet].id
    assert_not_includes MySemisto::AccessibleActivities.for(membre).send(:project_ids), @session[:projet].id
  end
end
