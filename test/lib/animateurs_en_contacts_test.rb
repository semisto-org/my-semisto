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
    facilitator = nouvel_utilisateur("malik@example.org")
    existing = @hub.contacts.create!(kind: "person", first_name: "Malik", last_name: "Formateur", email: "Malik@example.org")
    # L'état HÉRITÉ (ids d'utilisateurs), posé en base : le modèle le refuse désormais.
    project = Project.create!(hub: @hub, name: "Taille", kind: "academy", creator: @user)
    project.update_columns(facilitator_ids: [ facilitator.id ])

    AnimateursEnContacts.call

    assert_equal [ existing.id ], project.reload.facilitator_ids
    assert_includes Contact.animateurs_proposables(@hub), existing
  end

  test "retrouvé par le lien membre avant l'e-mail ; créé s'il n'existe pas ; l'ordre est gardé, un id mort tombe" do
    member = Member.create!(email: "lien@example.org", name: "Lien Membre", locale: "fr")
    by_link = nouvel_utilisateur("autre-adresse@example.org", member: member)
    linked = @hub.contacts.create!(kind: "person", first_name: "Lien", last_name: "Membre", member: member)
    unknown = nouvel_utilisateur("nouveau@example.org")
    # L'état HÉRITÉ : des ids d'utilisateurs, que la validation d'aujourd'hui
    # (contacts du hub) refuserait ; on les pose donc en base, comme l'import.
    type = @hub.training_types.create!(name: "Stage")
    type.update_columns(trainer_ids: [ unknown.id, 0, by_link.id ])

    assert_difference -> { @hub.contacts.count }, 1 do
      AnimateursEnContacts.call
    end

    created = @hub.contacts.find_by!(email: "nouveau@example.org")
    assert_equal [ created.id, linked.id ], type.reload.trainer_ids
    assert_equal "person", created.kind
  end

  test "les animateurs d'une séance prennent le hub de leur projet" do
    facilitator = nouvel_utilisateur("seance@example.org")
    project = Project.create!(hub: @hub, name: "Stage", kind: "academy", creator: @user)
    calendar = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    class_session = Recording.compose!(bucket: project, creator: @user, parent: calendar,
                                recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                title: "Séance").recordable
    class_session.update_columns(facilitator_ids: [ facilitator.id ]) # l'état HÉRITÉ, que le modèle refuse désormais

    AnimateursEnContacts.call

    contact = @hub.contacts.find_by!(email: "seance@example.org")
    assert_equal [ contact.id ], class_session.reload.facilitator_ids
    assert_equal [ contact ], class_session.facilitators.to_a
  end
end
