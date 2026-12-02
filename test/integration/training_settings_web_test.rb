require "test_helper"

# ISC-837/838 (epic #1013, phase 1) — « RÉGLAGES DE LA FORMATION », l'écran qui a
# absorbé l'administratif de la fiche Academio : type & lieu, statut, tarifs,
# places, mode d'inscription, drapeaux, animateurs, accès My Semisto, checklist,
# album, bilan, et l'application du gabarit du type.
#
# Deux choses se prouvent ici, et elles comptent autant l'une que l'autre :
#   • l'écran RENDRE tout ce que la fiche portait (testids conservés) et ÉCRIRE ;
#   • l'accès est l'APPARTENANCE AU PROJET — un membre SANS le grant `academio`
#     fait tout ; un non-membre d'un `invite_only` et un autre hub reçoivent 404.
class TrainingSettingsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # AUCUN InterfaceGrant : c'est tout le propos d'ISC-838. Le grant `academio`
    # n'ouvre plus que la lentille ; l'outil du projet s'ouvre par l'appartenance.
    # Les animateurs sont des CONTACTS de l'annuaire Academy (2026-10-07).
    @formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice", email: "iris@example.org")
    @formatrice.ranger_dans_academy!
    @type = @hub.training_types.create!(name: "Stage", trainer_ids: [ @formatrice.id ])
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
  end

  test "l'écran de réglages expose les champs riches + le bouton d'application du gabarit" do
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "[data-testid=activity-classification]"
    assert_select "[data-testid=activity-details]"
    assert_select "[data-testid=field-price]"
    assert_select "[data-testid=field-status]"
    assert_select "[data-testid=field-checklist]"
    assert_select "[data-testid=facilitators-field]"
    assert_select "[data-testid=apply-template]" # type présent
  end

  test "enregistre les détails riches (statut, tarifs en euros→cents, hébergement, checklist)" do
    patch project_training_path(@activity), params: { project: {
      academy_status: "confirmed", price_euros: "120,50", deposit_euros: "30", vat_rate: "6",
      max_participants: 12, registration_mode: "invite", requires_accommodation: "1",
      facilitator_ids: [ @formatrice.id ], checklist: "Réserver\nEnvoyer le programme",
      coordinator_note: "Prévoir le café."
    } }
    assert_redirected_to edit_project_training_path(@activity)

    @activity.reload
    assert_equal "confirmed", @activity.academy_status
    # Le prix de base EST le premier tarif — posé s'il manquait, avec l'intitulé par défaut.
    base = @activity.base_tariff
    assert_equal [ "Participation", 12050, 3000 ], [ base.label, base.price_cents, base.deposit_cents ]
    assert_equal BigDecimal("6"), @activity.vat_rate
    assert_equal 12, @activity.max_participants
    assert @activity.requires_accommodation
    assert_equal [ @formatrice.id ], @activity.facilitator_ids
    assert_equal [ "Réserver", "Envoyer le programme" ], @activity.checklist.map { |i| i[:label] }
    assert_equal "Prévoir le café.", @activity.coordinator_note
  end

  test "« Animateurs » propose les contacts de l'annuaire Academy, pas les utilisateurs" do
    hors_annuaire = @hub.contacts.create!(kind: "person", first_name: "Hors", last_name: "Annuaire")
    get edit_project_training_path(@activity)

    assert_select "[data-testid=facilitators-field]" do |champ|
      html = champ.to_s
      assert_includes html, @formatrice.display_name
      assert_not_includes html, hors_annuaire.display_name
      assert_not_includes html, @user.email_address
    end
  end

  test "un animateur déjà choisi hors de l'annuaire reste visible" do
    hors_annuaire = @hub.contacts.create!(kind: "person", first_name: "Ancien", last_name: "Animateur")
    @activity.update!(facilitator_ids: [ hors_annuaire.id ])
    get edit_project_training_path(@activity)

    assert_select "[data-testid=facilitators-field]" do |champ|
      assert_includes champ.to_s, hors_annuaire.display_name
    end
  end

  test "un contact d'un autre hub n'est jamais résolu comme animateur" do
    ailleurs = Contact.create!(hub: Hub.where.not(id: @hub.id).first, kind: "person", first_name: "Autre", last_name: "Hub")
    # Une ligne ANCIENNE : le modèle refuse désormais l'id étranger à l'écriture
    # (durcissement), on le pose donc en base pour vérifier la lecture.
    @activity.update_columns(facilitator_ids: [ ailleurs.id, @formatrice.id ])
    assert_equal [ @formatrice ], @activity.facilitators.to_a
  end

  test "pose le type et le lieu (référentiels du hub)" do
    lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    patch project_training_path(@activity), params: { project: { training_location_id: lieu.id } }
    assert_response :redirect
    assert_equal lieu.id, @activity.reload.training_location_id
  end

  test "appliquer le gabarit pré-remplit les animateurs (additif), sans checklist ni tâches" do
    assert_no_difference -> { Todo.count } do
      post apply_template_project_training_path(@activity)
    end
    assert_redirected_to edit_project_training_path(@activity)

    @activity.reload
    # 2026-10-28 — les gabarits de checklist et de tâches du type sont retirés :
    # les tâches d'une session viennent de son workflow.
    assert_empty @activity.checklist
    assert_equal [ @formatrice.id ], @activity.facilitator_ids
  end

  test "appliquer le gabarit compose les catégories/packs par défaut (idempotent)" do
    @type.update!(
      default_categories: [ { label: "Adulte", price_cents: 12000, deposit_cents: 3000, max_spots: 12 } ],
      default_packs: [ { name: "Week-end", price_cents: 24000, deposit_cents: 6000 } ])

    assert_difference -> { ParticipantCategory.count } => 1, -> { TrainingPack.count } => 1 do
      post apply_template_project_training_path(@activity)
    end
    list = @activity.tools.find_by(kind: "participant_list").root_recording
    cat = list.children.where(recordable_type: "ParticipantCategory").first.recordable
    assert_equal 12000, cat.price_cents
    assert_equal 3000, cat.deposit_cents
    assert_equal 12, cat.quota

    # Rejeu : aucun doublon.
    assert_no_difference -> { ParticipantCategory.count } do
      post apply_template_project_training_path(@activity)
    end
  end

  # 2026-11-03 (Michael) — « Publiée » s'ajoute aux statuts d'une activité.
  test "le statut « Publiée » se choisit et s'enregistre" do
    get edit_project_training_path(@activity)
    assert_select "select[name='project[academy_status]'] option[value=published]", text: "Publiée"

    patch project_training_path(@activity), params: { project: { academy_status: "published" } }
    assert_response :redirect
    assert_equal "published", @activity.reload.academy_status
    # Statut éditorial : le parcours reste celui d'une activité planifiée.
    assert_equal @activity.dup.tap { |a| a.academy_status = "planned" }.academy_stage, @activity.academy_stage
  end

  test "statut invalide refusé" do
    patch project_training_path(@activity), params: { project: { academy_status: "n_importe_quoi" } }
    assert_response :redirect
    assert_not_equal "n_importe_quoi", @activity.reload.academy_status
  end

  # Mandat Michael 2026-07-10 — section « Accès My Semisto » : ajout/retrait de contacts.
  test "l'écran expose le champ d'accès My Semisto" do
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "[data-testid=access-contacts-field]"
  end

  test "enregistre puis retire les contacts d'accès My Semisto" do
    orga = @hub.contacts.create!(kind: "person", first_name: "Orga", last_name: "Nisateur", email: "orga@example.org")
    forma = @hub.contacts.create!(kind: "person", first_name: "Forma", last_name: "Teur", email: "forma@example.org")

    patch project_training_path(@activity), params: { project: { access_contact_ids: [ orga.id, forma.id ] } }
    assert_response :redirect
    assert_equal [ orga.id, forma.id ].sort, @activity.reload.access_contact_ids.sort

    # Retrait : on renvoie une liste vide → plus aucun accès accordé.
    patch project_training_path(@activity), params: { project: { access_contact_ids: [ "" ] } }
    assert_response :redirect
    assert_equal [], @activity.reload.access_contact_ids
  end

  # ── ISC-838 — l'accès est l'appartenance au projet ─────────────────────────
  test "un membre du projet SANS grant academio lit et écrit les réglages" do
    membre = users(:two)
    @activity.project_memberships.create!(user: membre)
    assert_not InterfaceGrant.exists?(user: membre, interface: "academio"),
               "le test perdrait son sens si le grant était là"

    sign_in_as membre
    post switch_hub_path(@hub)

    get edit_project_training_path(@activity)
    assert_response :success

    patch project_training_path(@activity), params: { project: { academy_status: "done" } }
    assert_response :redirect
    assert_equal "done", @activity.reload.academy_status

    post apply_template_project_training_path(@activity)
    assert_response :redirect
  end

  test "un non-membre d'une formation invite_only reçoit 404, en lecture comme en écriture" do
    assert_equal "invite_only", @activity.access
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    get edit_project_training_path(@activity)
    assert_response :not_found

    patch project_training_path(@activity), params: { project: { academy_status: "done" } }
    assert_response :not_found

    post apply_template_project_training_path(@activity)
    assert_response :not_found
    assert_not_equal "done", @activity.reload.academy_status
  end

  test "isolation de hub : une formation d'un autre hub est introuvable" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign.project_memberships.create!(user: @user)

    get edit_project_training_path(foreign)
    assert_response :not_found

    patch project_training_path(foreign), params: { project: { academy_status: "done" } }
    assert_response :not_found
  end

  # ── LE PRIX DE LA FORMATION (2026-10-07) — un prix de base, des packs. ─────────

  test "le prix des Réglages corrige le tarif EXISTANT, sans en créer un second" do
    list = @activity.participant_list_root(creator: @user)
    cat = ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "470", price_euros: "470" }).recordable

    patch project_training_path(@activity), params: { project: { price_euros: "980", deposit_euros: "300", price_label: "Participation" } }

    assert_equal [ cat.id ], list.recordable.categories.map(&:id), "le prix est un tarif, pas un tarif de plus"
    assert_equal [ "Participation", 98_000, 30_000 ], [ cat.reload.label, cat.price_cents, cat.deposit_cents ]
  end

  test "n'invente pas de tarif à 0 € pour une formation gratuite" do
    patch project_training_path(@activity), params: { project: { price_euros: "", deposit_euros: "", price_label: "", academy_status: "confirmed" } }

    assert_nil @activity.reload.base_tariff
    assert_equal "confirmed", @activity.academy_status
  end

  test "un intitulé vide garde l'intitulé du tarif" do
    list = @activity.participant_list_root(creator: @user)
    cat = ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "Cursus complet", price_euros: "3600" }).recordable

    patch project_training_path(@activity), params: { project: { price_euros: "3500", price_label: "" } }

    assert_equal [ "Cursus complet", 350_000 ], [ cat.reload.label, cat.price_cents ]
  end

  test "l'écran montre le prix de base pré-rempli et les autres tarifs à part" do
    list = @activity.participant_list_root(creator: @user)
    ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "Adulte", price_euros: "120", deposit_euros: "30" })
    enfant = ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "Enfant", price_euros: "60" }).recordable

    get edit_project_training_path(@activity)

    assert_select "[data-testid=activity-price] input[name='project[price_euros]'][value=?]", "120.0"
    assert_select "[data-testid=activity-price] input[name='project[deposit_euros]'][value=?]", "30.0"
    assert_select "[data-testid=activity-price] input[name='project[price_label]'][value=?]", "Adulte"
    assert_select "[data-testid=other-tariffs] [data-testid=category-#{enfant.id}]"
    assert_select "[data-testid=activity-details] input[name='project[price_euros]']", count: 0
  end
end
