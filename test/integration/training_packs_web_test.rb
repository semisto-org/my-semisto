require "test_helper"

# Phase 6b.2 — les « packs d'inscription » + le reflet du flux d'inscription (participant
# qui prend 1+ packs), côté serveur. Couvre : CRUD pack (recordable composé sous
# la ParticipantList de l'activité), composition pack↔tarifs (items + quantités + économie),
# sélection MULTI-PACKS par un participant (fidèle au legacy), isolation hub stricte.
#
# Passe UX/CDO 2026-07-14 — LES PACKS VIVENT DANS L'ACTIVITÉ (routes nested, plus d'onglet
# ni d'index) : « Packs » était un onglet de la lentille, c'est-à-dire une SECONDE liste de
# toutes les activités — un index dupliqué. Un pack n'a aucun sens hors de son activité.
#
# ISC-837/838 (epic #1013, phase 1) — les packs se lisent et se gèrent depuis la PAGE DE
# L'OUTIL « Formation » du projet, et leur garde est l'appartenance au projet : plus aucun
# grant `academio`.
#
# ISC-842 (phase 2) — leurs ÉCRITURES aussi. Elles partaient encore dans le namespace
# `academio` : un membre du projet écrivait dans une lentille dont il n'a pas forcément le
# grant. Elles sont maintenant nested sous la liste de la formation
# (`/participant_lists/:id/training_packs`), et la liste de l'URL est le parent — plus de
# liste cherchée à la volée, donc plus de « no_list » possible.
class TrainingPacksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # AUCUN grant academio : l'outil « Formation » est gouverné par le projet (ISC-838).

    @activity = build_activity("Cursus jardin-forêt")
    @cat_full = compose_category(@activity, "Plein", price_cents: 25000)
    @cat_red  = compose_category(@activity, "Réduit", price_cents: 15000)
  end

  test "les packs se règlent dans les Réglages de la formation, sous le prix (hub-scopé, sans grant)" do
    create_pack("Pack duo", 35000)
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "[data-testid=activity-packs]"
    assert_select "[data-testid=pack-name]", text: "Pack duo"
  end

  test "l'onglet « Packs » n'existe plus — un pack n'a pas de sens hors de son activité" do
    get participant_list_path(list_of(@activity))
    assert_response :success
    assert_select "[data-testid=academio-tab-packs]", count: 0
  end

  # ISC-842 — les formulaires de la section pointent l'outil, plus la lentille :
  # aucune URL `/academio/` ne subsiste sur la page de l'outil.
  test "les formulaires des packs pointent les routes de l'outil, pas academio" do
    create_pack("Pack duo", 35000)
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "form[action=?]", participant_list_training_packs_path(list_of(@activity))
    assert_no_match %r{action="/academio/}, response.body
  end

  # ISC-842 — un outil `participant_list` posé sur un CERCLE n'a pas de packs de
  # formation : la surface d'écriture n'existe pas pour lui.
  test "les packs n'existent pas pour un participant_list hors formation" do
    cercle = Project.create!(hub: @hub, name: "Cercle jardinage", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    post participant_list_training_packs_path(liste), params: { training_pack: { name: "Pack", price_euros: "10" } }
    assert_response :not_found
  end

  test "créer un pack sous la liste de l'activité (recordable composé)" do
    assert_difference -> { TrainingPack.count }, 1 do
      post participant_list_training_packs_path(list_of(@activity)), params: { training_pack: { name: "Pack duo", price_euros: "350" } }
    end
    assert_redirected_to edit_project_training_path(@activity, anchor: "activity-packs")
    pack = TrainingPack.last
    assert_equal 35000, pack.price_cents
    assert_equal @activity.id, pack.activity.id # scope activité via son Recording
  end

  test "composer un pack (pack↔tarifs + quantités) et calculer l'économie" do
    pack_rec = create_pack("Pack famille", 35000)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: {
      training_pack: { name: "Pack famille", price_euros: "350" },
      items: { @cat_full.recordable.id.to_s => "1", @cat_red.recordable.id.to_s => "2" }
    }
    assert_redirected_to edit_project_training_path(@activity, anchor: "activity-packs")
    pack = pack_rec.reload.recordable
    assert_equal 2, pack.training_pack_items.count
    # individuel = 250 + 2×150 = 550 € ; pack = 350 € ; économie = 200 €.
    assert_equal 55000, pack.individual_total_cents
    assert_equal 20000, pack.savings_cents
  end

  test "retirer un tarif d'un pack via quantité 0" do
    pack_rec = create_pack("Pack", 30000)
    pack = pack_rec.recordable
    pack.training_pack_items.create!(participant_category: @cat_full.recordable, quantity: 1)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: {
      training_pack: { name: "Pack", price_euros: "300" }, items: { @cat_full.recordable.id.to_s => "0" }
    }
    assert_equal 0, pack.reload.training_pack_items.count
  end

  test "un participant sélectionne PLUSIEURS packs à son inscription (fidèle au legacy)" do
    pack_a = create_pack("Pack A", 20000)
    pack_b = create_pack("Pack B", 30000)
    participant = compose_participant(@activity, "Léa", "Martin")

    assert_difference -> { RegistrationPack.count }, 2 do
      post add_selection_participant_list_training_pack_path(list_of(@activity), pack_a), params: { participant_id: participant.id }
      post add_selection_participant_list_training_pack_path(list_of(@activity), pack_b), params: { participant_id: participant.id }
    end
    assert_equal 2, participant.recordable.registration_packs.count
    # Prix figé = prix du pack à la sélection.
    assert_equal [ 20000, 30000 ].sort, participant.recordable.registration_packs.pluck(:price_cents).sort
  end

  test "retirer la sélection d'un pack pour un participant" do
    pack_rec = create_pack("Pack", 20000)
    participant = compose_participant(@activity, "Bob", "Durand")
    rp = participant.recordable.registration_packs.create!(training_pack: pack_rec.recordable)

    assert_difference -> { RegistrationPack.count }, -1 do
      delete remove_selection_participant_list_training_pack_path(list_of(@activity), pack_rec, registration_pack_id: rp.id)
    end
  end

  test "supprimer un pack le met à la corbeille (recordable)" do
    pack_rec = create_pack("Pack éphémère", 10000)
    delete participant_list_training_pack_path(list_of(@activity), pack_rec)
    assert_redirected_to edit_project_training_path(@activity, anchor: "activity-packs")
    assert_equal "trashed", pack_rec.reload.status
  end

  # ISC-838 — la garde n'est plus le grant mais l'appartenance au PROJET.
  #
  # #1170 (2026-09-11) — ET LE VERDICT DE LA LECTURE CHANGE. « Il n'y aurait pas
  # de projet secret dans Terranova » : la page de l'outil se LIT par tout membre
  # du hub. Ce que ce banc garde désormais, c'est le geste d'ÉCRITURE — jeter un
  # pack — qui reste refusé, au modèle, en 403.
  #
  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre de la formation ne la lit pas, ni ne touche ses packs" do
    pack_rec = create_pack("Pack duo", 35000)
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    get participant_list_path(list_of(@activity))
    assert_response :not_found

    # Le refus est un 404 et non un 403, et c'est exact : ce geste ne résout pas
    # son pack par la porte élargie (`openable_recordings`) mais par
    # `visible_recordings`, restée bornée à l'appartenance — le nesting EST la
    # garde ici (« un pack d'une autre activité est introuvable »). Rien à
    # changer : la porte la plus stricte des deux gagne, ce qui est le bon sens
    # de lecture d'une garde.
    delete participant_list_training_pack_path(list_of(@activity), pack_rec)
    assert_response :not_found
    assert_equal "active", pack_rec.reload.status
  end

  test "isolation : un pack/activité d'un autre hub est absent et non manipulable" do
    other_hub = hubs(:catalunya)
    foreign_activity = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign_list = foreign_activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    foreign_pack = Recording.compose!(bucket: foreign_activity, creator: @user, parent: foreign_list,
                                      recordable: TrainingPack.new(name: "Pack Català", price_cents: 9999), title: "Pack Català")

    # La formation étrangère est elle-même introuvable depuis le hub courant.
    get participant_list_path(foreign_list)
    assert_response :not_found

    # Et son pack ne se manipule pas davantage à travers une activité du hub courant :
    # le nesting est la garde (le pack n'appartient pas à @activity).
    delete participant_list_training_pack_path(list_of(@activity), foreign_pack)
    assert_response :not_found
    assert_equal "active", foreign_pack.reload.status
  end

  # ── #975 — L'ACOMPTE D'UN PACK ────────────────────────────────────────────────
  # Le panneau d'édition ne portait que le nom et le prix, mais `#update` écrivait
  # l'acompte SANS CONDITION : un `PATCH` sans `deposit_euros` posait `nil`, que le
  # setter traduit par zéro. Corriger une faute de frappe dans un nom effaçait donc
  # l'acompte, et `Public::InscriptionsController#payment_amount_cents`, qui retombe
  # sur le prix plein quand l'acompte n'est pas positif, débitait l'inscrit suivant du
  # montant TOTAL chez Stripe. Trois écrans séparent la cause de l'effet.

  # LE test qui tient le ticket : les paramètres EXACTS qu'envoyait le formulaire
  # d'édition (nom + prix, aucun acompte). Rouge sans le correctif.
  test "éditer un pack sans toucher à l'acompte le laisse intact" do
    pack_rec = create_pack("Pack duo", 35000, deposit_cents: 30000)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: {
      training_pack: { name: "Pack duo corrigé", price_euros: "350" }
    }
    assert_redirected_to edit_project_training_path(@activity, anchor: "activity-packs")
    pack = pack_rec.reload.recordable
    assert_equal 30000, pack.deposit_cents, "l'acompte a été effacé par une édition qui ne le portait pas"
    assert_equal "Pack duo corrigé", pack.name
    assert_equal "Pack duo corrigé", pack_rec.title
  end

  test "éditer l'acompte d'un pack le persiste" do
    pack_rec = create_pack("Pack duo", 35000, deposit_cents: 30000)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: {
      training_pack: { name: "Pack duo", price_euros: "350", deposit_euros: "250" }
    }
    assert_equal 25000, pack_rec.reload.recordable.deposit_cents
  end

  # L'effacement VOLONTAIRE reste possible : clé présente et vide ⇒ 0. C'est ce qui
  # distingue « je n'en veux plus » de « je n'y ai pas touché ».
  test "vider le champ acompte remet l'acompte à zéro" do
    pack_rec = create_pack("Pack duo", 35000, deposit_cents: 30000)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: {
      training_pack: { name: "Pack duo", price_euros: "350", deposit_euros: "" }
    }
    assert_equal 0, pack_rec.reload.recordable.deposit_cents
  end

  # Le prix suit la même règle : une clé absente n'écrit rien.
  test "un PATCH sans le prix ne remet pas le prix à zéro" do
    pack_rec = create_pack("Pack duo", 35000, deposit_cents: 30000)
    patch participant_list_training_pack_path(list_of(@activity), pack_rec), params: { training_pack: { name: "Pack duo bis" } }
    pack = pack_rec.reload.recordable
    assert_equal 35000, pack.price_cents
    assert_equal 30000, pack.deposit_cents
  end

  test "le panneau d'édition porte le champ acompte, pré-rempli, et la carte l'affiche" do
    create_pack("Pack duo", 35000, deposit_cents: 30000)
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "input[name=?][data-testid=pack-deposit-input][value=?]", "training_pack[deposit_euros]", "300.0"
    assert_select "[data-testid=pack-deposit]", text: /300/
  end

  # Optionnel : un pack sans acompte s'édite comme avant, sans ligne de lecture qui
  # afficherait « acompte 0,00 € ».
  test "un pack sans acompte n'affiche pas d'acompte mais reste éditable" do
    create_pack("Pack simple", 35000)
    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "[data-testid=pack-deposit]", count: 0
    # Le testid distingue le champ du PANNEAU D'ÉDITION de celui du formulaire de
    # création, qui vit sur la même page sous le même `name`.
    assert_select "input[data-testid=pack-deposit-input][value=?]", "0.0"
  end

  # L'isolation ne se contourne pas : le nesting reste la garde, y compris sur `#update`.
  test "isolation : éditer le pack d'un autre hub à travers une activité du hub courant est un 404" do
    other_hub = hubs(:catalunya)
    foreign_activity = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign_list = foreign_activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    foreign_pack = Recording.compose!(bucket: foreign_activity, creator: @user, parent: foreign_list,
                                      recordable: TrainingPack.new(name: "Pack Català", price_cents: 9999, deposit_cents: 5000),
                                      title: "Pack Català")

    patch participant_list_training_pack_path(list_of(@activity), foreign_pack), params: {
      training_pack: { name: "Détourné", price_euros: "1", deposit_euros: "1" }
    }
    assert_response :not_found
    assert_equal 5000, foreign_pack.reload.recordable.deposit_cents
    assert_equal 9999, foreign_pack.recordable.price_cents
  end

  # ── LE PRIX DE LA FORMATION (2026-10-07) — un prix de base, des packs. ─────────

  test "la page de la formation n'a plus de section « Tarifs » : le prix s'y lit, se règle dans les Réglages" do
    get participant_list_path(list_of(@activity))
    assert_response :success
    assert_select "[data-testid=add-category]", count: 0
    assert_select "[data-testid=category-#{@cat_full.recordable.id}]", count: 0
    assert_select "[data-testid=training-price]", text: /250,00\s€/
    assert_select "[data-testid=training-price]", text: /1 autre tarif/
    assert_select "[data-testid=edit-training-price][href=?]", edit_project_training_path(@activity, anchor: "activity-price")
  end

  test "un seul prix : un pack se crée avec son nombre de personnes, en un geste" do
    @cat_red.trash!
    base = @cat_full.recordable
    post participant_list_training_packs_path(list_of(@activity)),
         params: { training_pack: { name: "Duo", price_euros: "450" }, items: { base.id.to_s => "2" } }

    pack = TrainingPack.find_by!(name: "Duo")
    assert_equal 2, pack.seats
    assert_equal 5_000, pack.savings_cents, "2 × 250 € au lieu de 450 € : 50 € d'économie"

    get edit_project_training_path(@activity)
    assert_select "[data-testid=pack-composition]", text: /2 personnes/
    assert_select "[data-testid=pack-seats-input][name=?]", "items[#{base.id}]"
    assert_select "[data-testid=new-pack-seats]"
  end

  test "un seul prix : l'inscription manuelle le prend sans liste à choix" do
    @cat_red.trash!
    get participant_list_path(list_of(@activity))
    assert_select "select[name='participant[participant_category_id]']", count: 0
    assert_select "input[type=hidden][name='participant[participant_category_id]'][value=?]", @cat_full.id.to_s
  end

  private

  def build_activity(name)
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user)
    activity.project_memberships.create!(user: @user)
    activity.instance_variable_set(:@_list, activity.participant_list_root(creator: @user))
    activity
  end

  def list_of(activity) = activity.instance_variable_get(:@_list)

  def compose_category(activity, label, price_cents:)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: ParticipantCategory.new(label: label, price_cents: price_cents), title: label)
  end

  def compose_participant(activity, first, last)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name)
  end

  def create_pack(name, price_cents, deposit_cents: 0)
    Recording.compose!(bucket: @activity, creator: @user, parent: list_of(@activity),
                       recordable: TrainingPack.new(name: name, price_cents: price_cents, deposit_cents: deposit_cents),
                       title: name)
  end
end
