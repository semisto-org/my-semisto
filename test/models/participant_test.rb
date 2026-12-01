require "test_helper"

class ParticipantTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
  end

  test "register a contact as a participant in a category" do
    category = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                                  recordable: ParticipantCategory.new(label: "Tarif standard", price_cents: 8500, quota: 12), title: "Tarif standard")
    contact = @hub.contacts.create!(kind: "person", first_name: "Aurore", last_name: "Florin", email: "aurore@example.com")
    participant = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                                     recordable: Participant.new(contact: contact, participant_category: category.recordable, status: "registered"), title: contact.display_name)

    assert_equal "Participant", participant.recordable_type
    assert_equal "Aurore FLORIN", participant.recordable.contact.display_name # #1176 (ISC-1104)
    assert_equal 85.0, category.recordable.price_euros
  end

  # --- Epic #355 P6 : participer N'OUVRE PLUS l'accès My Semisto --------------
  # L'ancien invariant P.1 (participation ⇒ portal_enabled) est SUPPRIMÉ : le gate
  # est l'adhésion ASBL (MemberEnrollment), qui ne naît que de l'opt-in au 1er
  # paiement (P4), de la promotion Contacto/Administratio, ou d'un accès staff.

  def register!(contact)
    Recording.compose!(bucket: @project, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name).recordable
  end

  test "créer un participant ne crée NI Member NI adhésion (aucune activation)" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Nour", email: "nour@example.com")
    assert_nil Member.find_by(email: "nour@example.com")

    assert_no_difference [ "Member.count", "MemberEnrollment.count" ] do
      register!(contact)
    end
    assert_nil Member.find_by(email: "nour@example.com"),
      "l'inscription seule ne résout/crée plus de Member — l'adhésion naît de l'opt-in P4"
  end

  test "une nouvelle participation d'un membre existant ne lui ajoute aucune adhésion" do
    member = Member.for_email!("dee@example.com")
    contact = @hub.contacts.create!(kind: "person", first_name: "Dee", email: "dee@example.com")

    assert_no_difference -> { member.member_enrollments.count } do
      register!(contact)
    end
    assert_not member.reload.asbl_member?, "participer n'enrôle pas dans l'ASBL"
  end

  test "un participant dont le contact n'a pas d'email : aucun membre créé, aucune erreur" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Anonyme") # pas d'email
    assert_no_difference -> { Member.count } do
      register!(contact)
    end
  end

  test "aucune activation en masse : un membre sans adhésion reste hors ASBL après une inscription tierce" do
    control = Member.create!(email: "control@example.com", name: "Control", locale: "fr")
    register!(@hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@example.com"))

    assert_not control.reload.asbl_member?, "un tiers sans adhésion reste hors ASBL"
    assert_nil Member.find_by(email: "zoe@example.com"), "l'inscrite n'obtient ni Member ni adhésion"
  end
end
