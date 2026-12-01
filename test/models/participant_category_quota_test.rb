require "test_helper"

# #704 — le quota d'un tarif compte les inscriptions VIVANTES. Avant, `spots_taken`
# ne lisait que `participants.status` : un participant mis à la corbeille tenait sa
# place indéfiniment, si bien que nettoyer un doublon ne rouvrait pas la place et
# qu'une activité pouvait s'annoncer complète à tort.
#
# #1077 — la règle du quota s'affine sans changer de nature : ce qui OCCUPE une place,
# c'est une place PRISE (acompte reçu) ou une réservation de moins de 24 h (quelqu'un
# est peut-être en train de payer). Les garanties de #704 sont donc épinglées sur
# `occupied_spots`/`spots_left` — ce que le formulaire public interroge réellement —
# et `spots_taken` répond désormais à sa propre question : qui a payé.
class ParticipantCategoryQuotaTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @category = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Standard", price_cents: 8500, quota: 3)).recordable
  end

  # Chaque inscription a SON contact : l'invariant de spine interdit deux
  # inscriptions actives du même contact sur la même liste.
  def register(name, status: "registered")
    contact = @hub.contacts.create!(kind: "person", first_name: name, email: "#{name.downcase}@example.com")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @category, status: status),
      title: contact.display_name)
  end

  test "une inscription active occupe une place" do
    register("Aurore")
    assert_equal 1, @category.occupied_spots
    assert_equal 2, @category.spots_left
    assert_not @category.full?
  end

  test "une inscription ANNULÉE ne consomme pas de place" do
    register("Aurore", status: "cancelled")
    assert_equal 0, @category.occupied_spots
    assert_equal 0, @category.spots_taken
  end

  test "une inscription en CORBEILLE ne consomme plus de place" do
    recording = register("Aurore")
    assert_equal 1, @category.occupied_spots

    recording.update!(status: "trashed")
    assert_equal 0, @category.occupied_spots, "la corbeille libère la place"
    assert_equal 3, @category.spots_left
  end

  test "mélange actif / corbeille / archivé / annulé — seules les inscriptions vivantes comptent" do
    register("Aurore")
    register("Basile")
    register("Chloe", status: "cancelled")
    register("Damien").update!(status: "trashed")
    register("Elise").update!(status: "archived")

    # Ne restent qu'Aurore et Basile : une place se libère dès que l'inscription
    # quitte l'état actif (corbeille comme archive) ou passe en `cancelled`.
    assert_equal 2, @category.occupied_spots
    assert_equal 1, @category.spots_left
    assert_not @category.full?
  end

  # ── #1077 — l'acompte fait la différence entre « prise » et « réservée » ────

  test "une place n'est PRISE qu'une fois l'acompte reçu" do
    rec = register("Aurore")
    assert_equal 0, @category.spots_taken, "inscrite, mais elle n'a rien payé"
    assert_equal 1, @category.occupied_spots, "sa réservation de moins de 24 h tient"

    rec.recordable.payments.create!(amount_cents: 2000, status: "paid", kind: "deposit", paid_at: Time.current)
    assert_equal 1, @category.spots_taken
    assert_equal 1, @category.occupied_spots
  end

  test "une inscription abandonnée depuis plus de 24 h rend sa place" do
    rec = register("Aurore")
    rec.recordable.update_columns(created_at: 2.days.ago, updated_at: 2.days.ago)

    assert_equal 0, @category.spots_taken
    assert_equal 0, @category.occupied_spots, "la réservation courte a expiré"
    assert_equal 3, @category.spots_left
  end

  test "une inscription gratuite est prise d'office — il n'y a rien à attendre" do
    @category.update!(price_cents: 0)
    register("Aurore").recordable.update_columns(created_at: 2.days.ago, updated_at: 2.days.ago)

    assert_equal 1, @category.spots_taken
    assert_equal 2, @category.spots_left
  end

  test "sans quota, la capacité reste illimitée" do
    @category.update!(quota: nil)
    register("Aurore")
    assert_nil @category.spots_left
    assert_not @category.full?
  end
end
