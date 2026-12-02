require "test_helper"

# 2026-10-07 — les animateurs passent d'ids d'utilisateurs à des ids de contacts.
class AnimateursEnContactsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
  end

  def nouvel_utilisateur(email, member: nil)
    User.create!(email_address: email, full_name: "Malik Formateur", kind: "human", member: member, password: "password")
  end

  test "un animateur utilisateur devient son contact du hub, retrouvé par e-mail, et rejoint l'annuaire" do
    animateur = nouvel_utilisateur("malik@example.org")
    existant = @hub.contacts.create!(kind: "person", first_name: "Malik", last_name: "Formateur", email: "Malik@example.org")
    # L'état HÉRITÉ (ids d'utilisateurs), posé en base : le modèle le refuse désormais.
    projet = Project.create!(hub: @hub, name: "Taille", kind: "academy", creator: @user)
    projet.update_columns(facilitator_ids: [ animateur.id ])

    AnimateursEnContacts.call

    assert_equal [ existant.id ], projet.reload.facilitator_ids
    assert_includes Contact.animateurs_proposables(@hub), existant
  end

  test "retrouvé par le lien membre avant l'e-mail ; créé s'il n'existe pas ; l'ordre est gardé, un id mort tombe" do
    membre = Member.create!(email: "lien@example.org", name: "Lien Membre", locale: "fr")
    par_lien = nouvel_utilisateur("autre-adresse@example.org", member: membre)
    lie = @hub.contacts.create!(kind: "person", first_name: "Lien", last_name: "Membre", member: membre)
    inconnu = nouvel_utilisateur("nouveau@example.org")
    # L'état HÉRITÉ : des ids d'utilisateurs, que la validation d'aujourd'hui
    # (contacts du hub) refuserait ; on les pose donc en base, comme l'import.
    type = @hub.training_types.create!(name: "Stage")
    type.update_columns(trainer_ids: [ inconnu.id, 0, par_lien.id ])

    assert_difference -> { @hub.contacts.count }, 1 do
      AnimateursEnContacts.call
    end

    cree = @hub.contacts.find_by!(email: "nouveau@example.org")
    assert_equal [ cree.id, lie.id ], type.reload.trainer_ids
    assert_equal "person", cree.kind
  end

  test "les animateurs d'une séance prennent le hub de leur projet" do
    animateur = nouvel_utilisateur("seance@example.org")
    projet = Project.create!(hub: @hub, name: "Stage", kind: "academy", creator: @user)
    calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    seance = Recording.compose!(bucket: projet, creator: @user, parent: calendrier,
                                recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                title: "Séance").recordable
    seance.update_columns(facilitator_ids: [ animateur.id ]) # l'état HÉRITÉ, que le modèle refuse désormais

    AnimateursEnContacts.call

    contact = @hub.contacts.find_by!(email: "seance@example.org")
    assert_equal [ contact.id ], seance.reload.facilitator_ids
    assert_equal [ contact ], seance.facilitators.to_a
  end
end
