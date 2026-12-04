require "test_helper"

# Parité interface ↔ API (2026-10-05) — domaine « academy ».
#
# Chaque geste d'écriture de l'interface Academy a son endpoint, et chaque
# endpoint appelle la MÊME méthode de modèle que l'écran : on vérifie ici
# l'effet en base (le geste a eu lieu) et le refus (la garde de l'écran tient
# aussi par jeton).
#
# Deux gardes, celles de l'écran :
#   • référentiels du hub (`/academio/*`) — grant `academio` ;
#   • outil « Formation » d'un projet — scope `projecto` + appartenance au
#     projet ; un membre du hub qui ne fait que LIRE le projet reçoit 403
#     `read_only_project`, jamais un effet.
class ApiPariteAcademyTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)     # admin de wallonie
    @member = users(:two)   # simple membre de wallonie, PAS membre de l'activité
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "academio") { |g| g.granted_by = @user }
    @auth = auth_for(@user, %w[projecto academio])
    @member_auth = auth_for(@member, %w[projecto])

    @formatrice = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Formatrice")
    @type = @hub.training_types.create!(name: "Stage", trainer_ids: [ @formatrice.id ])
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user,
                                training_type: @type, access: "invite_only")
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @category_rec = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                                       recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12_000, deposit_cents: 3_000),
                                       title: "Adulte")
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Martin", email: "alice@example.com")
    @participant_rec = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                                          recordable: Participant.new(contact: contact, participant_category: @category_rec.recordable,
                                                                      status: "registered", source: "manual"),
                                          title: "Alice")
    @participant = @participant_rec.recordable
  end

  # ── Référentiels du hub (scope academio) ─────────────────────────────────

  test "types : créer, corriger, supprimer — et sans grant academio, 403" do
    post "/api/v1/academio/types", params: { name: "Cursus long", color: "#22C55E", website_url: "https://www.semisto.org/cursus" }, headers: @auth
    assert_response :created
    type = @hub.training_types.find_by!(name: "Cursus long")
    assert_equal "https://www.semisto.org/cursus", type.website_url
    assert_not JSON.parse(response.body)["type"].key?("checklist_template"), "les gabarits retirés ne sortent plus de l'API"

    patch "/api/v1/academio/types/#{type.id}", params: { description: "Deux ans" }, headers: @auth
    assert_response :success
    assert_equal "Deux ans", type.reload.description

    patch "/api/v1/academio/types/#{type.id}", params: { notes: "<p>Notes <em>internes</em></p>" }, headers: @auth
    assert_response :success
    assert_includes JSON.parse(response.body).dig("type", "notes"), "<em>internes</em>"

    delete "/api/v1/academio/types/#{type.id}", headers: @auth
    assert_response :no_content
    assert_not TrainingType.exists?(type.id)

    post "/api/v1/academio/types", params: { name: "Interdit" }, headers: @member_auth
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_not @hub.training_types.exists?(name: "Interdit")
  end

  test "workflow d'un type : remplir, lire, ajouter une étape, la corriger, la supprimer — sans grant academio, 403" do
    post "/api/v1/academio/types/#{@type.id}/workflow/seed", headers: @auth
    assert_response :success
    steps = JSON.parse(response.body).dig("workflow", "steps")
    assert_equal WorkflowTemplate::DEFAULT.size, steps.size
    assert(steps.any? { |s| s["actions"].any? { |a| a["kind"] == "email" && a["body"].include?("{prenom}") } })

    post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: @auth, as: :json, params: {
      title: "Rappel J-1", phase: "before", anchor: "each_block", offset_days: -1, at_time: "17:00",
      actions: [ { kind: "email", title: "Rappel", recipients: [ "participants" ], subject: "À demain à {lieu}", body: "<p>Bonjour {prenom}</p>" } ]
    }
    assert_response :created
    step = JSON.parse(response.body)["step"]
    assert_equal -1, step["offset_days"]
    action_id = step.dig("actions", 0, "id")

    patch "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step['id']}", headers: @auth, as: :json, params: {
      actions: [ { id: action_id, subject: "À demain à {lieux}" } ]
    }
    assert_response :success
    assert_equal [ "lieux" ], JSON.parse(response.body).dig("step", "actions", 0, "unknown_variables")

    post "/api/v1/academio/types/#{@type.id}/workflow/steps", headers: @auth, as: :json, params: {
      title: "Sans objet", phase: "after", actions: [ { kind: "email", title: "Vide", recipients: [] } ]
    }
    assert_response :unprocessable_entity

    delete "/api/v1/academio/types/#{@type.id}/workflow/steps/#{step['id']}", headers: @auth
    assert_response :no_content
    assert_not WorkflowStep.exists?(step["id"])

    get "/api/v1/academio/types/#{@type.id}/workflow", headers: @member_auth
    assert_response :forbidden
  end

  test "workflow d'une session : lire, lancer, publier (prérequis), décaler, passer — lecteur seul 403" do
    step = @type.workflow_steps.create!(title: "Infos", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    step.actions.create!(kind: "task", title: "Préparer le matériel")

    get "/api/v1/participant_lists/#{@list.id}/workflow", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_nil body["started_at"]
    assert_empty body["runs"]
    assert_equal false, body.dig("checks", "location")

    post "/api/v1/participant_lists/#{@list.id}/workflow/start", headers: @auth
    assert_response :success
    run = JSON.parse(response.body)["runs"].sole
    assert_equal "planned", run["status"]
    assert_nil run["due_at"], "pas de séance, pas de date"

    post "/api/v1/participant_lists/#{@list.id}/workflow/publish", headers: @auth
    assert_response :unprocessable_content
    assert_includes JSON.parse(response.body).dig("error", "missing"), "location"

    post "/api/v1/participant_lists/#{@list.id}/workflow/runs/#{run['id']}/skip", headers: @auth
    assert_equal "skipped", JSON.parse(response.body).dig("run", "status")
    post "/api/v1/participant_lists/#{@list.id}/workflow/runs/#{run['id']}/restore", headers: @auth
    assert_equal "planned", JSON.parse(response.body).dig("run", "status")
    patch "/api/v1/participant_lists/#{@list.id}/workflow/runs/#{run['id']}/shift", params: { days: 0 }, headers: @auth
    assert_response :unprocessable_content

    post "/api/v1/participant_lists/#{@list.id}/workflow/start", headers: @member_auth
    assert_includes [ 403, 404 ], response.status
  end

  test "lieux : créer, corriger, supprimer (les activités sont détachées) ; un lieu d'un autre hub est introuvable" do
    post "/api/v1/academio/locations", params: { name: "Les 4 Sources", capacity: 20 }, headers: @auth
    assert_response :created
    location = @hub.training_locations.find_by!(name: "Les 4 Sources")
    @activity.update!(training_location: location)

    patch "/api/v1/academio/locations/#{location.id}", params: { address: "Rue du Bois 1" }, headers: @auth
    assert_equal "Rue du Bois 1", location.reload.address

    delete "/api/v1/academio/locations/#{location.id}", headers: @auth
    assert_response :no_content
    assert_nil @activity.reload.training_location_id

    ailleurs = TrainingLocation.create!(hub: hubs(:catalunya), name: "Barcelona")
    patch "/api/v1/academio/locations/#{ailleurs.id}", params: { name: "Volé" }, headers: @auth
    assert_response :not_found
    assert_equal "Barcelona", ailleurs.reload.name
  end

  test "congés : une PÉRIODE se pose et se retire entière ; une plage à l'envers est refusée" do
    post "/api/v1/academio/holidays", params: { starts_on: "2026-12-24", ends_on: "2026-12-26", label: "Noël" }, headers: @auth
    assert_response :created
    assert_equal 3, JSON.parse(response.body)["created_count"]
    assert_equal 3, @hub.training_holidays.where(label: "Noël").count

    get "/api/v1/academio/holidays", headers: @auth
    period = JSON.parse(response.body)["periods"].sole
    assert_equal [ "2026-12-24", "2026-12-26", "Noël" ], period.values_at("starts_on", "ends_on", "label")

    milieu = @hub.training_holidays.find_by!(date: Date.new(2026, 12, 25))
    delete "/api/v1/academio/holidays/#{milieu.id}", headers: @auth
    assert_response :success
    assert_equal 3, JSON.parse(response.body)["deleted_count"]
    assert_equal 0, @hub.training_holidays.count

    post "/api/v1/academio/holidays", params: { starts_on: "2026-12-26", ends_on: "2026-12-24" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "invalid_range", JSON.parse(response.body).dig("error", "code")
    assert_equal 0, @hub.training_holidays.count
  end

  test "Experience : cocher le type, ouvrir une date, la lister, la fermer, la supprimer ; un type qui porte des dates ne se supprime pas" do
    patch "/api/v1/academio/types/#{@type.id}", params: { experience: true }, headers: @auth
    assert_response :success
    assert @type.reload.experience?

    post "/api/v1/academio/experience_slots", headers: @auth,
         params: { training_type_id: @type.id, date: "2027-03-13", start_time: "09:30", end_time: "15:30", theme: "Greffe" }
    assert_response :created
    slot = @hub.experience_slots.find(JSON.parse(response.body).dig("experience_slot", "id"))
    assert_equal "2026-12-13", JSON.parse(response.body).dig("experience_slot", "proposals_deadline")

    get "/api/v1/academio/experience_slots", params: { year: 2027 }, headers: @auth
    assert_equal [ "Greffe" ], JSON.parse(response.body)["experience_slots"].map { |s| s["theme"] }

    patch "/api/v1/academio/experience_slots/#{slot.id}", params: { status: "closed" }, headers: @auth
    assert_equal "closed", slot.reload.status

    # Les deuxièmes samedis de 2027, d'un geste (mars a déjà sa date).
    travel_to Time.zone.local(2026, 10, 12, 10) do
      post "/api/v1/academio/experience_slots/second_saturdays", params: { year: 2027 }, headers: @auth
    end
    assert_response :created
    dates = JSON.parse(response.body)["experience_slots"].map { |s| s["date"] }
    assert_equal 10, dates.size
    assert_includes dates, "2027-02-13"
    assert_not_includes dates, "2027-03-13"

    delete "/api/v1/academio/types/#{@type.id}", headers: @auth
    assert_response :conflict
    assert_equal "training_type_has_experience_slots", JSON.parse(response.body).dig("error", "code")

    delete "/api/v1/academio/experience_slots/#{slot.id}", headers: @auth
    assert_response :no_content

    post "/api/v1/academio/experience_slots", headers: @member_auth,
         params: { training_type_id: @type.id, date: "2027-04-10", start_time: "10:00", end_time: "14:00" }
    assert_response :forbidden
  end

  test "Experience, étape 2 : convention, formateur invité, proposition retenue par jeton" do
    travel_to Time.zone.local(2026, 10, 7, 10) do
      @type.update!(experience: true)
      slot = @hub.experience_slots.create!(training_type: @type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")

      post "/api/v1/academio/experience_agreements", params: { body: "Article 1." }, headers: @auth
      assert_response :created
      agreement = ExperienceAgreement.current_for(@hub)
      get "/api/v1/academio/experience_agreements", headers: @auth
      assert_equal [ 1 ], JSON.parse(response.body)["experience_agreements"].map { |a| a["version"] }

      post "/api/v1/academio/experience_trainers", params: { first_name: "Julien", email: "julien@example.com" }, headers: @auth
      assert_response :created
      body = JSON.parse(response.body)["experience_trainer"]
      trainer = @hub.experience_trainers.find(body["id"])
      assert_equal false, body["asbl_member"]
      assert_includes body["link"], trainer.token

      assert_enqueued_emails 1 do
        post "/api/v1/academio/experience_trainers/#{trainer.id}/send_invitation", headers: @auth
      end
      old = trainer.token
      post "/api/v1/academio/experience_trainers/#{trainer.id}/regenerate_link", headers: @auth
      assert_not_equal old, trainer.reload.token

      proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffe", summary: "Greffer.",
                                               min_participants: 6, max_participants: 12, price_euros: "60",
                                               billing_name: "Julien", billing_number: "BE01")
      proposal.accept_agreement!(agreement)
      proposal.save!

      get "/api/v1/academio/experience_proposals", params: { experience_slot_id: slot.id }, headers: @auth
      assert_equal [ "Greffe" ], JSON.parse(response.body)["experience_proposals"].map { |p| p["title"] }

      # L'adhésion ASBL ne bloque plus (2026-10-12).
      post "/api/v1/academio/experience_proposals/#{proposal.id}/select", headers: @auth
      assert_response :success
      assert_equal "selected", proposal.reload.status
      assert_equal proposal.project_id, slot.reload.project_id

      post "/api/v1/academio/experience_proposals/#{proposal.id}/decline", headers: @auth
      assert_response :conflict

      # Convention v2 : la coordination règle le minimum, puis décide d'annuler.
      patch "/api/v1/academio/experience_proposals/#{proposal.id}", params: { min_participants: 4 }, headers: @auth
      assert_response :success
      assert_equal 4, JSON.parse(response.body).dig("experience_proposal", "min_participants")
      post "/api/v1/academio/experience_proposals/#{proposal.id}/cancel", headers: @auth
      assert_response :success
      assert JSON.parse(response.body).dig("experience_proposal", "cancelled_at")
      assert proposal.reload.project.academy_cancelled?
      post "/api/v1/academio/experience_proposals/#{proposal.id}/cancel", headers: @auth
      assert_response :conflict
      assert_equal "proposal_not_cancellable", JSON.parse(response.body).dig("error", "code")

      get "/api/v1/academio/experience_trainers", headers: @member_auth
      assert_response :forbidden
    end
  end

  test "Experience, étape 7 : publier une répartition datée, la lister ; trois parts qui ne font pas 100 sont refusées" do
    garden = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "circle", creator: @user)
    post "/api/v1/academio/experience_share_rules", headers: @auth,
         params: { effective_from: "2027-01-01", trainer_percent: 70, pole_percent: 20, project_percent: 10, pot_project_id: garden.id }
    assert_response :created
    assert_equal "Jardins d'ici", JSON.parse(response.body).dig("experience_share_rule", "pot_project")

    post "/api/v1/academio/experience_share_rules", headers: @auth,
         params: { effective_from: "2027-07-01", trainer_percent: 70, pole_percent: 20, project_percent: 20 }
    assert_response :unprocessable_entity

    get "/api/v1/academio/experience_share_rules", headers: @auth
    assert_equal [ 70 ], JSON.parse(response.body)["experience_share_rules"].map { |r| r["trainer_percent"] }
  end

  test "codes promo : créer au prix final, lister, désactiver ; un code utilisé ne se supprime pas" do
    activity = Project.create!(hub: @hub, name: "Focus", kind: "academy", creator: @user)
    post "/api/v1/academio/promo_codes", headers: @auth,
         params: { code: "focus790", discount_kind: "price", amount_euros: "790", activity_ids: [ activity.id ] }
    assert_response :created
    code = @hub.promo_codes.find_by!(code: "FOCUS790")
    assert_equal 79_000, code.amount_cents
    assert_equal [ activity.id ], code.activity_ids

    get "/api/v1/academio/promo_codes", headers: @auth
    assert_equal [ "FOCUS790" ], JSON.parse(response.body)["promo_codes"].map { |c| c["code"] }

    patch "/api/v1/academio/promo_codes/#{code.id}", params: { active: false }, headers: @auth
    assert_response :success
    assert_not code.reload.active?

    post "/api/v1/academio/promo_codes", params: { code: "FOCUS790", discount_kind: "percent", percent_off: 10 }, headers: @auth
    assert_response :unprocessable_content

    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    Recording.compose!(bucket: activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", promo_code: code, discount_cents: 1_000))
    delete "/api/v1/academio/promo_codes/#{code.id}", headers: @auth
    assert_response :conflict
    assert_equal "promo_code_in_use", JSON.parse(response.body).dig("error", "code")
  end

  test "idées : noter, corriger, lister, retirer" do
    post "/api/v1/academio/ideas", params: { title: "Greffe", tags: "arbres, printemps" }, headers: @auth
    assert_response :created
    idea = @hub.idea_notes.find_by!(title: "Greffe")
    assert_equal %w[arbres printemps], idea.tags

    patch "/api/v1/academio/ideas/#{idea.id}", params: { content: "Un samedi en mars" }, headers: @auth
    assert_equal "Un samedi en mars", idea.reload.content

    get "/api/v1/academio/ideas", headers: @auth
    assert_equal [ "Greffe" ], JSON.parse(response.body)["ideas"].map { |i| i["title"] }

    # 2026-10-07 — mêmes recherche et filtres que l'écran.
    @hub.idea_notes.create!(title: "Taille", category: "Stage")
    get "/api/v1/academio/ideas", params: { q: "MARS" }, headers: @auth
    assert_equal [ "Greffe" ], JSON.parse(response.body)["ideas"].map { |i| i["title"] }
    get "/api/v1/academio/ideas", params: { tag: "printemps" }, headers: @auth
    assert_equal [ "Greffe" ], JSON.parse(response.body)["ideas"].map { |i| i["title"] }
    get "/api/v1/academio/ideas", params: { category: "stage" }, headers: @auth
    assert_equal [ "Taille" ], JSON.parse(response.body)["ideas"].map { |i| i["title"] }

    delete "/api/v1/academio/ideas/#{idea.id}", headers: @auth
    assert_response :no_content
    assert_not IdeaNote.exists?(idea.id)
  end

  test "idée promue : elle DEVIENT une activité du catalogue, et quitte le carnet" do
    idea = @hub.idea_notes.create!(title: "Taille en vert", content: "Juin")

    assert_no_difference -> { Project.where(kind: "academy").count } do
      post "/api/v1/academio/ideas/#{idea.id}/promote", headers: @auth
    end
    assert_response :created
    activity = TrainingType.find(JSON.parse(response.body).dig("activity_type", "id"))
    assert_equal [ "Taille en vert", @hub.id ], [ activity.name, activity.hub_id ]
    assert_not IdeaNote.exists?(idea.id)

    doublon = @hub.idea_notes.create!(title: "Taille en vert")
    post "/api/v1/academio/ideas/#{doublon.id}/promote", headers: @auth
    assert_response :unprocessable_entity
    assert IdeaNote.exists?(doublon.id)

    autre = @hub.idea_notes.create!(title: "Sans grant")
    post "/api/v1/academio/ideas/#{autre.id}/promote", headers: @member_auth
    assert_response :forbidden
    assert IdeaNote.exists?(autre.id)
  end

  # ── L'outil Formation (scope projecto, appartenance au projet) ───────────

  test "tarif : posé avec son ACOMPTE en euros, corrigé sans effacer ce qui n'est pas envoyé" do
    post "/api/v1/participant_lists/#{@list.id}/participant_categories",
         params: { label: "Réduit", price_euros: "80", deposit_euros: "20,50", quota: "5" }, headers: @auth
    assert_response :created
    rec_id = JSON.parse(response.body).dig("participant_category", "recording_id")
    category = Recording.find(rec_id).recordable
    assert_equal [ "Réduit", 8_000, 2_050, 5 ], [ category.label, category.price_cents, category.deposit_cents, category.quota ]
    assert_equal @list.id, Recording.find(rec_id).parent_id

    patch "/api/v1/participant_categories/#{rec_id}", params: { label: "Réduit (étudiant)" }, headers: @auth
    assert_response :success
    category.reload
    assert_equal "Réduit (étudiant)", category.label
    assert_equal 2_050, category.deposit_cents, "corriger le libellé n'efface jamais l'acompte (#975)"
    assert_equal "Réduit (étudiant)", Recording.find(rec_id).title
  end

  # Une session Academy est fermée aux non-invités (7852414) : un membre du hub
  # qui n'y est pas invité ne la voit pas, et l'API répond 404 comme l'écran.
  test "tarif : un membre du hub non invité à la session reçoit 404" do
    assert_no_difference -> { ParticipantCategory.count } do
      post "/api/v1/participant_lists/#{@list.id}/participant_categories",
           params: { label: "Intrus", price_euros: "1" }, headers: @member_auth
    end
    assert_response :not_found
    assert_equal "not_found", JSON.parse(response.body).dig("error", "code")

    patch "/api/v1/participant_categories/#{@category_rec.id}", params: { price_euros: "1" }, headers: @member_auth
    assert_response :not_found
    assert_equal 12_000, @category_rec.recordable.reload.price_cents
  end

  # Alice est déjà inscrite (setup) : retrouvée par e-mail malgré la casse, elle
  # bute sur l'invariant de spine (#704), qui sort sous SON code.
  test "inscription manuelle : la personne est retrouvée par e-mail (casse ignorée) ; le doublon est nommé" do
    assert_no_difference [ -> { Contact.count }, -> { Participant.count } ] do
      post "/api/v1/participant_lists/#{@list.id}/participants",
           params: { first_name: "Alice", last_name: "Martin", email: "ALICE@example.com" }, headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "participant_already_registered", JSON.parse(response.body).dig("error", "code")
  end

  test "inscription manuelle d'une nouvelle personne : contact créé, participant composé sous la liste" do
    assert_difference -> { Contact.count }, 1 do
      post "/api/v1/participant_lists/#{@list.id}/participants",
           params: { first_name: "Bruno", last_name: "Leroy", email: "Bruno@Example.com",
                     participant_category_id: @category_rec.id }, headers: @auth
    end
    assert_response :created
    recording = Recording.find(JSON.parse(response.body).dig("participant", "recording_id"))
    participant = recording.recordable
    assert_equal @list.id, recording.parent_id
    assert_equal "bruno@example.com", participant.contact.email
    assert_equal @category_rec.recordable, participant.participant_category
    assert_equal [ "registered", "manual" ], [ participant.status, participant.source ]

    post "/api/v1/participant_lists/#{@list.id}/participants",
         params: { first_name: "Eve", email: "eve@example.com" }, headers: @member_auth
    assert_response :not_found
    assert_not Contact.exists?(email: "eve@example.com")
  end

  test "inscription : corriger statut et covoiturage ; le tarif n'est touché que s'il est envoyé" do
    patch "/api/v1/participants/#{@participant_rec.id}", params: { status: "confirmed", carpooling: "offering" }, headers: @auth
    assert_response :success
    @participant.reload
    assert_equal [ "confirmed", "offering" ], [ @participant.status, @participant.carpooling ]
    assert_equal @category_rec.recordable, @participant.participant_category

    patch "/api/v1/participants/#{@participant_rec.id}", params: { participant_category_id: "" }, headers: @auth
    assert_nil @participant.reload.participant_category

    patch "/api/v1/participants/#{@participant_rec.id}", params: { status: "cancelled" }, headers: @member_auth
    assert_response :not_found
    assert_equal "confirmed", @participant.reload.status
  end

  test "coordonnées du contact : corrigées et tracées ; un doublon d'e-mail est refusé et nommé" do
    patch "/api/v1/participants/#{@participant_rec.id}/contact", params: { phone: "0470 00 00 00" }, headers: @auth
    assert_response :success
    assert_equal "0470 00 00 00", @participant.contact.reload.phone

    jumeau = @hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@example.com")
    patch "/api/v1/participants/#{@participant_rec.id}/contact", params: { email: "ZOE@example.com" }, headers: @auth
    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "invalid", body.dig("error", "code")
    assert_equal jumeau.id, body.dig("error", "duplicate_contact_id")
    assert_equal "alice@example.com", @participant.contact.reload.email

    patch "/api/v1/participants/#{@participant_rec.id}/contact", params: { first_name: "Pirate" }, headers: @member_auth
    assert_response :not_found
    assert_equal "Alice", @participant.contact.reload.first_name
  end

  test "paiement du solde : créé pour le dû restant ; rien de dû → 422 nothing_due" do
    assert_difference -> { @participant.payments.count }, 1 do
      post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    end
    assert_response :created
    payment = @participant.payments.last
    assert_equal [ 12_000, "pending", "balance" ], [ payment.amount_cents, payment.status, payment.kind ]

    payment.update!(status: "paid", paid_at: Time.current)
    assert_no_difference -> { Payment.count } do
      post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "nothing_due", JSON.parse(response.body).dig("error", "code")
  end

  test "paiement du solde : jamais deux liens ouverts, ni un lien à côté d'un échéancier" do
    post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    assert_response :created
    assert_no_difference -> { Payment.count } do
      post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "pending_payment_exists", JSON.parse(response.body).dig("error", "code")

    # Un paiement « en attente » posé par POST /payments est un lien de plus : même garde.
    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 5_000 }, headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "pending_payment_exists", JSON.parse(response.body).dig("error", "code")
    # Un encaissement déjà reçu, lui, passe toujours.
    post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 5_000, status: "paid" }, headers: @auth
    assert_response :created

    @participant.payments.where(status: "pending").destroy_all
    PaymentPlan.define!(@participant, [ { amount_cents: 7_000, due_on: Date.current + 30 } ])
    @participant.payments.where(status: "pending").destroy_all
    post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    assert_response :unprocessable_content
    assert_equal "payment_plan_exists", JSON.parse(response.body).dig("error", "code")
  end

  test "annuler un lien ouvert : il ne se paie plus, ne se marque plus payé à la main ; refus nommés" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending", kind: "balance")
    post "/api/v1/payments/#{lien.id}/cancel", headers: @auth
    assert_response :success
    assert_equal "cancelled", lien.reload.status
    assert_not lien.payable?

    post "/api/v1/payments/#{lien.id}/mark_paid", headers: @auth
    assert_response :unprocessable_content
    assert_equal "cancelled_payment", JSON.parse(response.body).dig("error", "code")
    assert_equal "cancelled", lien.reload.status

    post "/api/v1/payments/#{lien.id}/cancel", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_pending", JSON.parse(response.body).dig("error", "code")

    # Annulé, il ne bloque plus un nouveau lien.
    post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @auth
    assert_response :created

    # Le lien d'une échéance se gère dans l'échéancier.
    @participant.payments.where(status: "pending").destroy_all
    plan = PaymentPlan.define!(@participant, [ { amount_cents: 12_000, due_on: Date.current + 30 } ])
    post "/api/v1/payments/#{plan.payment_installments.first.payment_id}/cancel", headers: @auth
    assert_response :unprocessable_content
    assert_equal "installment_payment", JSON.parse(response.body).dig("error", "code")

    # Qui n'est pas invité à la session ne voit pas le paiement.
    post "/api/v1/payments/#{plan.payment_installments.first.payment_id}/cancel", headers: @member_auth
    assert_response :not_found
  end

  test "paiement du solde : refusé à qui n'est pas invité à la session" do
    assert_no_difference -> { Payment.count } do
      post "/api/v1/participants/#{@participant_rec.id}/create_payment", headers: @member_auth
    end
    assert_response :not_found
    assert_equal "not_found", JSON.parse(response.body).dig("error", "code")
  end

  test "lien de paiement : envoyé et journalisé ; sans paiement en attente → 422" do
    post "/api/v1/participants/#{@participant_rec.id}/send_payment_link", headers: @auth
    assert_response :unprocessable_content
    assert_equal "no_pending_payment", JSON.parse(response.body).dig("error", "code")

    payment = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    assert_difference -> { AcademyEmailDelivery.where(participant: @participant, kind: "payment_link", manual: true).count }, 1 do
      assert_enqueued_email_with AcademyMailer, :payment_link, args: [ payment ] do
        post "/api/v1/participants/#{@participant_rec.id}/send_payment_link", headers: @auth
      end
    end
    assert_response :success
    assert_equal "alice@example.com", JSON.parse(response.body)["sent_to"]
  end

  test "lien de paiement : un non-invité n'envoie RIEN (ni e-mail, ni trace)" do
    @participant.payments.create!(amount_cents: 12_000, status: "pending")
    assert_no_enqueued_emails do
      post "/api/v1/participants/#{@participant_rec.id}/send_payment_link", headers: @member_auth
    end
    assert_response :not_found
    assert_equal 0, AcademyEmailDelivery.where(participant: @participant).count
  end

  test "relance d'acompte : envoyée une fois par jour" do
    @participant.payments.create!(amount_cents: 3_000, status: "pending", kind: "deposit")

    assert_enqueued_emails 1 do
      post "/api/v1/participants/#{@participant_rec.id}/remind_deposit", headers: @auth
    end
    assert_response :success
    assert_equal 1, AcademyEmailDelivery.where(participant: @participant, kind: "deposit_reminder").count

    assert_no_enqueued_emails do
      post "/api/v1/participants/#{@participant_rec.id}/remind_deposit", headers: @auth
    end
    assert_response :conflict
    assert_equal "deposit_reminder_already_today", JSON.parse(response.body).dig("error", "code")
  end

  test "relance d'acompte : rien à relancer quand l'acompte est reçu" do
    @participant.payments.create!(amount_cents: 3_000, status: "paid", paid_at: Time.current)
    post "/api/v1/participants/#{@participant_rec.id}/remind_deposit", headers: @auth
    assert_response :unprocessable_content
    assert_equal "nothing_to_remind", JSON.parse(response.body).dig("error", "code")
  end

  test "confirmation renvoyée et tracée ; sans e-mail → 422 no_email" do
    assert_enqueued_email_with AcademyMailer, :registration_confirmation, args: [ @participant ] do
      post "/api/v1/participants/#{@participant_rec.id}/resend_confirmation", headers: @auth
    end
    assert_response :success
    assert_equal 1, AcademyEmailDelivery.where(participant: @participant, kind: "confirmation", manual: true).count

    @participant.contact.update!(email: nil)
    post "/api/v1/participants/#{@participant_rec.id}/resend_confirmation", headers: @auth
    assert_response :unprocessable_content
    assert_equal "no_email", JSON.parse(response.body).dig("error", "code")
  end

  # 2026-10-24 — les emails écrits aux participant·es, et leur rattrapage.
  # Écrire, relancer et rattraper ne partent que de l'écran : un jeton lit, il n'envoie pas.
  test "emails aux participant·es : écrire, lire, rattraper ; le jeton reçoit 403 screen_only, le lecteur seul 403" do
    post "/api/v1/participant_lists/#{@list.id}/messages",
         params: { subject: "Infos pratiques", body: "<p>Bottes et gants.</p>" }, headers: @auth
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    assert_equal 0, @activity.training_messages.count

    ecran = { "Origin" => "http://www.example.com" }
    sign_in_as @user
    post switch_hub_path(@hub)
    post "/api/v1/participant_lists/#{@list.id}/messages",
         params: { subject: "Infos pratiques", body: "<p>Bottes et gants.</p>", recipients_mode: "visible" }, headers: ecran
    assert_response :created
    body = JSON.parse(response.body)["message"]
    assert_equal "visible", body["recipients_mode"]
    assert_equal [ @participant_rec.id ], body["recipients"].map { |r| r["participant_recording_id"] }
    message = TrainingMessage.find(body["id"])
    assert_enqueued_with(job: TrainingMessageDeliveryJob, args: [ message.id ])
    Academio::TrainingMessages.deliver!(message)
    assert message.reload.sent?

    contact = @hub.contacts.create!(kind: "person", first_name: "Bob", last_name: "Retard", email: "bob@example.com")
    bob = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                             recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"), title: "Bob")
    get "/api/v1/participant_lists/#{@list.id}/messages", headers: @auth
    assert_response :success
    index = JSON.parse(response.body)
    assert_equal [ message.id ], index["messages"].map { |m| m["id"] }
    assert_equal [ bob.id ], index["catch_ups"].map { |c| c["participant_recording_id"] }

    post "/api/v1/participants/#{bob.id}/catch_up_messages", headers: @auth
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/participants/#{bob.id}/catch_up_messages", headers: ecran
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["sent_count"]

    get "/api/v1/participant_lists/#{@list.id}/messages/#{message.id}", headers: @auth
    assert_response :success
    assert(JSON.parse(response.body).dig("message", "recipients").any? { |r| r["catch_up"] && r["email"] == "bob@example.com" })

    sign_in_as @member
    post switch_hub_path(@hub)
    post "/api/v1/participant_lists/#{@list.id}/messages", params: { subject: "Non", body: "<p>Non</p>" }, headers: ecran
    assert_includes [ 403, 404 ], response.status
    assert_equal 1, @activity.training_messages.count
  end

  test "échéancier : acompte + solde posés, puis remplacés" do
    post "/api/v1/participants/#{@participant_rec.id}/payment_plan",
         params: { deposit_euros: "30", deposit_due_on: "2026-11-01", balance_euros: "90", balance_due_on: "2026-12-01" },
         headers: @auth
    assert_response :created
    plan = @participant.reload.payment_plan
    assert_equal [ [ "Acompte", 3_000 ], [ "Solde", 9_000 ] ],
                 plan.payment_installments.order(:id).map { |i| [ i.label, i.amount_cents ] }

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan",
         params: { deposit_euros: "50", balance_euros: "70" }, headers: @auth
    assert_equal [ 5_000, 7_000 ], plan.reload.payment_installments.order(:id).map(&:amount_cents)

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan",
         params: { deposit_euros: "1", balance_euros: "1" }, headers: @member_auth
    assert_response :not_found
    assert_equal 12_000, plan.reload.total_cents
  end

  test "échéancier en plusieurs fois : poser, cocher, envoyer, retirer" do
    post "/api/v1/participants/#{@participant_rec.id}/payment_plan",
         params: { installments: [ { amount_cents: 12_000, due_on: "2026-10-20" },
                                   { amount_euros: "400", due_on: "2026-12-05", label: "Décembre" } ] },
         headers: @auth, as: :json
    assert_response :created
    body = JSON.parse(response.body)["payment_plan"]
    assert_equal [ "Acompte", "Décembre" ], body["installments"].map { |i| i["label"] }
    assert_equal [ 12_000, 40_000 ], body["installments"].map { |i| i["remaining_cents"] }
    id = body["installments"].first["id"]

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan/installments/#{id}/mark_paid", headers: @auth
    assert_response :success
    assert_equal "paid", JSON.parse(response.body).dig("payment_plan", "installments", 0, "state")
    post "/api/v1/participants/#{@participant_rec.id}/payment_plan/installments/#{id}/mark_paid", headers: @auth
    assert_response :unprocessable_content

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan/installments/#{id}/unmark_paid", headers: @auth
    assert_response :success

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan/deliver", headers: @auth
    assert_includes [ 200, 422 ], response.status # 422 quand le contact n'a pas d'e-mail

    post "/api/v1/participants/#{@participant_rec.id}/payment_plan/installments/#{id}/mark_paid", headers: @member_auth
    assert_response :not_found

    delete "/api/v1/participants/#{@participant_rec.id}/payment_plan", headers: @auth
    assert_response :no_content
    assert_nil @participant.reload.payment_plan
  end

  test "pack : posé avec son acompte, corrigé avec sa composition, sans effacer l'acompte" do
    post "/api/v1/participant_lists/#{@list.id}/training_packs",
         params: { name: "Duo", price_euros: "200", deposit_euros: "50" }, headers: @auth
    assert_response :created
    rec_id = JSON.parse(response.body).dig("training_pack", "recording_id")
    pack = Recording.find(rec_id).recordable
    assert_equal [ 20_000, 5_000 ], [ pack.price_cents, pack.deposit_cents ]

    patch "/api/v1/participant_lists/#{@list.id}/training_packs/#{rec_id}",
          params: { name: "Duo complice", items: { @category_rec.recordable_id.to_s => "2" } }, headers: @auth
    assert_response :success
    pack.reload
    assert_equal "Duo complice", pack.name
    assert_equal 5_000, pack.deposit_cents
    assert_equal 2, pack.training_pack_items.sole.quantity

    # Une composition qui n'est pas un objet { tarif => quantité entière } : 422, rien ne bouge.
    [ "2", [ "2" ], { @category_rec.recordable_id.to_s => "1,5" }, { "abc" => "1" }, { @category_rec.recordable_id.to_s => [ "1" ] } ].each do |items|
      patch "/api/v1/participant_lists/#{@list.id}/training_packs/#{rec_id}",
            params: { name: "Cassé", items: items }, headers: @auth, as: :json
      assert_response :unprocessable_content, items.inspect
      assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal [ "Duo complice", 2 ], [ pack.reload.name, pack.training_pack_items.sole.quantity ]

    patch "/api/v1/participant_lists/#{@list.id}/training_packs/#{rec_id}", params: { name: "Volé" }, headers: @member_auth
    assert_response :not_found
    assert_equal "Duo complice", pack.reload.name
  end

  test "présences : la cellule bascule présent → absent ; une séance d'une autre activité est introuvable" do
    schedule = Recording.compose!(bucket: @activity, creator: @user, recordable: Schedule.new, title: "Agenda")
    session = Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                                 recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 7, 9)), title: "Séance 1")
    params = { schedule_entry_recording_id: session.id, participant_recording_id: @participant_rec.id }

    post "/api/v1/participant_lists/#{@list.id}/attendance/toggle", params: params, headers: @auth
    assert_response :success
    assert_equal true, Attendance.sole.present
    post "/api/v1/participant_lists/#{@list.id}/attendance/toggle", params: params, headers: @auth
    assert_equal false, Attendance.sole.reload.present

    autre = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @user)
    autre.project_memberships.create!(user: @user)
    autre_agenda = Recording.compose!(bucket: autre, creator: @user, recordable: Schedule.new, title: "Agenda")
    etrangere = Recording.compose!(bucket: autre, creator: @user, parent: autre_agenda,
                                   recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 8, 9)), title: "Ailleurs")
    post "/api/v1/participant_lists/#{@list.id}/attendance/toggle",
         params: { schedule_entry_recording_id: etrangere.id, participant_recording_id: @participant_rec.id }, headers: @auth
    assert_response :not_found
    assert_equal 1, Attendance.count
  end

  test "document : renommé (nom ET titre) ; un nom vide est refusé" do
    doc = Recording.compose!(bucket: @activity, creator: @user,
                             recordable: TrainingDocument.new(name: "plan.pdf", uploaded_by: "team", uploaded_at: Time.current),
                             title: "plan.pdf")
    patch "/api/v1/participant_lists/#{@list.id}/documents/#{doc.id}", params: { name: "Plan d'accès" }, headers: @auth
    assert_response :success
    assert_equal "Plan d'accès", doc.recordable.reload.name
    assert_equal "Plan d'accès", doc.reload.title

    patch "/api/v1/participant_lists/#{@list.id}/documents/#{doc.id}", params: { name: "  " }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "name_required", JSON.parse(response.body).dig("error", "code")

    patch "/api/v1/participant_lists/#{@list.id}/documents/#{doc.id}", params: { name: "Volé" }, headers: @member_auth
    assert_response :not_found
    assert_equal "Plan d'accès", doc.recordable.reload.name
  end

  test "réglages de la formation : écrits par un membre du projet ; 404 pour un non-membre" do
    patch "/api/v1/projects/#{@activity.id}/training",
          params: { academy_status: "confirmed", price_euros: "120,50", max_participants: 12 }, headers: @auth
    assert_response :success
    @activity.reload
    # Le prix de base s'écrit sur le PREMIER tarif de la formation — celui que facture
    # l'inscription publique —, plus sur une colonne du projet que personne ne lisait.
    assert_equal [ "confirmed", 12_050, 12 ], [ @activity.academy_status, @activity.base_tariff.price_cents, @activity.max_participants ]
    assert_equal 12_050, response.parsed_body.dig("training", "price_cents")

    patch "/api/v1/projects/#{@activity.id}/training", params: { academy_status: "cancelled" }, headers: @member_auth
    assert_response :not_found
    assert_equal "confirmed", @activity.reload.academy_status
  end

  test "gabarit appliqué : les formateurs du type sont posés, puis le geste est un no-op" do
    post "/api/v1/projects/#{@activity.id}/training/apply_template", headers: @auth
    assert_response :success
    assert_equal true, JSON.parse(response.body)["applied"]
    assert_equal [ @formatrice.id ], @activity.reload.facilitator_ids

    post "/api/v1/projects/#{@activity.id}/training/apply_template", headers: @auth
    assert_equal false, JSON.parse(response.body)["applied"]

    post "/api/v1/projects/#{@activity.id}/training/apply_template", headers: @member_auth
    assert_response :not_found
  end

  # ── La surface est déclarée ───────────────────────────────────────────────

  test "chaque route de config/routes/api_academy.rb a son entrée OpenAPI, verbe compris" do
    spec = OpenapiGenerator.call["paths"]
    controleurs = %w[api/v1/academio/types api/v1/academio/locations api/v1/academio/holidays api/v1/academio/ideas api/v1/academio/promo_codes
                     api/v1/participant_lists/participant_categories api/v1/participant_lists/participants
                     api/v1/participant_lists/training_packs api/v1/participant_lists/documents
                     api/v1/participant_lists/attendances api/v1/participant_categories api/v1/participants
                     api/v1/participants/contact api/v1/participants/payment_plans
                     api/v1/participants/payment_installments api/v1/projects/trainings]
    manquantes = Rails.application.routes.routes.filter_map do |route|
      next unless controleurs.include?(route.defaults[:controller])

      verbe = route.verb.to_s.downcase
      next if verbe == "put" # alias de patch, décrit sous patch

      chemin = route.path.spec.to_s.delete_prefix("/api/v1").sub("(.:format)", "").gsub(/:(\w+)/, '{\1}')
      "#{verbe.upcase} #{chemin}" unless spec.dig(chemin, verbe)
    end
    assert_empty manquantes, "routes sans entrée OpenAPI"
  end

  private

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "parite-academy", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # 2026-10-22 — les sondages : même porte d'écriture que l'écran (`Poll#apply`).
  test "sondages : créer avec dates et invités, lire le tableau, remplacer les lignes, clôturer, supprimer" do
    post "/api/v1/academio/polls", params: { kind: "dates", title: "Journée de greffe",
                                             items: [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, { date: "2026-11-15" } ],
                                             member_ids: [ members(:two_member).id ] }, headers: @auth, as: :json
    assert_response :created
    body = JSON.parse(response.body)["poll"]
    poll = @hub.polls.find(body["id"])
    assert_equal 2, body["items"].size
    assert_match %r{/poll/#{poll.token}\z}, body["public_url"]
    assert_equal [ { "member_id" => members(:two_member).id, "name" => "Two", "answered" => false } ], body["invited"]

    samedi = poll.items.first
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { samedi.id => "yes" })
    get "/api/v1/academio/polls/#{poll.id}", headers: @auth
    body = JSON.parse(response.body)["poll"]
    assert_equal 1, body.dig("tally", samedi.id.to_s, "yes")
    assert_equal [ samedi.id ], body["best_item_ids"]
    assert_equal "yes", body.dig("responses", 0, "answers", 0, "choice")
    assert body.dig("invited", 0, "answered")

    patch "/api/v1/academio/polls/#{poll.id}", params: { title: "Greffe", items: [ { id: samedi.id, date: "2026-11-14" } ] }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ "Greffe", 1 ], [ poll.reload.title, poll.items.count ]

    patch "/api/v1/academio/polls/#{poll.id}", params: { items: [] }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/academio/polls/#{poll.id}/close", headers: @auth
    assert_equal "closed", JSON.parse(response.body).dig("poll", "status")
    get "/api/v1/academio/polls", headers: @auth
    assert_equal [ [ poll.id, 1 ] ], JSON.parse(response.body)["polls"].map { |p| [ p["id"], p["responses_count"] ] }

    delete "/api/v1/academio/polls/#{poll.id}", headers: @auth
    assert_response :no_content
    assert_not Poll.exists?(poll.id)

    get "/api/v1/academio/polls", headers: @member_auth
    assert_response :forbidden
  end

  test "sondages : des lignes qui ne sont pas des objets sont refusées en 422 items_invalid, sans rien écrire" do
    assert_no_difference -> { Poll.count } do
      [ "texte", [ "2026-11-14" ], [ 1, 2 ] ].each do |items|
        post "/api/v1/academio/polls", params: { kind: "dates", title: "Greffe", items: items }, headers: @auth, as: :json
        assert_response :unprocessable_content, items.inspect
        assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
      end
    end
    post "/api/v1/academio/polls", params: { kind: "questions", title: "Avis", items: [ { label: "Quel thème ?" } ] }, headers: @auth, as: :json
    poll = @hub.polls.find(JSON.parse(response.body).dig("poll", "id"))
    patch "/api/v1/academio/polls/#{poll.id}", params: { title: "Piraté", items: "texte" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
    assert_equal [ "Avis", 1 ], [ poll.reload.title, poll.items.count ]
  end
end
