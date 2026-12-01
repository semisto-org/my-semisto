require "test_helper"
require Rails.root.join("db/migrate/20260904100000_add_pack_seat_and_companion_to_participants")

# #1076 — LE RATTRAPAGE DES INSCRIPTIONS EXISTANTES. Avant cette migration, le lien
# accompagnant·e → inscrit·e principal·e ne vivait que dans `form_data["companion_of"]`
# (un e-mail). Le rattrapage le transcrit en lien de modèle, et pose `pack_seat` sur
# les deux : sans lui, Octave Maesens reste « Rien reçu » et Patricia Fischbach reste
# facturée 2 680 € pour un duo à 1 700 € — sur les données déjà en base.
class ParticipantCompanionBackfillTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @activity = Project.create!(hub: @hub, name: "Focus 03/2027", kind: "academy", creator: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = compose(ParticipantCategory.new(label: "Participation", price_cents: 98_000), "Participation")
    @pack = compose(TrainingPack.new(name: "Pack duo", price_cents: 170_000), "Pack duo")
    @pack.recordable.training_pack_items.create!(participant_category: @cat.recordable, quantity: 2)
  end

  test "une inscription legacy retrouve son pack et son lien accompagnant·e" do
    patricia = legacy("Patricia", "Fischbach", "Patricia@Example.com", form_data: { "pricing" => "pack-#{@pack.recordable.id}" })
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    # La casse de l'e-mail diffère volontairement : le formulaire enregistrait
    # `companion_of` en minuscules, le contact garde parfois la casse d'origine.
    olivier = legacy("Octave", "Maesens", "olivier@example.com",
                     form_data: { "companion_of" => "patricia@example.com" })

    assert_equal 268_000, patricia.expected_cents, "l'état AVANT rattrapage : 980 + 1 700"
    assert_equal 98_000, olivier.expected_cents, "l'état AVANT rattrapage : sa place réclamée en plus"

    AddPackSeatAndCompanionToParticipants.backfill!

    assert patricia.reload.pack_seat?
    assert_equal 170_000, patricia.expected_cents
    assert_equal patricia.id, olivier.reload.companion_of_participant_id
    assert olivier.pack_seat?
    assert_equal 0, olivier.expected_cents
    assert_equal "Patricia Fischbach", olivier.pack_payer_name
  end

  test "le rattrapage est rejouable — le repasser ne change rien" do
    patricia = legacy("Patricia", "Fischbach", "patricia@example.com", form_data: { "pricing" => "pack-#{@pack.recordable.id}" })
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    olivier = legacy("Octave", "Maesens", "olivier@example.com", form_data: { "companion_of" => "patricia@example.com" })

    3.times { AddPackSeatAndCompanionToParticipants.backfill! }

    assert_equal patricia.id, olivier.reload.companion_of_participant_id
    assert_equal 1, Participant.where(companion_of_participant_id: patricia.id).count
  end

  test "un tarif individuel choisi à la main garde son prix — il n'a pris aucun siège" do
    lea = legacy("Léa", "Martin", "lea@example.com", form_data: { "pricing" => "cat-#{@cat.recordable.id}" })
    lea.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)

    AddPackSeatAndCompanionToParticipants.backfill!

    assert_not lea.reload.pack_seat?, "aucun pack ne lui a vendu de siège"
    assert_equal 268_000, lea.expected_cents
  end

  test "un companion_of qui ne désigne personne d'ici ne fabrique pas de lien" do
    orphelin = legacy("Zoé", "Seule", "zoe@example.com", form_data: { "companion_of" => "personne@ailleurs.exemple.be" })

    AddPackSeatAndCompanionToParticipants.backfill!

    assert_nil orphelin.reload.companion_of_participant_id
    assert_not orphelin.pack_seat?
  end

  private

  def compose(recordable, title)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, recordable: recordable, title: title)
  end

  # Une inscription « d'avant » : les deux colonnes neuves à leur défaut, tout le
  # sens dans `form_data` — exactement ce que la base porte aujourd'hui.
  def legacy(first, last, email, form_data:)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last, email: email)
    participant = Participant.new(contact: contact, participant_category: @cat.recordable,
                                  status: "registered", source: "form", form_data: form_data)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: participant, title: contact.display_name)
    participant
  end
end
