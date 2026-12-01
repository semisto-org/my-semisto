require "test_helper"

# #1076 — LE SIÈGE D'UN PACK EST PAYÉ PAR LE PACK, JAMAIS PAR LA CATÉGORIE.
#
# Le défaut se voyait sur « Focus sur mon jardin-forêt 03/2027 » : un duo à 1 700 €
# réglé en entier restait affiché « 1 700 € / 2 680 € », et l'accompagnant·e — dont
# la place est DANS ce duo — passait pour « Rien reçu » avec 980 € réclamés. Deux
# fautes de la même origine : `expected_cents` additionnait le prix de la catégorie
# du siège au prix du pack qui contient ce siège.
#
# Les quatre cas du contrat sont ici, en cents exacts.
class ParticipantPackSeatTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @activity = Project.create!(hub: @hub, name: "Focus 03/2027", kind: "academy", creator: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @category = compose(ParticipantCategory.new(label: "Participation à la semaine « Focus »",
                                                price_cents: 98_000, deposit_cents: 20_000), "Participation")
    @pack = compose(TrainingPack.new(name: "Pack duo", price_cents: 170_000), "Pack duo")
    @pack.recordable.training_pack_items.create!(participant_category: @category.recordable, quantity: 2)
  end

  test "inscrit·e seul·e avec acompte : le dû reste le prix de sa catégorie" do
    jules = register("Jules", "Hautecoeur")
    jules.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit")

    assert_equal 98_000, jules.expected_cents
    assert_equal 10_000, jules.paid_cents
    assert_not jules.covered_by_pack?
  end

  test "principal·e d'un duo payé en entier : le dû est le prix DU PACK, pas pack + siège" do
    patricia = register("Patricia", "Fischbach", pack_seat: true)
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    patricia.payments.create!(amount_cents: 170_000, status: "paid", kind: "full")

    # Le défaut d'origine : 98 000 (siège) + 170 000 (pack) = 268 000.
    assert_equal 170_000, patricia.reload.expected_cents
    assert_equal 170_000, patricia.paid_cents
    assert_equal 0, patricia.expected_cents - patricia.paid_cents, "le duo est soldé"
  end

  test "accompagnant·e d'un duo : dû nul, et l'état nomme la personne qui a payé" do
    patricia = register("Patricia", "Fischbach", pack_seat: true)
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    olivier = register("Octave", "Maesens", companion_of: patricia)

    assert_equal 0, olivier.expected_cents
    assert_equal 0, olivier.paid_cents
    assert olivier.covered_by_pack?
    assert_equal "Patricia Fischbach", olivier.pack_payer_name
    assert olivier.pack_seat?, "être accompagnant·e implique avoir sa place dans un pack"
  end

  test "un pack ajouté À LA MAIN par la coordination reste ADDITIF au tarif" do
    lea = register("Léa", "Martin") # pas de pack_seat : personne ne lui a vendu de siège
    lea.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)

    assert_equal 268_000, lea.reload.expected_cents
  end

  test "doublon annulé : ni son dû, ni sa sélection de pack ne comptent" do
    patricia = register("Patricia", "Fischbach", pack_seat: true)
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    doublon = register("Patricia", "Fischbach", pack_seat: true, status: "cancelled")
    doublon.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)

    assert_equal 1, @pack.recordable.sales_count, "une seule vente vivante"
    assert_equal 170_000, @pack.recordable.revenue_cents
    assert_equal 170_000, Academio::ExpectedRevenue.new(@hub, [ @activity.id ]).total_cents
  end

  test "une sélection dont le recording est à la corbeille ne compte pas non plus" do
    patricia = register("Patricia", "Fischbach", pack_seat: true)
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    corbeille = register("Patricia", "Fischbach", pack_seat: true)
    corbeille.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    corbeille.recording.update!(status: "trashed")

    assert_equal 1, @pack.recordable.sales_count
    assert_equal 170_000, @pack.recordable.revenue_cents
  end

  # ── LES GARDES, AU MODÈLE (l'API polymorphe écrit sans passer par le formulaire) ──

  test "on ne peut pas être son propre accompagnant·e" do
    patricia = register("Patricia", "Fischbach")
    patricia.companion_of_participant_id = patricia.id

    assert_not patricia.valid?
    assert patricia.errors[:companion_of_participant].any?
  end

  test "l'accompagnant·e d'une AUTRE activité est refusé·e" do
    ailleurs = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    autre_list = ailleurs.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Ailleurs")
    zoe = Participant.new(contact: contact, status: "registered", source: "manual")
    Recording.compose!(bucket: ailleurs, creator: @user, parent: autre_list, recordable: zoe, title: "Zoé Ailleurs")

    patricia = register("Patricia", "Fischbach")
    olivier = register("Octave", "Maesens")
    olivier.companion_of_participant = zoe

    assert_not olivier.valid?
    assert olivier.errors[:companion_of_participant].any?
  end

  private

  def compose(recordable, title)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, recordable: recordable, title: title)
  end

  def register(first, last, pack_seat: false, companion_of: nil, status: "registered")
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last)
    participant = Participant.new(contact: contact, participant_category: @category.recordable,
                                  status: status, source: "form", pack_seat: pack_seat,
                                  companion_of_participant: companion_of)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: participant, title: contact.display_name)
    participant
  end
end
